#!/usr/bin/env python3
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


LINT_STEPS = {
    "rubocop": ("rubocop-core.yml", lambda step: step.get("uses", "").startswith("reviewdog/action-rubocop@")),
    "typos": ("typos-core.yml", lambda step: "reviewdog -f=rdjsonl" in step.get("run", "")),
    "yamllint": ("yamllint-core.yml", lambda step: step.get("uses", "").startswith("reviewdog/action-yamllint@")),
}
MARKER = re.compile(r"^##\[(error|warning|notice)\]")
FINDING = re.compile(r"^##\[(?:error|warning)\]\[(\w+)\] reported by reviewdog 🐶$")
EXIT = re.compile(r"^##\[error\]Process completed with exit code (\d+)\.$")
INFO = re.compile(r'^time=\S+ level=INFO msg="[^"]*"$')
SECTION = re.compile(r"^##\[(group|endgroup)\]")
SECTION_END = re.compile(r"^(Post job cleanup\.|##\[end-action |Cleaning up orphan processes)")
VERSION = {"yamllint": re.compile(r"^yamllint \d+\.\d+\.\d+$")}
LOCATED = re.compile(r"^[^\s:][^:]*:\d+:\d+: ")


def lint_step_name(tool, root="."):
    name, matches = LINT_STEPS[tool]
    document = yaml.safe_load((Path(root) / ".github/workflows" / name).read_text())
    steps = [step for job in document["jobs"].values() for step in job.get("steps", []) if matches(step)]
    if len(steps) != 1 or not steps[0].get("name"):
        raise Unattributed(f"{tool}: cannot identify the reviewdog step in {name}")
    return steps[0]["name"]


def check_steps(tool, steps, lint_step):
    failed = [step["name"] for step in steps if step["conclusion"] == "failure"]
    if failed != [lint_step]:
        raise Unattributed(f"{tool}: failed steps {failed}, expected only {lint_step!r}")
    other = [step["name"] for step in steps if step["name"] != lint_step and step["conclusion"] not in ("success", "skipped")]
    if other:
        raise Unattributed(f"{tool}: steps did not complete: {other}")


def finding_message_matches(tool, message, raw):
    if tool == "typos":
        item = json.loads(raw)
        return item["message"] == message and isinstance(item["location"]["path"], str) and "range" in item["location"]
    return bool(LOCATED.match(raw)) and raw.endswith(" " + message)


def parse_log(tool, text):
    lines = [TIMESTAMP.sub("", ANSI.sub("", line)) for line in text.splitlines()]
    for line in lines:
        if not MARKER.match(line):
            continue
        finding, exit_code = FINDING.match(line), EXIT.match(line)
        if (finding and finding.group(1) == tool) or (exit_code and exit_code.group(1) == "1"):
            continue
        raise Unattributed(f"{tool}: the job reported another problem: {line}")
    first = next((i for i, line in enumerate(lines) if FINDING.match(line) or line.startswith(FOUND)), None)
    if first is None:
        raise Unattributed(f"{tool}: the failed job has no reviewdog finding")
    start = max((i for i in range(first) if SECTION.match(lines[i])), default=None)
    if start is None:
        raise Unattributed(f"{tool}: cannot locate the reviewdog output")
    raws, found, i = [], 0, start + 1
    while i < len(lines) and not SECTION_END.match(lines[i]):
        line = lines[i]
        if FINDING.match(line):
            try:
                blank = lines.index("", i + 1)
            except ValueError:
                raise Unattributed(f"{tool}: incomplete finding at: {line}") from None
            message = "\n".join(lines[i + 1:blank])
            if blank + 2 >= len(lines) or lines[blank + 1] != "Raw Output:":
                raise Unattributed(f"{tool}: incomplete finding at: {line}")
            raw = lines[blank + 2]
            try:
                matched = message and finding_message_matches(tool, message, raw)
            except (ValueError, KeyError, TypeError):
                matched = False
            if not matched:
                raise Unattributed(f"{tool}: finding and raw output disagree: {raw}")
            raws.append(raw)
            i = blank + 3
            continue
        if line.startswith(FOUND):
            found += 1
        elif not (INFO.match(line) or EXIT.match(line) or SECTION.match(line)
                  or (tool in VERSION and VERSION[tool].match(line))):
            raise Unattributed(f"{tool}: unexpected output in the lint step: {line}")
        i += 1
    if found != 1 or not raws:
        raise Unattributed(f"{tool}: the reviewdog report is incomplete")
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
        if not failed or any(job["conclusion"] not in ("success", "failure", "skipped") for job in jobs):
            sys.exit(f"{name}: unexpected job results.")
        try:
            lint_step = lint_step_name(tool)
            for job in failed:
                check_steps(tool, job["steps"], lint_step)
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
        image = image.removeprefix("docker://")
        subprocess.check_call(["docker", "pull", "-q", image])
        release = Path(args.release).resolve()
        print(f"yamllint=docker run --rm --pull never --entrypoint yamllint -v {release}:/w -w /w "
              f"{image} --format parsable", file=out)
    out.close()


