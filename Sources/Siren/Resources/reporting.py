"""Deterministic rule counts and local-only reports for Siren."""

import csv
import io
import json
import os
from collections import defaultdict


def group(path):
    folders = path.lower().split("/")[:-1]
    return "tests" if any(f == "test" or f.endswith("tests") for f in folders) else "app"


def totals(paths, findings):
    errors = [f for f in findings if f["severity"] == "error"]
    return dict(files=len(paths), errors=len(errors), reviews=len(findings) - len(errors),
                errorOccurrences=sum(f["occurrences"] for f in errors),
                affectedFiles=len({f["path"] for f in errors}),
                rulesWithErrors=len({f["rule"] for f in errors}),
                excluding96=sum(f["rule"] != 96 for f in errors))


def summarize(reports, rules, scope, digest, version):
    files = []
    findings = []
    by_rule = defaultdict(list)
    for result in reports:
        path = result["path"]
        if any(n < 1 or n > 108 for n in result["encountered"]):
            raise ValueError(f"Unknown rule in {path}.")
        observed = [n for n in result["encountered"] if n in rules]
        files.append(dict(path=path, target=group(path), lines=result["lines"], observed=observed))
        for f in result["findings"]:
            if f["rule"] not in rules:
                continue
            if f["path"] != path or f["severity"] not in {"error", "review"}:
                raise ValueError("Invalid diagnostic from Swift scanner.")
            if f["severity"] == "error" and rules[f["rule"]]["mode"] != "check":
                raise ValueError("A review or protection must never block formatting.")
            findings.append(f)
    findings.sort(key=lambda f: (f["path"], f["line"], f["column"], f["rule"], f["severity"], f["message"]))
    targets = {}
    for f in findings:
        by_rule[f["rule"]].append(f)
    for target in ("app", "tests"):
        targets[target] = totals([p for p in files if p["target"] == target],
                                 [f for f in findings if group(f["path"]) == target])
    rows = []
    for i, r in sorted(rules.items()):
        items = by_rule[i]
        row = dict(r)
        row["seenFiles"] = sum(i in p["observed"] for p in files)
        row["errorFiles"] = len({f["path"] for f in items if f["severity"] == "error"})
        row["errors"] = sum(f["severity"] == "error" for f in items)
        row["errorOccurrences"] = sum(f["occurrences"] for f in items if f["severity"] == "error")
        row["reviews"] = len(items) - row["errors"]
        for target in ("app", "tests"):
            group_items = [f for f in items if group(f["path"]) == target]
            row[target + "Errors"] = sum(f["severity"] == "error" for f in group_items)
            row[target + "Reviews"] = len(group_items) - row[target + "Errors"]
        rows.append(row)
    return dict(formatVersion=2, phase=1, checker=version, sourceSHA256=digest, scope=scope,
                totals=totals(files, findings), targets=targets, rules=rows, files=files, findings=findings)


def print_summary(data, show_empty):
    total = data["totals"]
    file_label = "file" if total["files"] == 1 else "files"
    print(f"Siren · {total['files']} Swift {file_label} · {total['affectedFiles']} with violations")
    print(f"{total['errors']:,} violations across {total['rulesWithErrors']} rules · "
          f"{total['excluding96']:,} excluding Rule 96 · {total['reviews']} nonblocking reviews")
    if total["errorOccurrences"] != total["errors"]:
        print(f"{total['errorOccurrences']:,} individual occurrences before grouping related findings.")
    print(f"\n{'Rule':<6}{'Subject':<35}{'Errors':>9}{'Files':>8}{'Review':>9}")
    for row in data["rules"]:
        if show_empty or row["errors"] or row["reviews"]:
            print(f"{row['code']:<6}{row['title']:<35}{row['errors']:>9,}{row['errorFiles']:>8}{row['reviews']:>9}")


