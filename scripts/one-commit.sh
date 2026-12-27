#!/usr/bin/env bash
# Turn the commits of a branch into one on top of its base, and prove that nothing else changed.
# Each step refuses to run out of order. Nothing here pushes: `prove` prints the command for that.
#
#   one-commit.sh check CHECKOUT [--base BRANCH] [--others-ok]   measure, and look for reasons to stop
#   one-commit.sh rebase CHECKOUT              replay the branch on the base
#   one-commit.sh continue CHECKOUT FILE...    go on: these files, from the root of the checkout, are resolved
#   one-commit.sh abort CHECKOUT               give the rebase up; the branch is as it was at `check`
#   one-commit.sh squash CHECKOUT [--stay-behind] < MESSAGE      keep the tip as backup/<branch>, make one commit
#   one-commit.sh prove CHECKOUT               one commit, same content, clean tree
#
# `check` fetches the base and the branch, and changes nothing else. The base is BRANCH, else the
# default branch of the remote. Without a remote, the local branch counts. The local base is never moved.
#
# Every step prints facts as key=value and ends with one line in capitals:
#   READY, REBASED, CONFLICT, ABORTED, SQUASHED, PROVED, NOT PROVED (<what>), STOPPED (<reason>), NOTHING (<reason>)
# Exit: 0 done, 1 stopped, a conflict, not proved or nothing to do, 2 wrong call or git error.
set -euo pipefail

die() { echo "one-commit: $*" >&2; exit 2; }
end() { echo "$1"; case $1 in READY | REBASED | ABORTED | SQUASHED | PROVED) exit 0 ;; *) exit 1 ;; esac; }
stop() { end "STOPPED ($*)"; }

[ "$#" -ge 2 ] || die "usage: one-commit.sh check|rebase|continue|abort|squash|prove CHECKOUT [...]"
step=$1 dir=$2; shift 2
root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $dir"
cd -- "$root"
store=$(git rev-parse --git-path one-commit)

fact() { printf '%s=%s\n' "$1" "$2"; }
keep() { fact "$1" "$2" >> "$store"; }             # the last line of a name counts
of() { [ ! -f "$store" ] || sed -n "s/^$1=//p" "$store" | tail -n 1; }
sha() { git rev-parse --verify --quiet --end-of-options "$1^{commit}"; }
short() { git rev-parse --short "$1"; }
quoted() { printf '%q' "$1"; } # for a command that somebody will copy into a shell
clean() { [ -z "$(git status --porcelain)" ]; }
busy() { # an operation that was left half way
  local name
  for name in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG; do
    [ ! -e "$(git rev-parse --git-path "$name")" ] || { echo "$name"; return; }
  done
}
expect() { # the step that must have come before, and the tip that it left
  case " $1 " in *" $(of step) "*) ;; *) die "$step comes after $1; the last step here was '$(of step)'" ;; esac
  [ "$(git symbolic-ref --quiet --short HEAD || echo none)" = "$(of branch)" ] || stop "the checkout is no longer on $(of branch)"
  [ "$(sha HEAD)" = "$(of tip)" ] || stop "the branch has moved since the last step"
  clean || stop "the working tree is no longer clean"
}