HARMLESS_STDERR = {"rubocop": [], "typos": [], "yamllint": []}
PARSABLE = re.compile(r"^(?P<path>[^\s:][^:]*):\d+:\d+: \[(?P<level>error|warning)\] .+$")


def run_tool(tool, command, args, cwd, ok_codes):
    result = subprocess.run([*shlex.split(command), *args], cwd=cwd, capture_output=True, text=True)
    if result.returncode not in ok_codes:
        raise Unattributed(f"{tool}: baseline run failed ({result.returncode}): {result.stderr.strip()[:500]}")
    noise = [line for line in result.stderr.splitlines()
             if line.strip() and not any(re.search(p, line) for p in HARMLESS_STDERR[tool])]
    if noise:
        raise Unattributed(f"{tool}: baseline run reported on stderr: {noise[0][:300]}")
    return result.returncode, result.stdout


def rubocop_baseline(command, paths, release, scratch):
    summary_file = Path(scratch) / "rubocop-summary.json"
    code, output = run_tool("rubocop", command, ["--format", "json", "--out", str(summary_file), *paths], release, (0, 1))
    diagnostics = json.loads(output)["diagnostics"]
    summary = json.loads(summary_file.read_text())
    inspected = sorted(item["path"] for item in summary["files"])
    if inspected != sorted(paths) or summary["summary"]["inspected_file_count"] != len(paths):
        raise Unattributed(f"rubocop: baseline inspected {inspected}, expected {sorted(paths)}")
    if summary["summary"]["offense_count"] != len(diagnostics):
        raise Unattributed("rubocop: baseline output is incomplete")
    if (code == 1) != any(d["severity"] == "ERROR" for d in diagnostics):
        raise Unattributed(f"rubocop: exit status {code} does not match its findings")
    return {d["original_output"] for d in diagnostics}


def typos_baseline(command, paths, release):
    code, output = run_tool("typos", command, ["--format", "json", *paths], release, (0, 2))
    found = typos_diagnostics(output)
    if (code == 2) != bool(found):
        raise Unattributed(f"typos: exit status {code} does not match its findings")
    return found


def yamllint_baseline(command, paths, release):
    code, output = run_tool("yamllint", command, paths, release, (0, 1))
    lines = [line for line in output.splitlines() if line]
    for line in lines:
        match = PARSABLE.match(line)
        if not match or match.group("path") not in paths:
            raise Unattributed(f"yamllint: unexpected baseline output: {line}")
    if (code == 1) != any("[error]" in line for line in lines):
        raise Unattributed(f"yamllint: exit status {code} does not match its findings")
    return set(lines)


def typos_diagnostics(output):
    found = []
    for line in output.splitlines():
        item = json.loads(line)
        if item.get("type") != "typo":
            raise Unattributed(f"typos: unexpected baseline output: {line[:300]}")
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
                baseline = rubocop_baseline(commands[tool], paths, args.release, Path(args.diagnostics).parent)
                missing = [raw for raw in raws if raw not in baseline]
            elif tool == "typos":
                baseline = typos_baseline(commands[tool], paths, args.release)
                missing = [raw for raw in raws if json.loads(raw) not in baseline]
            else:
                baseline = yamllint_baseline(commands[tool], paths, args.release)
                missing = [raw for raw in raws if raw not in baseline]
            if missing:
                found = sorted(json.dumps(b) if isinstance(b, dict) else b for b in baseline)
                raise Unattributed(f"{tool}: not reproduced on the release tag:\n" + "\n".join(missing)
                                   + "\nRelease tag findings:\n" + ("\n".join(found[:50]) or "(none)"))
            print(f"{tool}: all {len(raws)} finding(s) reproduced on unchanged upstream files")
    except (Unattributed, ValueError, KeyError, TypeError, OSError) as error:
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