def csv_table(rows):
    buf = io.StringIO()
    columns = ["code", "title", "mode", "errors", "errorOccurrences", "appErrors", "testsErrors", "errorFiles",
               "reviews", "appReviews", "testsReviews", "seenFiles", "strength", "decision"]
    writer = csv.DictWriter(buf, fieldnames=columns, extrasaction="ignore", lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
    return buf.getvalue()


def markdown(root, data, out):
    t = data["totals"]
    rows = data["rules"]
    lines = [
        "# Siren · Swift formatting",
        "",
        f"**{t['errors']:,} violations** across {t['rulesWithErrors']} rules in {t['affectedFiles']} of "
        f"{t['files']} Swift files. **{t['excluding96']:,}** remain when Rule 96 is excluded.",
        "",
        "[Browse individual findings](index.html) · [CSV](rules.csv) · [JSON](findings.json)",
        "",
        "Run `siren --report` from the repository root to refresh this report.",
        "",
        "| Scope | Scanned | Files with violations | Violations | Without 96 | Occurrences before grouping | Reviews |",
        "|---|---:|---:|---:|---:|---:|---:|"
    ]
    for name, counts in [("App", data["targets"]["app"]), ("Test targets", data["targets"]["tests"]), ("All", t)]:
        lines.append(f"| {name} | {counts['files']} | {counts['affectedFiles']} | {counts['errors']:,} "
                     f"| {counts['excluding96']:,} | {counts['errorOccurrences']:,} | {counts['reviews']} |")
    lines += [
        "", "## By rule", "",
        "App and Tests count actionable diagnostics. The Files column counts distinct files with a violation for that rule. "
        "Reviews require judgment and never fail the command. Each example points to an actual finding.",
        ""
    ]
    for row in rows:
        if row["errorOccurrences"] > row["errors"]:
            unit = "wrappers in a call chain" if row["rule"] == 57 else "labels in an argument list"
            lines.append(f"- Rule {row['code']} groups {unit}. It reports **{row['errors']} findings** "
                         f"for {row['errorOccurrences']} occurrences.")
    lines += ["",
        "| Rule | Subject | App | Tests | Total | Files | Reviews | Example |",
        "|---|---|---:|---:|---:|---:|---:|---|"
    ]
    samples = {}
    for f in data["findings"]:
        n = f["rule"]
        if n not in samples or samples[n]["severity"] == "review" and f["severity"] == "error":
            samples[n] = f
    for r in sorted(rows, key=lambda r: (-r["errors"], -r["reviews"], r["rule"])):
        sample = samples.get(r["rule"])
        if sample:
            path = root / sample["path"]
            example = f"[{path.name} L{sample['line']}](<{os.path.relpath(path, out)}#L{sample['line']}>)"
        elif r["mode"] == "protection":
            example = "Protection"
        elif not r["seenFiles"]:
            example = "No match"
        elif r["mode"] == "review":
            example = "Review only"
        else:
            example = "—"
        lines.append(f"| {r['code']} | {r['title']} | {r['appErrors']:,} | {r['testsErrors']:,} | "
                     f"{r['errors']:,} | {r['errorFiles']} | {r['reviews']} | {example} |")
    lines.extend(["", "## Reading the results", "",
                  "- A body can have two incorrect edges. "
                  "An argument list that needs expansion counts once. Each misaligned modifier and each line with trailing whitespace counts individually.",
                  "- Rule 80 indents modifiers one level after a single-line view and aligns them with the closing delimiter "
                  "of a multiline view. Later modifiers keep that column. "
                  "Rule 106 counts the spacing between modifiers separately.",
                  "- Rules 58, 59 and 99 protect syntax or literal contents. They do not produce violations. "
                  "No match means the scanner did not encounter a relevant form in this snapshot.",
                  "- Spacing accounts for mandatory expansion and compact guard exits. Rechecking after a change can reveal further spacing requirements. "
                  "Overlapping findings do not imply separate edits.",
                  "", f"Source snapshot \u0060{data['sourceSHA256']}\u0060 · Scanner \u0060{data['checker']}\u0060", ""])
    return "\n".join(lines)


def html(here, root, data):
    # Include only the local context around findings, with line numbers.
    context = {}
    needed = defaultdict(set)
    for f in data["findings"]:
        n = f["line"]
        hits = [s["line"] for s in f.get("sites", [])] or [n]
        for hit in hits:
            needed[f["path"]].update(range(max(1, hit-1), hit+2))
    for path, numbers in needed.items():
        lines = (root / path).read_text(encoding="utf-8").splitlines()
        context[path] = {str(n): lines[n-1] for n in sorted(numbers) if n <= len(lines)}
    payload = json.dumps(dict(data, context=context), ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    # Never interpret code or paths as HTML. The viewer uses textContent for these fields.
    payload = payload.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    template = (here / "viewer.html").read_text(encoding="utf-8")
    return template.replace("__REPORT_JSON__", payload)


def publish(here, root, data, out):
    if out.resolve() != out:
        raise ValueError("The report directory must be local to the project.")
    out.mkdir(parents=True, exist_ok=True)
    documents = {"rules.csv": csv_table(data["rules"]),
                 "findings.json": json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                 "by-rule.md": markdown(root, data, out), "index.html": html(here, root, data)}
    for name, contents in documents.items():
        tmp = out / f".{name}.{os.getpid()}.tmp"
        try:
            tmp.write_text(contents, encoding="utf-8")
            tmp.replace(out / name)
        finally:
            tmp.unlink(missing_ok=True)
