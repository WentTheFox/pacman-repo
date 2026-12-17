#!/usr/bin/env bash
# Fetch the PKGBUILD directory of every package in sources.txt into packages/<name> (generated, not committed).
#
# The PKGBUILD comes from the upstream repository's default branch (or the ref in sources.txt), so a packaging fix needs no release there.
# The version is the newest vX.Y.Z tag of that repository: when the PKGBUILD says something else (a release that did not touch it),
# pkgver is set to the tag and pkgrel to 1 here, in the fetched copy only. A mismatch is logged so the upstream file can be fixed.
# Also writes packages/versions.txt (`<name> <pkgver>-<pkgrel>`, one per package) for the "is anything new" check.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=${PACKAGES_DIR:-$root/packages}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rm -rf "$out"; mkdir -p "$out"

while read -r name repo path ref; do
    [[ -z "${name:-}" || "$name" == \#* ]] && continue
    url=https://github.com/$repo.git
    tag=$(git ls-remote --tags --refs "$url" 'v*' | sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 || true)
    [ -n "$tag" ] || { echo "::error::$name: no vX.Y.Z tag in $repo" >&2; exit 1; }
    ver=${tag#v}

    git clone -q --depth 1 --filter=blob:none --sparse ${ref:+--branch "$ref"} "$url" "$tmp/$name"
    git -C "$tmp/$name" sparse-checkout set "$path"
    [ -f "$tmp/$name/$path/PKGBUILD" ] || { echo "::error::$name: $repo has no $path/PKGBUILD" >&2; exit 1; }
    cp -r "$tmp/$name/$path" "$out/$name"
    pkgbuild=$out/$name/PKGBUILD

    cur=$(sed -n 's/^pkgver=\([^ #]*\).*/\1/p' "$pkgbuild" | head -n1)
    if [ "$cur" != "$ver" ]; then
        echo "::warning::$name: the PKGBUILD says pkgver=$cur but the newest tag is $tag; building $ver with pkgrel=1"
        sed -i "s/^pkgver=.*/pkgver=$ver/; s/^pkgrel=.*/pkgrel=1/" "$pkgbuild"
    fi
    rel=$(sed -n 's/^pkgrel=\([^ #]*\).*/\1/p' "$pkgbuild" | head -n1)
    echo "$name $ver-$rel" | tee -a "$out/versions.txt"
done < "$root/sources.txt"
