"""Siren terminal output."""

import os
import shutil
import sys
import textwrap


# Icon, foreground and background for each status badge.
INFO = ("i", "137;202;255", "20;48;74")
PASS = ("✓", "91;230;175", "17;56;47")
REVIEW = ("!", "255;203;107", "65;47;20")
ERROR = ("✕", "255;128;140", "71;31;45")
MUTED = "156;174;198"
BRIGHT = "239;243;253"


def color(text, rgb, *, bold=False, background=None):
    force = os.environ.get("FORCE_COLOR")
    if os.environ.get("NO_COLOR") or force == "0":
        return text
    if not force and (not sys.stdout.isatty() or os.environ.get("TERM") == "dumb"):
        return text
    weight = "1;" if bold else ""
    fill = f";48;2;{background}" if background else ""
    return f"\033[{weight}38;2;{rgb}{fill}m{text}\033[0m"


def heading(style, label, title):
    icon, rgb, background = style
    badge = color(f" {icon} {label:<6} ", rgb, bold=True, background=background)
    return badge + "  " + color(title, BRIGHT, bold=True)


def count(n, name):
    return f"{n:,} {name}{'' if n == 1 else 's'}"


def rule_totals(rules, field, style):
    rows = [rule for rule in rules if rule[field]]
    code_width = max(len(rule["code"]) for rule in rows)
    title_width = max(len(rule["title"]) for rule in rows)
    for i, rule in enumerate(rows):
        branch = "   ╰─ " if i == len(rows) - 1 else "   ├─ "
        code = color(f"#{rule['code']:<{code_width}}", style[1], bold=True)
        total = color(f"× {rule[field]:,}", style[1], bold=True)
        print(f"{color(branch, MUTED)}{code}  {rule['title']:<{title_width}}   {total}")


def locations(findings, style):
    width = min(shutil.get_terminal_size().columns, 110)
    for item in findings:
        location = f"{item['path']}:{item['line']}:{item['column']}"
        code = f"#{item['rule']:02d}"
        indent = 8 + len(code)
        lines = textwrap.wrap(item["message"], width=max(24, width - indent),
                              break_long_words=False, break_on_hyphens=False)
        print()
        print("   " + color(location, BRIGHT, bold=True))
        print(color("   ╰─ ", MUTED) + color(code, style[1], bold=True) + "  " + lines[0])
        for line in lines[1:]:
            print(" " * indent + line)


def print_pretty(data, *, expand_reviews):
    totals = data["totals"]
    rules = data["rules"]
    app_files = data["targets"]["app"]["files"]
    test_files = data["targets"]["tests"]["files"]
    violations = count(totals["errors"], "violation")
    notes = count(totals["reviews"], "non-blocking review")
    dot = color("  ·  ", MUTED)

    print(heading(INFO, "SIREN", "Swift formatting"))
    if app_files and test_files:
        files = dot.join([f"{totals['files']:,} total", f"{app_files:,} app", f"{test_files:,} tests"])
    else:
        files = count(app_files, "app file") if app_files else count(test_files, "test file")
    print(color("   ├─ Files    ", MUTED) + files)
    if len(rules) == 1:
        print(color("   ╰─ Rule     ", MUTED) + f"#{rules[0]['code']}  {rules[0]['title']}")
    else:
        active = sum(1 for rule in rules if rule["errors"] or rule["reviews"])
        print(color("   ╰─ Rules    ", MUTED) + f"{len(rules)} total" + dot + f"{active} with findings")
    print()

    if totals["errors"]:
        affected = count(totals["affectedFiles"], "file")
        print(heading(ERROR, "ERRORS", f"{violations} in {affected}"))
        locations((f for f in data["findings"] if f["severity"] == "error"), ERROR)
        print()
        print(color("   Violations by rule", BRIGHT, bold=True))
        rule_totals(rules, "errors", ERROR)
        print()

    if totals["reviews"]:
        print(heading(REVIEW, "REVIEW", notes))
        if expand_reviews:
            locations((f for f in data["findings"] if f["severity"] == "review"), REVIEW)
        else:
            rule_totals(rules, "reviews", REVIEW)
            print(color("   Run ", MUTED) + color("siren --reviews", BRIGHT, bold=True)
                  + color(" for locations and suggestions.", MUTED))
        print()

    style, label = (ERROR, "FAIL") if totals["errors"] else (PASS, "PASS")
    print(heading(style, label, f"{violations}  ·  {notes}"))
