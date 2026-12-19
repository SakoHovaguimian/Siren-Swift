#!/usr/bin/env python3
"""Siren Swift checks formatting without changing your files."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from reporting import group, publish, summarize, print_summary
from terminal import print_pretty

HERE = Path(__file__).resolve().parent
VERSION = "1.0.2"
CATALOG = HERE / "rules.json"
IGNORED = {".git", ".hg", ".svn", ".build", ".swiftpm", "DerivedData", "Pods", "Carthage", "node_modules"}


def catalog():
    entries = json.loads(CATALOG.read_text(encoding="utf-8"))
    if not isinstance(entries, list):
        raise ValueError("Expected a list of rules in rules.json.")
    rules = {}
    for entry in entries:
        if not isinstance(entry, dict) or type(entry.get("rule")) is not int:
            raise ValueError("Each entry in rules.json needs an integer rule number.")
        number = entry["rule"]
        if number in rules:
            raise ValueError(f"Rule {number} appears twice in rules.json.")
        if entry.get("mode") not in ("check", "review", "protection"):
            raise ValueError(f"Invalid mode for rule {number} in rules.json.")
        for field in ("title", "strength", "decision"):
            if not isinstance(entry.get(field), str) or not entry[field].strip():
                raise ValueError(f"Invalid {field} for rule {number} in rules.json.")
        rules[number] = dict(entry, code=f"{number:02d}")
    if set(rules) != set(range(1, 109)):
        raise ValueError("rules.json must contain exactly rules 01–108.")
    return rules


def settings(root, rules):
    file = root / ".siren.json"
    config = json.loads(file.read_text(encoding="utf-8")) if file.is_file() else {}
    if not isinstance(config, dict) or set(config) - {"include", "exclude", "disabledRules"}:
        raise ValueError(".siren.json accepts an object with include, exclude and disabledRules.")

    def paths(key, defaults):
        values = config.get(key, defaults)
        if not isinstance(values, list):
            raise ValueError(f"{key} must be an array of relative paths.")
        result = set()
        for item in values:
            if not isinstance(item, str) or not item or Path(item).is_absolute() or ".." in Path(item).parts:
                raise ValueError(f"Invalid relative path in {key}: {item!r}")
            path = root / item
            if path.resolve() != path:
                raise ValueError(f"Symlinks are not supported in {key}: {item}")
            if key == "include" and not path.exists():
                raise ValueError(f"Missing include path: {item}")
            result.add(path)
        return result

    disabled = config.get("disabledRules", [])
    if not isinstance(disabled, list) or any(type(i) is not int or i not in rules for i in disabled):
        raise ValueError("disabledRules must be an array of rule numbers from 1 through 108.")
    for i in set(disabled):
        del rules[i]
    if not rules:
        raise ValueError("Enable at least one rule in .siren.json.")
    return paths("include", ["."]), paths("exclude", [])


def source_paths(root, scope, files, includes, excludes):
    matches = set()

    def collect(path):
        if (path.suffix != ".swift" or path.name == "Package.swift" or path.match("Package@swift-*.swift")
                or path in excludes or path.is_symlink() or not path.is_file()):
            return
        name = path.relative_to(root).as_posix()
        if scope == "all" or group(name) == scope:
            matches.add(name)

    def fail(error):
        raise error

    for start in sorted(includes):
        if start in excludes or excludes.intersection(start.parents):
            continue
        if start.is_file():
            collect(start)
            continue
        for folder, dirs, names in os.walk(start, onerror=fail):
            base = Path(folder)
            dirs[:] = [d for d in dirs if d not in IGNORED and not d.endswith((".xcworkspace", ".xcodeproj"))
                       and base / d not in excludes and not (base / d).is_symlink()]
            for name in names:
                if name.endswith(".swift"):
                    collect(base / name)
    paths = sorted(matches)
    if files:
        selected = set()
        for target in files:
            p = (root / target).resolve().relative_to(root).as_posix()
            matches = {f for f in paths if p == "." or f == p or f.startswith(p + "/")}
            if not matches:
                raise ValueError(f"No Swift inputs for {target} in the selected scope.")
            selected.update(matches)
        paths = sorted(selected)
    if not paths:
        raise ValueError("No Swift sources in the selected scope.")
    return paths


def fingerprint(root, paths):
    digest = hashlib.sha256()
    for name in paths:
        digest.update(name.encode() + b"\0" + hashlib.sha256((root / name).read_bytes()).digest())
    return digest.hexdigest()


def run(args, scanner):
    root = args.root.expanduser().resolve()
    if not root.is_dir():
        raise ValueError(f"Invalid project directory: {root}")
    rules = catalog()
    includes, excludes = settings(root, rules)
    if args.rules:
        chosen = {int(x) for ids in args.rules for x in ids.split(",")}
        if not chosen.issubset(rules):
            raise ValueError("Use an enabled rule number from 01 through 108.")
        rules = {i: r for i, r in rules.items() if i in chosen}
    paths = source_paths(root, args.scope, args.files, includes, excludes)
    before = fingerprint(root, paths)
    output = subprocess.check_output([scanner, "--siren-scan"], input=json.dumps(paths).encode(), cwd=root)
    reports = json.loads(output)
    if [r["path"] for r in reports] != paths:
        raise ValueError("Incomplete scan. The checker did not return every selected file.")
    if paths != source_paths(root, args.scope, args.files, includes, excludes) or before != fingerprint(root, paths):
        raise ValueError("Sources changed during the scan. Rerun to get a consistent snapshot.")
    results = summarize(reports, rules, args.scope, before, f"siren-{VERSION}")
    if args.report:
        report = root / ".build" / "siren" / "report"
        publish(HERE, root, results, report)
    if args.format == "json":
        print(json.dumps(results, ensure_ascii=False, sort_keys=True, indent=2))
    elif args.format == "diagnostics":
        for f in results["findings"]:
            print(f"{f['path']}:{f['line']}:{f['column']}: {f['severity']}: "
                  f"[{f['rule']:02}] {f['message']}")
        print(f"{results['totals']['errors']} violations, {results['totals']['reviews']} reviews", file=sys.stderr)
    else:
        if args.format == "summary" or args.all_rules:
            print_summary(results, args.all_rules or bool(args.rules))
        else:
            print_pretty(results, expand_reviews=bool(args.reviews or args.rules or args.files))
        if args.report:
            print(f"\nReport  {report / 'index.html'}")
    return int(results["totals"]["errors"] > 0)


def main():
    parser = argparse.ArgumentParser(prog="siren", description=__doc__)
    parser.add_argument("--version", action="version", version=f"siren {VERSION}")
    parser.add_argument("--root", type=Path, default=Path.cwd(),
                        help="project to scan (default: current directory)")
    parser.add_argument("--scope", choices=["all", "app", "tests"], default="all")
    parser.add_argument("--rule", dest="rules", action="append", help="rule number or comma-separated list, repeatable")
    parser.add_argument("--file", dest="files", action="append", help="file or directory relative to the repository root, repeatable")
    parser.add_argument("--format", choices=["pretty", "summary", "diagnostics", "json"], default="pretty",
                        help="terminal report (default), counts table, plain diagnostics or JSON")
    parser.add_argument("--reviews", action="store_true",
                        help="expand nonblocking notes in the terminal report (automatic with --rule or --file)")
    parser.add_argument("--all-rules", action="store_true", help="show the summary table including rules with no findings")
    parser.add_argument("--report", action="store_true", help="write HTML, Markdown, CSV and JSON to .build/siren/report")
    # The Swift launcher supplies its own path ahead of the user arguments.
    scanner = Path(sys.argv[1])
    args = parser.parse_args(sys.argv[2:])
    if args.report and (args.scope != "all" or args.rules or args.files):
        parser.error("Use an unfiltered --report to preserve the full snapshot. Filter inside the report or omit --report.")
    try:
        return run(args, scanner)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        if isinstance(error, subprocess.CalledProcessError):
            print(f"Checker failed with exit code {error.returncode}. No result was published.", file=sys.stderr)
        else:
            print(f"Scan failed. {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
