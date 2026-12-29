#!/bin/bash
# Follows a release build on GitHub until it ends, and restarts it if it never got a Mac to run on. GitHub
# gives up on those after 15 minutes. Any other failure is only reported, because it needs a look.
# Stopping this script doesn't stop the build. Needs gh, signed in.
# Usage: tools/watch-release.sh [tag]    (without a tag: the newest release)
set -uo pipefail

repo=aseniah/bnet-mac-permfix
every=${EVERY:-30} # seconds
max_restarts=10    # over two hours

die() { echo "Error: $*" >&2; exit 1; }
say() { echo "$(date +%H:%M) $*"; }
runs() { gh api "repos/$repo/actions/workflows/release.yml/runs?event=push&per_page=30" --jq "[.workflow_runs[] | $1][0] // empty"; }
got_no_mac() { # prints true if run $1 failed only for want of a Mac, else false; fails if GitHub can't be asked
  local job jobs found
  jobs=$(gh api "repos/$repo/actions/runs/$1/jobs" \
    --jq '.jobs[] | select(.conclusion != "success" and .conclusion != "skipped") | .id') || return 1
  [ -n "$jobs" ] || { echo false; return; }
  for job in $jobs; do
    found=$(gh api "repos/$repo/check-runs/$job/annotations" \
      --jq 'any(.[]; .message | contains("not acquired by Runner"))') || return 1
    [ "$found" = true ] || { echo false; return; }
  done
  echo true
}

[ $# -le 1 ] || die "expected one tag"
command -v gh >/dev/null || die "this needs GitHub's command line tool: brew install gh"
gh auth status --hostname github.com >/dev/null 2>&1 || die "sign in first, with: gh auth login"

tag=${1:-$(runs .head_branch)}
[ -n "$tag" ] || die "found no release builds"

last="" restarts=0
while :; do
  # A hiccup of the network, or a build that isn't listed yet, only means asking again.
  IFS=' ' read -r id status result <<<"$(runs 'select(.head_branch == "'"$tag"'") | "\(.id) \(.status) \(.conclusion // "-")"' 2>/dev/null)"
  now=${status:-not listed yet}
  if [ "$now" = completed ]; then
    if [ "$result" = success ]; then
      say "$tag is published: https://github.com/$repo/releases/tag/$tag"
      exit 0
    fi
    no_mac=$(got_no_mac "$id" 2>/dev/null) || no_mac=unknown
    if [ "$no_mac" = false ]; then
      say "$tag wasn't published ($result): https://github.com/$repo/actions/runs/$id"
      exit 1
    elif [ "$no_mac" = true ]; then
      if [ "$restarts" -ge "$max_restarts" ]; then
        say "$tag still got no Mac after $max_restarts restarts. Try again later: tools/watch-release.sh $tag"
        exit 1
      fi
      restarts=$((restarts + 1))
      if gh run rerun "$id" --repo "$repo"; then
        say "$tag got no Mac. Restarted it ($restarts of $max_restarts)"
      else
        say "$tag got no Mac, and restarting it failed ($restarts of $max_restarts)"
      fi
    fi
  elif [ "$now" != "$last" ]; then
    say "$tag: ${now//_/ }"
  fi
  last=$now
  sleep "$every"
done
