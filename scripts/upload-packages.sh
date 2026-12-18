#!/usr/bin/env bash
# Upload the package files that the previously published list does not have to the `packages` release, where the cluster downloads them from.
# Must succeed before the image that lists them is pushed.
#   upload-packages.sh <previous packages.sha256, may be empty or absent> <repo tree>     (needs GH_TOKEN and GH_REPO)
set -euo pipefail
previous=$1 tree=$2

declare -A files=() sums=()
while read -r sum path; do
    grep -qxF "$sum  $path" "$previous" 2>/dev/null && continue
    name=${path##*/}
    # an `any` package is listed once per architecture and uploaded once
    [ -z "${sums[$name]:-}" ] || [ "${sums[$name]}" = "$sum" ] || { echo "::error::two different files are called $name" >&2; exit 1; }
    sums[$name]=$sum
    files[$name]=$tree/$path
done < "$tree/packages.sha256"
[ "${#files[@]}" -gt 0 ] || { echo "nothing to upload"; exit 0; }

gh release view packages >/dev/null 2>&1 ||
    gh release create packages --latest=false --title "Package files" --notes "Storage for pacman.went.tf. Install from the pacman repository, not from here."
# --clobber: nothing published lists these names with these contents yet, so anything already there is left over from a failed run
gh release upload packages --clobber "${files[@]}"
