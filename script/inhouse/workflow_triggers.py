#!/usr/bin/env python3
"""Print which of the named workflows a pull request into inhouse triggers.

Usage: workflow_triggers.py BASE HEAD NAME...

The workflow files are read from HEAD, as GitHub does for pull_request
events. Only branch and path filters are evaluated; an unsupported filter
pattern is an error, so a caller never treats an unknown trigger as absent.
"""
import re
import subprocess
import sys

import yaml

BASE_BRANCH = "inhouse"


def git(*args):
    return subprocess.check_output(["git", *args])


def pattern_regex(pattern):
    if re.search(r"[?+\[\]]", pattern):
        raise ValueError(f"unsupported filter pattern: {pattern}")
    out, i = "", 0
    while i < len(pattern):
        if pattern.startswith("**/", i):
            out, i = out + "(?:.*/)?", i + 3
        elif pattern.startswith("**", i):
            out, i = out + ".*", i + 2
        elif pattern[i] == "*":
            out, i = out + "[^/]*", i + 1
        else:
            out, i = out + re.escape(pattern[i]), i + 1
    return re.compile(out + r"\Z")


def selected(value, patterns):
    """GitHub semantics: the last matching pattern wins; '!' negates."""
    result = False
    for pattern in patterns:
        negated = pattern.startswith("!")
        if pattern_regex(pattern[1:] if negated else pattern).match(value):
            result = not negated
    return result


def triggered(on, paths):
    if isinstance(on, str):
        on = [on]
    if isinstance(on, list):
        return "pull_request" in on
    if not isinstance(on, dict) or "pull_request" not in on:
        return False
    event = on["pull_request"] or {}
    if "branches" in event and not selected(BASE_BRANCH, event["branches"]):
        return False
    if "branches-ignore" in event and selected(BASE_BRANCH, event["branches-ignore"]):
        return False
    if "paths" in event:
        return any(selected(path, event["paths"]) for path in paths)
    if "paths-ignore" in event:
        return any(not selected(path, event["paths-ignore"]) for path in paths)
    return True


def main():
    base, head, *names = sys.argv[1:]
    paths = git("diff", "--no-renames", "--name-only", "-z", f"{base}...{head}").decode().split("\0")[:-1]
    workflows = {}
    listing = git("ls-tree", "-z", "--name-only", f"{head}:.github/workflows").decode().split("\0")[:-1]
    for name in listing:
        if not name.endswith((".yml", ".yaml")):
            continue
        document = yaml.safe_load(git("show", f"{head}:.github/workflows/{name}"))
        if isinstance(document, dict) and document.get("name") in names:
            # YAML 1.1 reads the bare key `on` as boolean true.
            workflows[document["name"]] = document.get("on", document.get(True))
    missing = set(names) - workflows.keys()
    if missing:
        sys.exit(f"workflow not found: {', '.join(sorted(missing))}")
    for name in names:
        if triggered(workflows[name], paths):
            print(name)


if __name__ == "__main__":
    main()
