#!/bin/bash
# Publishes a new version: commits its release notes, pushes main and a tag, which starts the build on
# GitHub, then follows the build.
# Usage: tools/release.sh 1.2.1 "The app now ..."
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "Error: $*" >&2; exit 1; }

version=${1:-}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "expected a version that looks like 1.2.1"
notes=${2:-}
[[ "$notes" =~ [^[:space:]] ]] || die "expected release notes after the version"
[ $# -eq 2 ] || die "put the release notes in quotes"
tag="v$version"

[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "must be on main"
[ -z "$(git status --porcelain)" ] || die "there are uncommitted changes; commit or stash them first"
git fetch --quiet --tags origin
git merge-base --is-ancestor origin/main HEAD || die "GitHub has commits that aren't here; pull first"

newest=$(git tag --list 'v*' | sort -V | tail -1)
if [ -n "$newest" ]; then
  [ "$tag" != "$newest" ] || die "$tag already exists. To follow its build: tools/watch-release.sh $tag"
  [ "$(printf '%s\n' "$newest" "$tag" | sort -V | tail -1)" = "$tag" ] || die "$tag is older than $newest"
fi

echo "About to publish $tag on GitHub. Changes${newest:+ since $newest}:"
git --no-pager log --format='  %h %s' "${newest:+$newest..}HEAD"
printf '\nRelease notes:\n%s\n\n' "$notes"
read -r -p "Publish? (y/N) " answer
[[ "$answer" =~ ^[Yy]$ ]] || { echo "Stopped. Nothing was changed."; exit 0; }

printf '%s\n' "$notes" > release-notes.md
git add release-notes.md
git diff --cached --quiet || git commit -qm "Release $tag"
git tag "$tag"
if ! git push --atomic origin main "refs/tags/$tag"; then # both or neither
  git tag -d "$tag" >/dev/null
  die "the push failed, so nothing was published. Run this again to retry"
fi
echo "Following the build. Control-C stops only the following; to go on later: tools/watch-release.sh $tag"
exec tools/watch-release.sh "$tag"
