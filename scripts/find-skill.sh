#!/usr/bin/env bash
# Finds a skill by its name and prints the path of its SKILL.md. With --show, its text follows.
#   find-skill.sh [--show] CHECKOUT NAME
#   find-skill.sh [--show] CHECKOUT PLUGIN:NAME
#
# A plain name is looked up in this plugin, in the project, and among the user's own skills.
# PLUGIN:NAME is looked up in the installed plugins; of several versions, the newest counts.
# Exit 0: found. 1: not found. 2: wrong call.
set -u

show=''
[ "${1-}" = --show ] && { show=1; shift; }
[ $# -eq 2 ] && [ -d "$1" ] || { echo "usage: find-skill.sh [--show] CHECKOUT NAME" >&2; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
name=${2##*:} plugin=''
case $2 in *:*) plugin=${2%%:*} ;; esac
# The names become part of a search pattern.
case "$name$plugin" in *[!A-Za-z0-9._-]* | '') exit 1 ;; esac

first_file() { local file; for file in "$@"; do [ ! -f "$file" ] || { echo "$file"; return; }; done; }
newest() { local file best=''; while IFS= read -r file; do [ -n "$best" ] && [ ! "$file" -nt "$best" ] || best=$file; done; [ -z "$best" ] || echo "$best"; }

# The folders in which command-line tools keep skills and plugins, the running tool's own one first.
bases=("${CLAUDE_CONFIG_DIR:-${HOME:?}/.claude}")
for base in "$HOME"/.[!.]* "$HOME"/.config/* "$HOME"/.local/share/* "$HOME"/.local/state/*; do
  if [ -d "$base/skills" ] || [ -d "$base/plugins" ]; then bases+=("$base"); fi
done

own=$(sed -n 's/.*"name": *"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json" 2>/dev/null | head -n 1)
found=''
if [ -z "$plugin" ] || [ "$plugin" = "$own" ]; then found=$(first_file "$root/skills/$name/SKILL.md"); fi
if [ -z "$found" ] && [ -z "$plugin" ]; then
  found=$(find "$1" -maxdepth 5 \( -name node_modules -o -name .git \) -prune -o -path "*/skills/$name/SKILL.md" -print 2>/dev/null | sort | head -n 1)
fi
for base in "${bases[@]}"; do
  [ -z "$found" ] || break
  if [ -z "$plugin" ]; then found=$(first_file "$base/skills/$name/SKILL.md")
  elif [ -d "$base/plugins" ]; then
    found=$(find "$base/plugins" -maxdepth 8 \( -name node_modules -o -name .git \) -prune -o -type f \
      \( -path "*/$plugin/skills/$name/SKILL.md" -o -path "*/$plugin/*/skills/$name/SKILL.md" \) -print 2>/dev/null | newest)
  fi
done
[ -n "$found" ] || exit 1
echo "$found"
[ -z "$show" ] || { echo; cat "$found"; }
