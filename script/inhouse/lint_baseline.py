#!/usr/bin/env python3
"""Attribute failed lint diagnostics on a release sync candidate to upstream.

collect  wait for the candidate's RuboCop, Typos and Yamllint runs and write
         every diagnostic that a failed run reported.
setup    install the lint tools that the release tag's own workflows use.
verify   pass only if each diagnostic is on a file whose blob equals the
         release blob and the same tool reproduces it on the release tag.
"""
import argparse
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import tarfile
import time
import urllib.request
from pathlib import Path

import yaml

TOOLS = {"RuboCop": "rubocop", "Typos": "typos", "Yamllint": "yamllint"}
SCRIPTS = Path(__file__).resolve().parent
TIMESTAMP = re.compile(r"^﻿?\d{4}-\d\d-\d\dT[\d:.]+Z ")
ANSI = re.compile(r"\x1b\[[0-9;]*m")
FOUND = "reviewdog: found at least one issue"


class Unattributed(Exception):
    pass


def gh_json(path):
    return json.loads(subprocess.check_output(["gh", "api", path]))


def job_log(repo, job):
    token = os.environ.get("GH_TOKEN") or subprocess.check_output(["gh", "auth", "token"], text=True).strip()
    request = urllib.request.Request(f"https://api.github.com/repos/{repo}/actions/jobs/{job}/logs")
    # Unredirected, so the token is not sent on to the log storage host.
    request.add_unredirected_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read().decode(errors="replace")


def parse_log(tool, text):
    lines = [TIMESTAMP.sub("", ANSI.sub("", line)) for line in text.splitlines()]
    if not any(FOUND in line for line in lines):
        raise Unattributed(f"{tool}: the failed job has no reviewdog finding")
    raws, header = [], f"[{tool}] reported by reviewdog"
    for i, line in enumerate(lines):
        if header not in line:
            continue
        rest = lines[i + 1:]
        try:
            j = next(k for k, value in enumerate(rest) if value == "Raw Output:")
        except StopIteration:
            raise Unattributed(f"{tool}: a finding has no raw output") from None
        if any(header in value for value in rest[:j]) or j + 1 >= len(rest):
            raise Unattributed(f"{tool}: a finding has no raw output")
        raws.append(rest[j + 1])
    if not raws:
        raise Unattributed(f"{tool}: no findings could be read from the log")
    return raws


def applicable(base, head):
    out = subprocess.check_output(
        [sys.executable, str(SCRIPTS / "workflow_triggers.py"), base, head, *TOOLS], text=True)
    return set(out.split("\n")) - {""}


def collect(args):
    required = applicable(args.base, "HEAD")
    deadline = time.monotonic() + args.timeout
    while True:
        runs = gh_json(f"repos/{args.repo}/actions/runs?event=pull_request&head_sha={args.sha}&per_page=100")
        latest = {}
        for run in runs["workflow_runs"]:
            if run["name"] in TOOLS and run["head_sha"] == args.sha:
                latest.setdefault(run["name"], run)
        waiting = [name for name in TOOLS if (name in required and name not in latest)
                   or (name in latest and latest[name]["status"] != "completed")]
        if not waiting:
            break
        if time.monotonic() > deadline:
            sys.exit(f"Timed out waiting for {', '.join(waiting)}.")
        time.sleep(args.interval)
    diagnostics = {}
    for name, run in latest.items():
        if run["conclusion"] == "success":
            print(f"{name}: success")
            continue
        if run["conclusion"] != "failure":
            sys.exit(f"{name}: concluded {run['conclusion']}; cannot attribute it.")
        tool = TOOLS[name]
        jobs = gh_json(f"repos/{args.repo}/actions/runs/{run['id']}/jobs")["jobs"]
        failed = [job for job in jobs if job["conclusion"] == "failure"]
        if not failed:
            sys.exit(f"{name}: failed without a failed job.")
        try:
            for job in failed:
                diagnostics.setdefault(tool, []).extend(parse_log(tool, job_log(args.repo, job["id"])))
        except Unattributed as error:
            sys.exit(str(error))
        print(f"{name}: failure with {len(diagnostics[tool])} finding(s)")
    Path(args.out).write_text(json.dumps(diagnostics, indent=2))
    with open(os.environ.get("GITHUB_OUTPUT", os.devnull), "a") as out:
        print(f"tools={' '.join(sorted(diagnostics))}", file=out)


def workflow(release, name):
    return yaml.safe_load((Path(release) / ".github/workflows" / name).read_text())


def action_step(document, action):
    for job in document["jobs"].values():
        for step in job.get("steps", []):
            if step.get("uses", "").startswith(f"{action}@"):
                return job, step
    raise SystemExit(f"{action} not found in the release workflow")


def lock_version(release, gem):
    match = re.search(rf"^ {{4}}{re.escape(gem)} \(([^)]+)\)$",
                      (Path(release) / "Gemfile.lock").read_text(), re.M)
    if not match:
        raise SystemExit(f"{gem} is not in the release Gemfile.lock")
    return match.group(1)


def download(url, target):
    with urllib.request.urlopen(url, timeout=60) as response:
        Path(target).write_bytes(response.read())


