#!/usr/bin/env bash
# Checks the form of our skills, our agents and coder-loop's profiles.
#   tests/check.sh                         everything in this plugin
#   tests/check.sh skill <skill-dir>...
#   tests/check.sh agent <agent.md>...
#   tests/check.sh profile <profile.md>...
# Exit 0 = every target passes; each failure prints "FAIL <file>: <rule>".
set -u

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
usage() { echo "usage: check.sh [skill <skill-dir>... | agent <agent.md>... | profile <profile.md>...]" >&2; exit 2; }

if [ "$#" -eq 0 ]; then
  status=0 skills=0 agents=0 profiles=0
  for skill in "$root"/skills/*/; do
    "$0" skill "$skill" || status=1
    skills=$((skills + 1))
  done
  for agent in "$root"/agents/*.md; do
    "$0" agent "$agent" || status=1
    agents=$((agents + 1))
  done
  for profile in "$root"/skills/*/profiles/*.md; do
    [ -e "$profile" ] || continue
    "$0" profile "$profile" || status=1
    profiles=$((profiles + 1))
  done
  echo "$skills skills, $agents agents and $profiles profiles checked"
  exit "$status"
fi
case "$1" in skill | agent | profile) [ "$#" -gt 1 ] || usage ;; *) usage ;; esac

exec python3 -I - "$@" <<'PYEOF'
import json
import os
import re
import sys

mode, targets = sys.argv[1], sys.argv[2:]
failures = []

# Files of the project a skill works on, and files a skill writes while it runs.
PROJECT_FILES = {
    "README.md", "CHANGELOG.md", "CONTRIBUTING.md", "ARCHITECTURE.md", "SPEC.md", "PLAN.md", "TASKS.md", "SKILL.md",
    "plan.md", "STATE.md", "UNITS.md", ".loop-state.md", ".tasks-state.md", "revisions.md",
}

# Folders that belong to a skill, even when it doesn't have them.
OWN_FOLDERS = {"references", "profiles"}


def fail(path, rule):
    failures.append(path)
    print("FAIL %s: %s" % (path, rule))


def read_text(path):
    with open(path, encoding="utf-8", errors="ignore") as fh:
        return fh.read()


def parse_frontmatter(text):
    """Minimal `key: value` parser. Returns a dict, or None when it does not parse."""
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return None
    marks = [number for number, line in enumerate(lines) if line.strip() == "---"]
    if len(marks) < 2:
        return None
    data, key = {}, None
    for raw in lines[1:marks[1]]:
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if raw[0] in " \t":
            if key is None:
                return None
            data[key] = (data[key] + " " + raw.strip()).strip()
            continue
        m = re.match(r"^([A-Za-z0-9_-]+)\s*:\s*(.*)$", raw)
        if not m:
            return None
        key, val = m.group(1), m.group(2).strip()
        if val in (">", "|", ">-", "|-", ">+", "|+"):
            val = ""
        elif len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
            val = val[1:-1]
        data[key] = val
    return data


def plugin_of(skill_dir):
    """The plugin folder around a skill, and the plugin's name."""
    folder = os.path.abspath(skill_dir)
    while folder != os.path.dirname(folder):
        manifest = os.path.join(folder, ".claude-plugin", "plugin.json")
        if os.path.isfile(manifest):
            return folder, json.loads(read_text(manifest))["name"]
        folder = os.path.dirname(folder)
    return None, None


def list_files(skill_dir):
    out = []
    for folder, dirs, files in os.walk(skill_dir):
        dirs[:] = [d for d in dirs if d != ".git"]
        out += [os.path.join(folder, name) for name in files]
    return sorted(out)


# ---------------------------------------------------------------- skill rules

BANNED = ["Co-Authored-By", "Generated with"]
# A line that forbids or explains such text is not a leak.
MARKERS = ["never", "no ", "not ", "don't", "without", "forbid", "strip", "omit", "remove", "refuse", "grep"]
BACKTICK = re.compile(r"(?<!`)`([^`\n]+)`(?!`)")
MDLINK = re.compile(r"\[[^\]\n]*\]\(([^)\s]+)\)")
BUNDLED = re.compile(r"\$\{CLAUDE_(PLUGIN_ROOT|SKILL_DIR)\}/([\w./-]+)([<*{$]?)")


def check_header(skill_md, skill_dir, text):
    fm = parse_frontmatter(text)
    if fm is None:
        fail(skill_md, "frontmatter does not parse")
        return
    name, folder = fm.get("name", ""), os.path.basename(os.path.abspath(skill_dir))
    if name != folder:
        fail(skill_md, "name %r differs from its folder %r" % (name, folder))
    if not name.startswith("coder-"):
        fail(skill_md, "name does not start with coder-")
    desc = fm.get("description", "")
    if not desc:
        fail(skill_md, "description missing")
    total = len(desc) + len(fm.get("when_to_use", ""))
    if total > 1536:
        fail(skill_md, "description + when_to_use is %d characters (at most 1536)" % total)
    hidden = fm.get("disable-model-invocation", "").lower() == "true"
    if desc and not hidden and not desc.startswith("Use when"):
        fail(skill_md, 'description does not start with "Use when"')
    # Pre-approving the question tool gains nothing, and some versions then answer it themselves, with nothing.
    if "AskUserQuestion" in fm.get("allowed-tools", ""):
        fail(skill_md, "allowed-tools lists AskUserQuestion")


def check_text(path, body):
    for number, line in enumerate(body.splitlines(), 1):
        low = line.lower()
        for word in BANNED:
            if word.lower() in low and not any(marker in low for marker in MARKERS):
                fail(path, "line %d contains banned text %r" % (number, word))
    if re.search(r"@/|@~", body):
        fail(path, "contains an @/ or @~ path reference")


def check_references(path, body, skill_dir, names):
    """Every file and skill that a file of the skill names must exist."""
    root, plugin = plugin_of(skill_dir)
    here = os.path.dirname(path)
    missing = set()

    for m in BUNDLED.finditer(body):
        base = root if m.group(1) == "PLUGIN_ROOT" else skill_dir
        ref = m.group(2) if m.group(3) else m.group(2).rstrip(".")
        if m.group(3):
            ref = os.path.dirname(ref)  # the rest is a placeholder
        if base is None or not os.path.exists(os.path.join(base, ref)):
            missing.add(m.group(0))

    if plugin:
        for name in re.findall(r"\b%s:([a-z][a-z0-9-]*)" % re.escape(plugin), body):
            if not (os.path.isfile(os.path.join(root, "skills", name, "SKILL.md"))
                    or os.path.isfile(os.path.join(root, "agents", name + ".md"))):
                missing.add("%s:%s" % (plugin, name))

    if path.endswith(".md"):
        refs = [(m.group(1).split("#", 1)[0], True) for m in MDLINK.finditer(body)]
        fenced = re.sub(r"(?ms)^\s*```.*?^\s*```", "", body)
        refs += [(m.group(1).strip(), False) for m in BACKTICK.finditer(fenced)]
        for ref, is_link in refs:
            if not re.match(r"^[\w.-][\w./-]*\.md$", ref) or os.path.basename(ref) in PROJECT_FILES:
                continue
            first = ref.split("/", 1)[0]
            # A link always leads to a file of ours. A name in backticks can be a path in the project.
            ours = is_link or first in OWN_FOLDERS or os.path.isdir(os.path.join(skill_dir, first))
            if "/" in ref and not ref.startswith("..") and not ours:
                continue
            if ref in names or os.path.exists(os.path.join(here, ref)) or os.path.exists(os.path.join(skill_dir, ref)):
                continue
            missing.add(ref)

    for ref in sorted(missing):
        fail(path, "names something that does not exist: %s" % ref)


# Each skill starts with this, because PowerShell can't parse the lines that call our scripts.
WINDOWS = """**Before anything else:** is the platform of this session `win32`? Then stop here, even if a bash tool is at hand:
call no tool, start nothing, and answer only: "The sergios-tech skills need bash, on Linux, macOS or WSL. They
don't run in PowerShell or elsewhere in native Windows. Open a WSL terminal, start your session there and run the
command again. If you don't have WSL yet, `wsl --install` in PowerShell installs it."
"""


def check_windows(skill_md, text):
    if not re.search(r"\n---\n\s*# [^\n]+\n\n" + re.escape(WINDOWS), text):
        fail(skill_md, "the notice for native Windows does not follow the title, or differs")


def check_skill(skill_dir):
    skill_dir = skill_dir.rstrip("/") or skill_dir
    skill_md = os.path.join(skill_dir, "SKILL.md")
    if not os.path.isfile(skill_md):
        fail(skill_md, "missing")
        return
    text = read_text(skill_md)
    check_header(skill_md, skill_dir, text)
    check_windows(skill_md, text)

    lines = text.splitlines()
    if len(lines) > 500:
        fail(skill_md, "%d lines (at most 500)" % len(lines))
    for number, line in enumerate(lines, 1):
        # $0, $1 and so on are replaced by the skill's arguments, so a shell or awk one breaks.
        if re.search(r"\$[0-9]", line):
            fail(skill_md, "line %d has a $<digit>, which is replaced by an argument" % number)

    files = list_files(skill_dir)
    names = {os.path.basename(p) for p in files}
    for path in files:
        body = read_text(path)
        check_text(path, body)
        check_references(path, body, skill_dir, names)


def check_agent(path):
    if not os.path.isfile(path):
        fail(path, "missing")
        return
    body = read_text(path)
    fm = parse_frontmatter(body)
    if fm is None:
        fail(path, "frontmatter does not parse")
    else:
        if fm.get("name", "") + ".md" != os.path.basename(path):
            fail(path, "name %r differs from its file name" % fm.get("name", ""))
        if not fm.get("description"):
            fail(path, "description missing")
    check_text(path, body)
    check_references(path, body, os.path.dirname(os.path.abspath(path)), set())


# ---------------------------------------------------------------- profile rule

PROFILE_HEADINGS = [
    "Lanes", "Bases", "Run folder", "Stages", "Review", "Ship and merge", "Done transition",
    "Pre-approvable writes", "Hard stops", "Gate answers", "House rules",
]


def check_profile(path):
    if not os.path.isfile(path):
        fail(path, "missing")
        return
    text = re.sub(r"(?ms)^\s*```.*?^\s*```", "", read_text(path))
    found = [line[3:].strip() for line in text.splitlines() if line.startswith("## ")]
    if found != PROFILE_HEADINGS:
        missing = [h for h in PROFILE_HEADINGS if h not in found]
        extra = [h for h in found if h not in PROFILE_HEADINGS]
        detail = (["missing: " + ", ".join(missing)] if missing else []) + \
                 (["unexpected: " + ", ".join(extra)] if extra else [])
        fail(path, "wrong ## headings (%s)" % ("; ".join(detail) or "wrong order or repeated"))


for target in targets:
    before = len(failures)
    {"skill": check_skill, "agent": check_agent, "profile": check_profile}[mode](target)
    if len(failures) == before:
        print("PASS %s" % target.rstrip("/"))

sys.exit(1 if failures else 0)
PYEOF
