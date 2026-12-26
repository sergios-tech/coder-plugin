#!/usr/bin/env bash
# Reads GitHub issues with gh, and nothing else. Safe to approve in advance: plain `gh api` is not,
# because it can write as well.
#   issue-read.sh repo CHECKOUT            the repository behind a checkout: repo=OWNER/NAME,
#       branch= (its default branch), commit= (the newest commit of it that the checkout holds) and
#       current=yes, or current=no with the commit that GitHub has
#   issue-read.sh new OWNER/NAME [LIMIT]   the newest open issues without an outcome, 10 by default:
#       "new NUMBER" for each, "done NUMBER: ..." for each one passed over, and at the end rest=,
#       the number of open issues it did not look at
#   issue-read.sh brief OWNER/NAME NUMBER  the newest brief of an issue: "ignored=..." for each one
#       that does not count, then brief=URL, author=, date=, an empty line and the text below its first
#       line, or brief=none
#
# A brief and every other outcome is a comment that starts with one of the lines below. Anyone can
# write such a comment on a public repository, so it counts only if its author may write to it.
# Exit 1: something could not be read, and gh has said why. 2: wrong call.
set -u

brief_line='## Brief: ready to start'
outcome_of() { # first line of a comment -> the outcome it stands for, or nothing
  case $1 in
    "$brief_line") echo "ready" ;;
    '## Triage: information needed') echo "needs information" ;;
    '## Triage: a maintainer decides') echo "needs a person" ;;
    '## Triage: no change planned') echo "declined" ;;
  esac
}

die() { echo "issue-read: $1" >&2; exit "${2:-1}"; }
usage() { die "usage: issue-read.sh repo CHECKOUT | new OWNER/NAME [LIMIT] | brief OWNER/NAME NUMBER" 2; }
number() { case $1 in '' | *[!0-9]* | ??????????*) usage ;; esac; }
repository() { # only a plain OWNER/NAME, because it becomes part of an address
  case $1 in */*/* | *[!A-Za-z0-9._/-]* | /* | */ | *..*) usage ;; */*) repo=$1 ;; *) usage ;; esac
}

known=' '
may_write() { # login -> 0 yes, 1 no; the reason for a no is in $why
  local login=$1 answer
  why='its author has no write access'
  case $login in *[!A-Za-z0-9_-]*) return 1 ;; esac
  case $known in *" $login=yes "*) return 0 ;; *" $login=no "*) return 1 ;; esac
  if answer=$(gh api "repos/$repo/collaborators/$login/permission" --jq .permission 2>&1 </dev/null); then
    case $answer in admin | maintain | write) known="$known$login=yes "; return 0 ;; esac
  else
    case $answer in
      *'HTTP 404'*) ;;
      # GitHub shows other people's rights only to those who can write themselves.
      *'push access'*) why='you may not see whether its author has write access'; return 1 ;;
      *) die "$answer" ;;
    esac
  fi
  known="$known$login=no "
  return 1
}

comments() { # number -> id, author, date, address and first line of each comment, oldest first
  gh api --paginate "repos/$repo/issues/$1/comments?per_page=100" --jq \
    '.[] | [.id, (.user.login // "?"), .created_at, .html_url, ((.body // "") | split("\n")[0] // "" | sub("\\s+$"; ""))] | @tsv' </dev/null
}

command -v gh >/dev/null 2>&1 || die "gh is not installed"
command=${1-}; [ $# -gt 0 ] && shift
case $command in
repo)
  [ $# -eq 1 ] && [ -n "$1" ] || usage
  cd -- "$1" || die "no such folder: $1"
  answer=$(gh repo view --json nameWithOwner,defaultBranchRef --jq '.nameWithOwner + " " + .defaultBranchRef.name' </dev/null) || exit 1
  repository "${answer%% *}"; branch=${answer#* }
  newest=$(gh api "repos/$repo/commits/$branch" --jq .sha </dev/null) || exit 1
  commit='' current=yes
  for ref in "$newest" "refs/remotes/upstream/$branch" "refs/remotes/origin/$branch" "refs/heads/$branch"; do
    commit=$(git rev-parse --verify --quiet --end-of-options "$ref^{commit}") && break
    current="no, GitHub has $newest"
  done
  [ -n "$commit" ] || die "the checkout holds no commit of $branch"
  printf 'repo=%s\nbranch=%s\ncommit=%s\ncurrent=%s\n' "$repo" "$branch" "$commit" "$current"
  ;;

new)
  [ $# -eq 1 ] || [ $# -eq 2 ] || usage
  repository "$1"; limit=${2:-10}; number "$limit"
  open=$(gh api --paginate "repos/$repo/issues?state=open&per_page=100" --jq \
    '.[] | select(.pull_request | not) | "\(.number) \(.comments)"' </dev/null) || exit 1
  found=0 rest=0
  while read -r issue count; do
    [ -n "$issue" ] || continue
    if [ "$found" -ge "$limit" ]; then rest=$((rest + 1)); continue; fi
    outcome='' later=0
    if [ "$count" -gt 0 ]; then
      rows=$(comments "$issue") || exit 1
      while IFS='	' read -r _ author date _ line; do
        [ -n "$author" ] || continue
        this=$(outcome_of "$line")
        if [ -n "$this" ] && may_write "$author"; then outcome="$this, by $author on ${date%T*}" later=0
        else later=$((later + 1)); fi
      done <<< "$rows"
    fi
    if [ -n "$outcome" ]; then echo "done $issue: $outcome, comments since then: $later"
    else echo "new $issue"; found=$((found + 1)); fi
  done <<< "$open"
  echo "rest=$rest"
  ;;

brief)
  [ $# -eq 2 ] || usage
  repository "$1"; number "$2"
  rows=$(comments "$2") || exit 1
  brief=''
  while IFS='	' read -r id author date url line; do
    [ "$line" = "$brief_line" ] || continue
    if may_write "$author"; then brief=$id by=$author on=$date at=$url
    else echo "ignored=$url by $author: $why"; fi
  done <<< "$rows"
  [ -n "$brief" ] || { echo "brief=none"; exit 0; }
  text=$(gh api "repos/$repo/issues/comments/$brief" --jq .body </dev/null) || exit 1
  printf 'brief=%s\nauthor=%s\ndate=%s\n\n' "$at" "$by" "$on"
  printf '%s\n' "$text" | tr -d '\r' | sed 1d | sed '/./,$!d'
  ;;

*) usage ;;
esac