def setup(args):
    dest = Path(args.dest)
    dest.mkdir(parents=True, exist_ok=True)
    out = open(os.environ.get("GITHUB_OUTPUT", os.devnull), "a")
    tools = set(args.tools.split())
    if "rubocop" in tools:
        _, step = action_step(workflow(args.release, "rubocop-core.yml"), "reviewdog/action-rubocop")
        ref = step["uses"].split("@", 1)[1]
        options = step.get("with", {})
        if options.get("rubocop_version") != "gemfile" or str(options.get("use_bundler", "false")) != "false":
            raise SystemExit("unsupported action-rubocop configuration in the release")
        gems = [("rubocop", "gemfile"), *(e.split(":", 1) for e in options.get("rubocop_extensions", "").split())]
        for gem, version in gems:
            if version != "gemfile":
                raise SystemExit(f"unsupported version for {gem}: {version}")
            subprocess.check_call(["gem", "install", "-N", gem, "--version", lock_version(args.release, gem)])
        formatter = dest / "rdjson_formatter.rb"
        download(f"https://raw.githubusercontent.com/reviewdog/action-rubocop/{ref}/rdjson_formatter/rdjson_formatter.rb",
                 formatter)
        print(f"rubocop=rubocop --require {formatter} --format RdjsonFormatter --fail-level error", file=out)
    if "typos" in tools:
        job, _ = action_step(workflow(args.release, "typos-core.yml"), "reviewdog/action-setup")
        version, digest = job["env"]["TYPOS_VERSION"], job["env"]["TYPOS_SHA256"]
        archive = dest / f"typos-{version}-x86_64-unknown-linux-musl.tar.gz"
        download(f"https://github.com/crate-ci/typos/releases/download/{version}/{archive.name}", archive)
        if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
            raise SystemExit("typos archive checksum mismatch")
        with tarfile.open(archive) as tar:
            tar.extract("./typos", dest, filter="data")
        print(f"typos={dest / 'typos'}", file=out)
    if "yamllint" in tools:
        _, step = action_step(workflow(args.release, "yamllint-core.yml"), "reviewdog/action-yamllint")
        ref = step["uses"].split("@", 1)[1]
        meta = dest / "action-yamllint.yml"
        download(f"https://raw.githubusercontent.com/reviewdog/action-yamllint/{ref}/action.yml", meta)
        image = yaml.safe_load(meta.read_text())["runs"]["image"]
        if not image.startswith("docker://"):
            raise SystemExit("unsupported action-yamllint image")
        release = Path(args.release).resolve()
        print(f"yamllint=docker run --rm --entrypoint yamllint -v {release}:/w -w /w "
              f"{image.removeprefix('docker://')} --format parsable", file=out)
    out.close()


def run_tool(command, files, cwd, ok_codes):
    result = subprocess.run([*shlex.split(command), *files], cwd=cwd, capture_output=True, text=True)
    if result.returncode not in ok_codes:
        raise Unattributed(f"baseline run failed ({result.returncode}): {result.stderr.strip()[:500]}")
    return result.stdout


def typos_diagnostics(output):
    found = []
    for line in output.splitlines():
        item = json.loads(line)
        if item.get("type") != "typo":
            continue
        start = {"line": item["line_num"], "column": item["byte_offset"] + 1}
        end = {"line": item["line_num"], "column": item["byte_offset"] + len(item["typo"]) + 1}
        span = {"start": start, "end": end}
        found.append({
            "message": f"`{item['typo']}` should be `" + "`, `".join(item["corrections"]) + "`",
            "location": {"path": item["path"].removeprefix("./"), "range": span},
            "suggestions": [{"text": text, "range": span} for text in item["corrections"]],
        })
    return found


def diagnostic_path(tool, raw):
    if tool == "typos":
        return json.loads(raw)["location"]["path"]
    return raw.split(":", 1)[0]


def blob(repo, path):
    result = subprocess.run(["git", "-C", repo, "rev-parse", "--verify", "-q", f"HEAD:{path}"],
                            capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 else None


def verify(args):
    diagnostics = json.loads(Path(args.diagnostics).read_text())
    commands = {"rubocop": args.rubocop, "typos": args.typos, "yamllint": args.yamllint}
    try:
        for tool, raws in diagnostics.items():
            paths = sorted({diagnostic_path(tool, raw) for raw in raws})
            for path in paths:
                candidate = blob(args.candidate, path)
                if candidate is None or candidate != blob(args.release, path):
                    raise Unattributed(f"{tool}: {path} differs from the release tag")
            if not commands.get(tool):
                raise Unattributed(f"{tool}: no baseline command")
            if tool == "rubocop":
                output = run_tool(commands[tool], paths, args.release, (0, 1))
                baseline = {d["original_output"] for d in json.loads(output)["diagnostics"]}
                missing = [raw for raw in raws if raw not in baseline]
            elif tool == "typos":
                baseline = typos_diagnostics(run_tool(commands[tool], ["--format", "json", *paths], args.release, (0, 2)))
                missing = [raw for raw in raws if json.loads(raw) not in baseline]
            else:
                baseline = set(run_tool(commands[tool], paths, args.release, (0, 1)).splitlines())
                missing = [raw for raw in raws if raw not in baseline]
            if missing:
                raise Unattributed(f"{tool}: not reproduced on the release tag:\n" + "\n".join(missing))
            print(f"{tool}: all {len(raws)} finding(s) reproduced on unchanged upstream files")
    except (Unattributed, ValueError, KeyError) as error:
        sys.exit(f"Blocked: {error}")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("collect")
    p.add_argument("--repo", required=True)
    p.add_argument("--sha", required=True)
    p.add_argument("--base", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--timeout", type=int, default=3600)
    p.add_argument("--interval", type=int, default=30)
    p = sub.add_parser("setup")
    p.add_argument("--release", required=True)
    p.add_argument("--dest", required=True)
    p.add_argument("--tools", required=True)
    p = sub.add_parser("verify")
    p.add_argument("--diagnostics", required=True)
    p.add_argument("--candidate", required=True)
    p.add_argument("--release", required=True)
    for tool in ("rubocop", "typos", "yamllint"):
        p.add_argument(f"--{tool}", default="")
    args = parser.parse_args()
    {"collect": collect, "setup": setup, "verify": verify}[args.command](args)


if __name__ == "__main__":
    main()