lost() { # reason: the rebased branch lacks something. No later step may take it for the result
  keep step lost
  stop "$1; to go back: git reset --hard $(short "$(of start)")"
}
other_files() { git diff --name-only --no-renames "$1" "$2" | LC_ALL=C sort; }
merges_kept() { # stops when a merge inside the branch held changes of its own that are not in the result
  local want=$1 merge auto files own='' unread='' # want: the merge of both sides, if it is known
  for merge in $(git rev-list --merges "$(of base_sha)..$(of start)"); do
    # A merge that had conflicts gives 1 and a tree with the markers in it, which differs where it was resolved.
    # Anything else is a git without this command, or a merge of more than two.
    auto=''
    if [ "$(git rev-list --parents -n 1 "$merge" | wc -w)" -eq 3 ]; then
      auto=$(git merge-tree --write-tree --no-messages "$merge^1" "$merge^2" 2>/dev/null) || [ $? -eq 1 ] || auto=''
    fi
    auto=$(printf '%s\n' "$auto" | sed -n '1p')
    if [ -z "$auto" ]; then
      unread="$unread $(short "$merge")"; fact unchecked "$(git log -1 --format='%h %s' "$merge")"
      continue
    fi
    # A file that is as it was before the rebase, or as the merge of both sides has it, has lost nothing.
    files=$(LC_ALL=C comm -12 <(other_files "$auto" "$merge") <(other_files "$(of start)" HEAD))
    [ -z "$want" ] || files=$(LC_ALL=C comm -12 <(printf '%s\n' "$files") <(other_files "$want" HEAD))
    [ -n "$files" ] || continue
    own="$own $(short "$merge")"; fact merge "$(git log -1 --format='%h %s' "$merge")"
    printf '%s\n' "$files" | sed 's/^/differs=/'
  done
  [ -z "$own" ] || lost "a rebase leaves merges out, and these held changes of their own:$own$unread"
  [ -z "$unread" ] || lost "a rebase leaves merges out, and git can't tell here whether these held changes of their own:$unread"
}
rebased() { # after the last replayed commit
  local tip want got
  tip=$(sha HEAD)
  keep tip "$tip"
  fact tip "$tip"
  fact ahead "$(git rev-list --count "$(of base_sha)..HEAD")"
  # Without conflicts the result must equal a merge of both sides. It doesn't when a merge inside
  # the branch held changes of its own, because a rebase leaves merges out.
  want=$(git merge-tree --write-tree "$(of base_sha)" "$(of start)" 2>/dev/null) || want=''
  got=$(git rev-parse "HEAD^{tree}")
  if [ "$want" = "$got" ]; then
    fact compared 'same content as a merge of both sides'
  elif [ -n "$want" ] && [ -z "$(of conflicts)" ]; then
    git diff --stat "$got" "$want"
    lost "the rebase lost changes that a merge inside the branch had made"
  else
    # What was resolved by hand may differ, so each merge is looked at by itself.
    merges_kept "$want"
  fi
  keep step rebased
  [ "$(sha HEAD)" != "$(of base_sha)" ] || end "NOTHING (the base already holds every change of the branch)"
  end REBASED
}
replay() { # runs a rebase command and reads what came out
  local out rc=0
  out=$("$@" 2>&1) || rc=$?
  if [ -n "$(busy)" ]; then
    keep conflicts yes
    fact commit "$(git log -1 --format='%h %s' REBASE_HEAD 2>/dev/null || echo unknown)"
    git diff --name-only --diff-filter=U | sed 's/^/conflict=/'
    [ -n "$(git diff --name-only --diff-filter=U)" ] || printf '%s\n' "$out" | tail -n 5
    end CONFLICT
  fi
  [ "$rc" -eq 0 ] || { printf '%s\n' "$out" | tail -n 5 >&2; die "git could not rebase; the branch is at $(short HEAD)"; }
  rebased
}
# shellcheck disable=SC2329
quiet_rebase() { git -c core.editor=true -c rebase.autoStash=false -c rebase.updateRefs=false rebase "$@"; }

