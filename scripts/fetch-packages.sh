#!/usr/bin/env bash
# Fetch the PKGBUILD directory of every package in sources.txt into packages/<name> (generated, not committed).
#
# The PKGBUILD comes from the upstream repository's default branch (or the ref in sources.txt), so a packaging fix needs no release there.
# The version is the newest vX.Y.Z tag of that repository. pkgver and pkgrel are set here, in the fetched copy only, whatever the PKGBUILD says:
# pkgrel is 1 plus the number of commits since that tag that changed the packaging, so nobody bumps it by hand and a new release starts at 1.
# A pkgver that does not match the tag is logged so the upstream file can be fixed.
# A package made from release files lists them in `release-assets` next to its PKGBUILD; then the newest tag whose release has them all counts
# (the files appear some time after the tag).
# Also writes packages/versions.txt (`<name> <pkgver>-<pkgrel> <arch>...`, one per package) for the "is anything new" check.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=${PACKAGES_DIR:-$root/packages}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rm -rf "$out"; mkdir -p "$out"

# What the package is made of at a commit, leaving out what a release changes by itself (version and checksum lines) and what
# does not end up in the package (README.md, .SRCINFO).
packaging_state() { # <clone> <commit> <directory>
    git -C "$1" ls-tree -r "$2" -- "$3" | { grep -vE '/(PKGBUILD|README\.md|\.SRCINFO)$' || true; }
    if git -C "$1" cat-file -e "$2:$3/PKGBUILD" 2>/dev/null; then
        git -C "$1" show "$2:$3/PKGBUILD" | sed -E '/^(pkgver|pkgrel|(md5|sha[0-9]+|b2)sums(_[a-z0-9_]+)?)=/d'
    fi
}

# whether the release of a tag has every file in the list
has_assets() { # <repo> <tag> <list>
    local asset
    while read -r asset; do
        [[ -z "$asset" || "$asset" == \#* ]] && continue
        curl -fsSIL -o /dev/null "https://github.com/$1/releases/download/$2/${asset//@VER@/${2#v}}" 2>/dev/null || return 1
    done < "$3"
}

while read -r name repo path ref; do
    [[ -z "${name:-}" || "$name" == \#* ]] && continue
    url=https://github.com/$repo.git
    tags=$(git ls-remote --tags --refs "$url" 'v*' | sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -rV || true)
    [ -n "$tags" ] || { echo "::error::$name: no vX.Y.Z tag in $repo" >&2; exit 1; }

    git clone -q --filter=blob:none --sparse ${ref:+--branch "$ref"} "$url" "$tmp/$name"
    git -C "$tmp/$name" sparse-checkout set "$path"
    [ -f "$tmp/$name/$path/PKGBUILD" ] || { echo "::error::$name: $repo has no $path/PKGBUILD" >&2; exit 1; }
    cp -r "$tmp/$name/$path" "$out/$name"
    tag=
    for t in $tags; do
        if [ ! -f "$out/$name/release-assets" ] || has_assets "$repo" "$t" "$out/$name/release-assets"; then tag=$t; break; fi
        echo "$name: $t has no complete release yet"
    done
    [ -n "$tag" ] || { echo "::error::$name: no tag of $repo has the files in $path/release-assets" >&2; exit 1; }
    ver=${tag#v}
    pkgbuild=$out/$name/PKGBUILD

    cur=$(sed -n 's/^pkgver=\([^ #]*\).*/\1/p' "$pkgbuild" | head -n1)
    if [ "$cur" != "$ver" ]; then
        echo "::warning::$name: the PKGBUILD says pkgver=$cur but the newest tag is $tag; building $ver with pkgrel=1"
        sed -i "s/^pkgver=.*/pkgver=$ver/" "$pkgbuild"
    fi

    rel=1
    prev=$(packaging_state "$tmp/$name" "$tag" "$path")
    for commit in $(git -C "$tmp/$name" rev-list --reverse --first-parent "$tag..HEAD" -- "$path"); do
        state=$(packaging_state "$tmp/$name" "$commit" "$path")
        # packaging added after the release is its first build, not a change
        if [ -n "$prev" ] && [ "$state" != "$prev" ]; then rel=$((rel + 1)); fi
        prev=$state
    done
    sed -i "s/^pkgrel=.*/pkgrel=$rel/" "$pkgbuild"
    # read as text: the PKGBUILD is code from another repository and is only ever run by the build
    archs=$(sed -n 's/^arch=(\([^)]*\)).*/\1/p' "$pkgbuild" | head -n1 | tr -d "'\"")
    [ -n "$archs" ] || { echo "::error::$name: no one-line arch=() in the PKGBUILD" >&2; exit 1; }
    echo "$name $ver-$rel $archs" | tee -a "$out/versions.txt"
done < "$root/sources.txt"
