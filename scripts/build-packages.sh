#!/usr/bin/env bash
# Phase 1 of the build, WITHOUT the signing key: build every package in packages/ (see fetch-packages.sh) that is not published yet.
# The PKGBUILDs are upstream code, so this runs as an unprivileged user in a clean environment; signing happens afterwards in publish-repo.sh.
#
#   REPO_DIR   the tree published so far (read only): wentthefox/os/<arch>/...
#   STAGE_DIR  where the new package files go: <arch>/<name>-<ver>-<rel>-<arch>.pkg.tar.zst
#
# A package version that is already in REPO_DIR is not rebuilt (its signature stays valid and its bytes never change). `any` packages are built once
# and staged for both architectures. Packages are built for each architecture on this x86_64 machine with makepkg's CARCH set to the target,
# so a PKGBUILD that compiles must follow CARCH (a Go PKGBUILD maps it to GOARCH).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
repo=wentthefox
repo_dir=${REPO_DIR:?}
stage=${STAGE_DIR:?}
arches=(x86_64 aarch64)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# published = listed (the file itself is usually not in the tree)
published() { # <arch> <file name>
    [ -e "$repo_dir/$repo/os/$1/$2" ] || grep -qF "  $repo/os/$1/$2" "$repo_dir/packages.sha256" 2>/dev/null
}
for a in "${arches[@]}"; do
    mkdir -p "$stage/$a"
    sed "s/^CARCH=.*/CARCH=\"$a\"/" /etc/makepkg.conf > "$work/makepkg-$a.conf"
    # no -debug packages: they are never published, and `makepkg --packagelist` lists one even when none gets built (a script), which would make a package look unpublished forever
    echo "OPTIONS+=(!debug)" >> "$work/makepkg-$a.conf"
    # published once, downloaded many times
    echo "COMPRESSZST=(zstd -c -T0 -19 -)" >> "$work/makepkg-$a.conf"
done

for pkgdir in "$root"/packages/*/; do
    [ -f "$pkgdir/PKGBUILD" ] || continue
    name=$(basename "$pkgdir")
    cd "$pkgdir"
    read -r -a pkgarch < <(bash -c 'source ./PKGBUILD; echo "${arch[@]}"')
    if [[ " ${pkgarch[*]} " == *" any "* ]]; then builds=(x86_64); else builds=("${pkgarch[@]}"); fi

    for b in "${builds[@]}"; do
        out=$work/out-$name-$b; mkdir -p "$out"
        export PKGDEST=$out
        # what this build would produce, and whether every file of it is already published (or staged by an earlier build)
        mapfile -t want < <(makepkg --config "$work/makepkg-$b.conf" --packagelist)
        missing=0
        for f in "${want[@]}"; do
            fa=${f##*-}; fa=${fa%%.pkg.tar*}              # arch field of <name>-<ver>-<rel>-<arch>.pkg.tar.zst
            dests=("$fa"); [ "$fa" = any ] && dests=("${arches[@]}")
            for d in "${dests[@]}"; do
                published "$d" "$(basename "$f")" || [ -e "$stage/$d/$(basename "$f")" ] || missing=1
            done
        done
        if [ "$missing" = 0 ]; then echo "$name ($b): already published, skipped"; continue; fi

        echo "$name ($b): building"
        makepkg --config "$work/makepkg-$b.conf" --nodeps --nocheck --cleanbuild --clean --noconfirm
        for f in "$out"/*.pkg.tar.*; do
            fa=${f##*-}; fa=${fa%%.pkg.tar*}
            dests=("$fa"); [ "$fa" = any ] && dests=("${arches[@]}")
            for d in "${dests[@]}"; do
                [ -e "$stage/$d/$(basename "$f")" ] || cp "$f" "$stage/$d/"
            done
        done
    done
    unset PKGDEST
done
echo "staged:"; ls "$stage"/*/ 2>/dev/null || true