case $step in
  check)
    base='' others=''
    while [ "$#" -gt 0 ]; do
      case $1 in
        --base) [ "$#" -ge 2 ] && [ -n "$2" ] || die "--base needs a branch"; base=$2; shift 2 ;;
        --others-ok) others=yes; shift ;;
        *) die "unknown argument: $1" ;;
      esac
    done
    [ -z "$(busy)" ] || stop "another git operation is under way: $(busy)"
    branch=$(git symbolic-ref --quiet --short HEAD) || stop "HEAD is on no branch"
    start=$(sha HEAD) || stop "the branch has no commit"
    if ! clean; then
      git status --porcelain | sed -n '1,20p'
      stop "uncommitted or new files: $(git status --porcelain | grep -c .)"
    fi
    remote=$(git config "branch.$branch.remote" || true)
    if [ -z "$remote" ] || [ "$remote" = . ]; then
      if git remote get-url origin >/dev/null 2>&1; then remote=origin; else remote=$(git remote | sed -n '1,1p'); fi
    fi
    base=${base#"$remote"/}
    lease=''
    if [ -n "$remote" ]; then
      refs=$(git ls-remote --symref "$remote" HEAD "refs/heads/$branch" 2>&1) || { printf '%s\n' "$refs" | tail -n 3; stop "$remote can't be read"; }
      [ -n "$base" ] || base=$(printf '%s\n' "$refs" | awk '$1 == "ref:" && $3 == "HEAD" { sub("refs/heads/", "", $2); print $2; exit }')
      [ -n "$base" ] || stop "$remote names no default branch; give --base"
      [ "$branch" != "$base" ] || stop "$branch is the base itself"
      git fetch --quiet "$remote" "+refs/heads/$base:refs/remotes/$remote/$base" 2>/dev/null || stop "$remote has no branch $base, or it can't be read"
      base_ref=$remote/$base base_sha=$(sha "refs/remotes/$remote/$base")
      lease=$(printf '%s\n' "$refs" | awk -v ref="refs/heads/$branch" '$2 == ref { print $1; exit }')
      if [ -n "$lease" ]; then
        git fetch --quiet "$remote" "$lease" 2>/dev/null || git fetch --quiet "$remote" "refs/heads/$branch" 2>/dev/null || stop "$remote/$branch can't be read"
        # Every commit there must be in the branch, or have been in it at some time: a branch that was
        # rebased or squashed after its last push no longer holds the commits that were pushed.
        # shellcheck disable=SC2046
        unseen=$(git log --format='unseen=%h %an: %s' "$lease" --not HEAD $(git reflog show --format=%H "refs/heads/$branch" -- 2>/dev/null | sort -u | sed -n '1,1000p')) ||
          die "cannot compare with $remote/$branch"
        if [ -n "$unseen" ]; then
          printf '%s\n' "$unseen" | sed -n '1,10p'
          stop "$remote/$branch has commits that were never in this checkout"
        fi
      fi
    else
      if [ -z "$base" ]; then
        for name in main master; do ! sha "refs/heads/$name" >/dev/null || { base=$name; break; }; done
      fi
      [ -n "$base" ] || stop "no remote, and no branch main or master; give --base"
      [ "$branch" != "$base" ] || stop "$branch is the base itself"
      base_ref=$base base_sha=$(sha "refs/heads/$base") || stop "no such branch: $base"
    fi
    fork=$(git merge-base "$base_sha" HEAD) || stop "$branch and $base_ref have no common commit"
    behind=$(git rev-list --count "HEAD..$base_sha") ahead=$(git rev-list --count --no-merges "$base_sha..HEAD")
    fact branch "$branch"; fact base "$base_ref"; fact base_sha "$base_sha"; fact start "$start"
    fact behind "$behind"; fact ahead "$ahead"; fact merges "$(git rev-list --count --merges "$base_sha..HEAD")"
    fact remote "${remote:-none}"; fact pushed "${lease:-never}"
    git log --reverse --no-merges --format='commit=%h %s' "$base_sha..HEAD" | sed -n '1,60p'
    [ "$start" != "$fork" ] || end "NOTHING ($branch has no commit that $base_ref lacks)"
    me=$(git config user.email || true)
    strangers=$(git log --no-merges --format='%an <%ae>' "$base_sha..HEAD" | grep -vF "<$me>" | sort -u || true)
    if [ -n "$strangers" ] && [ -z "$others" ]; then
      printf '%s\n' "$strangers" | sed 's/^/author=/'
      stop "the branch holds commits by others"
    fi
    {
      fact branch "$branch"; fact base "$base_ref"; fact base_sha "$base_sha"; fact start "$start"; fact tip "$start"
      fact fork "$fork"; fact behind "$behind"; fact remote "$remote"; fact lease "$lease"; fact step checked
    } > "$store"
    end READY
    ;;
  rebase)
    expect checked
    if [ "$(of behind)" -eq 0 ]; then end "NOTHING (the branch is level with $(of base))"; fi
    replay quiet_rebase --no-fork-point "$(of base_sha)"
    ;;
  continue)
    [ -n "$(of conflicts)" ] && [ "$(of step)" = checked ] && [ -n "$(busy)" ] || die "no rebase of this script is under way"
    for file in "$@"; do
      # A file that is gone was deleted on purpose. One with markers is not resolved.
      if [ -f "$file" ] && grep -qE '^(<<<<<<<|>>>>>>>)( |$)' -- "$file"; then fact markers "$file"; stop "conflict markers are still in $file"; fi
      git add -A -- "$file" || die "cannot add $file"
    done
    left=$(git diff --name-only --diff-filter=U)
    [ -z "$left" ] || { printf '%s\n' "$left" | sed 's/^/conflict=/'; end CONFLICT; }
    replay quiet_rebase --continue
    ;;
  abort)
    [ "$(of step)" = checked ] && [ -n "$(busy)" ] || die "no rebase of this script is under way"
    git rebase --abort
    [ "$(sha HEAD)" = "$(of start)" ] || die "the branch is not where it was; its old tip is $(of start)"
    end ABORTED
    ;;
  squash)
    stay=''
    case "$#,${1:-}" in 0,) ;; 1,--stay-behind) stay=yes ;; *) die "squash takes only --stay-behind; the message comes from the input" ;; esac
    message=$(cat)
    case $message in *[![:space:]]*) ;; *) die "the message is empty" ;; esac
    expect "checked rebased"
    if [ "$(of step)" = checked ] && [ "$(of behind)" -gt 0 ] && [ -z "$stay" ]; then
      stop "the branch is $(of behind) commits behind $(of base): rebase first, or use --stay-behind"
    fi
    onto=$(git merge-base "$(of base_sha)" HEAD) tip=$(of tip) branch=$(of branch)
    backup=backup/$branch n=2
    while git show-ref --quiet "refs/heads/$backup" || ! git update-ref "refs/heads/$backup" "$tip" '' 2>/dev/null; do
      [ "$n" -lt 100 ] || die "no free name for a backup of $branch"
      backup=backup/$branch-$n n=$((n + 1))
    done
    back() { git reset --quiet --soft "$tip"; git update-ref -d "refs/heads/$backup" "$tip"; }
    trap 'back; exit 130' INT TERM HUP
    git reset --quiet --soft "$onto"
    if ! out=$(printf '%s\n' "$message" | git commit --quiet --cleanup=whitespace -F - 2>&1); then
      back
      printf '%s\n' "$out" | tail -n 20
      clean || git status --porcelain | sed 's/^/changed=/' | sed -n '1,20p'
      stop "git refused the commit, most likely a hook; the branch is back at $(short "$tip")"
    fi
    trap - INT TERM HUP
    keep tip "$(sha HEAD)"; keep before "$tip"; keep backup "$backup"; keep onto "$onto"; keep step squashed
    fact backup "$backup"; fact commit "$(git log -1 --format='%h %s')"
    fact back "git -C $(quoted "$root") reset --hard $(quoted "$backup")"
    end SQUASHED
    ;;
  prove)
    case "$(of step)" in squashed | rebased | checked) ;; *) die "nothing to prove yet" ;; esac
    wrong=''
    no() { wrong="$wrong${wrong:+; }$1"; }
    [ "$(git symbolic-ref --quiet --short HEAD || echo none)" = "$(of branch)" ] || no "not on $(of branch)"
    count=$(git rev-list --count "$(of base_sha)..HEAD") behind=$(git rev-list --count "HEAD..$(of base_sha)")
    fact commits "$count"; fact behind "$behind"
    [ "$count" -eq 1 ] || no "$count commits instead of one"
    before=$(of before); before=${before:-$(of tip)}
    if git diff --quiet "$before" HEAD; then fact content "same as $(short "$before")"; else git diff --stat "$before" HEAD; no "the content differs from $(short "$before")"; fi
    if clean; then fact tree clean; else git status --porcelain | sed -n '1,20p'; no "the tree is not clean"; fi
    [ "$behind" -eq 0 ] || fact note "the branch stays $behind commits behind $(of base)"
    if [ -n "$(of remote)" ]; then
      name=$(quoted "$(of branch)") to=$(quoted "$(of remote)")
      if [ "$(of lease)" = "$(sha HEAD)" ]; then fact push 'nothing to push'
      elif [ -n "$(of lease)" ]; then fact push "git -C $(quoted "$root") push --force-with-lease=refs/heads/$name:$(of lease) $to $name"
      else fact push "git -C $(quoted "$root") push --set-upstream $to $name"; fi
    fi
    [ -z "$wrong" ] || end "NOT PROVED ($wrong)"
    end PROVED
    ;;
  *) die "unknown step: $step" ;;
esac
