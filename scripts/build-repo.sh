#!/usr/bin/env bash
# Build every package under packages/, sign it, and (re)create the signed repository databases in $REPO_DIR.
#
# Layout produced (REPO_DIR is the site root):
#   wentthefox.gpg                         the public signing key
#   wentthefox/os/<arch>/<pkg>.pkg.tar.zst, .sig, wentthefox.db(.tar.zst)(.sig), wentthefox.files(...)
#
# A package version that is already in REPO_DIR is not rebuilt (its signature stays valid and its bytes never change). `any` packages are built once
# and copied into both architecture directories. Only the newest KEEP_VERSIONS files per package are kept.
# Runs as a normal user (makepkg refuses root) with GPG_PRIVATE_KEY (armored, passphrase protected) and GPG_PASSPHRASE in the environment.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
repo=wentthefox
repo_dir=${REPO_DIR:-$root/repo}
keep=${KEEP_VERSIONS:-3}
arches=(x86_64 aarch64)
: "${GPG_PRIVATE_KEY:?}" "${GPG_PASSPHRASE:?}"

work=$(mktemp -d)
export GNUPGHOME=$work/gnupg
trap 'gpgconf --kill all 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir -m 700 "$GNUPGHOME"
printf '%s' "$GPG_PASSPHRASE" > "$GNUPGHOME/pass"
printf 'pinentry-mode loopback\npassphrase-file %s/pass\n' "$GNUPGHOME" > "$GNUPGHOME/gpg.conf"
echo allow-loopback-pinentry > "$GNUPGHOME/gpg-agent.conf"
printf '%s\n' "$GPG_PRIVATE_KEY" | gpg --batch --quiet --import
fpr=$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')
[ -n "$fpr" ] || { echo "no secret key imported" >&2; exit 1; }
echo "signing with key $fpr"

# one makepkg config per target architecture (a repackaging PKGBUILD never runs the foreign binaries)
for a in "${arches[@]}"; do sed "s/^CARCH=.*/CARCH=\"$a\"/" /etc/makepkg.conf > "$work/makepkg-$a.conf"; done

sign() { gpg --batch --yes --detach-sign --no-armor --local-user "$fpr" --output "$1.sig" "$1"; }

for a in "${arches[@]}"; do mkdir -p "$repo_dir/$repo/os/$a"; done

for pkgdir in "$root"/packages/*/; do
    name=$(basename "$pkgdir")
    cd "$pkgdir"
    read -r -a pkgarch < <(bash -c 'source ./PKGBUILD; echo "${arch[@]}"')
    if [[ " ${pkgarch[*]} " == *" any "* ]]; then builds=(x86_64); else builds=("${pkgarch[@]}"); fi

    for b in "${builds[@]}"; do
        out=$work/out-$name-$b; mkdir -p "$out"
        export PKGDEST=$out
        # what this build would produce, and whether every file of it is already published
        mapfile -t want < <(makepkg --config "$work/makepkg-$b.conf" --packagelist)
        missing=0
        for f in "${want[@]}"; do
            fa=${f##*-}; fa=${fa%%.pkg.tar*}              # arch field of <name>-<ver>-<rel>-<arch>.pkg.tar.zst
            dests=("$fa"); [ "$fa" = any ] && dests=("${arches[@]}")
            for d in "${dests[@]}"; do [ -e "$repo_dir/$repo/os/$d/$(basename "$f")" ] || missing=1; done
        done
        if [ "$missing" = 0 ]; then echo "$name ($b): already published, skipped"; continue; fi

        echo "$name ($b): building"
        makepkg --config "$work/makepkg-$b.conf" --nodeps --nocheck --cleanbuild --clean --noconfirm
        for f in "$out"/*.pkg.tar.*; do
            fa=${f##*-}; fa=${fa%%.pkg.tar*}
            dests=("$fa"); [ "$fa" = any ] && dests=("${arches[@]}")
            for d in "${dests[@]}"; do
                t=$repo_dir/$repo/os/$d/$(basename "$f")
                # an `any` package comes out of every build of the PKGBUILD; the first copy wins so its signature stays valid
                if [ ! -e "$t" ]; then cp "$f" "$t"; sign "$t"; fi
            done
        done
    done
    unset PKGDEST
done

for a in "${arches[@]}"; do
    d=$repo_dir/$repo/os/$a
    cd "$d"
    # keep the newest $keep files of each package (version order), drop the rest with their signatures
    declare -A seen=()
    for f in *.pkg.tar.zst; do [ -e "$f" ] && seen[${f%-*-*-*}]=1; done
    for p in "${!seen[@]}"; do
        mapfile -t old < <(for f in "$p"-[0-9]*.pkg.tar.zst; do [ "${f%-*-*-*}" = "$p" ] && echo "$f"; done | sort -V | head -n "-$keep")
        for f in "${old[@]}"; do [ -n "$f" ] && { echo "pruning $a/$f"; rm -f "$f" "$f.sig"; }; done
    done
    unset seen
    rm -f "$repo".db* "$repo".files*
    if compgen -G '*.pkg.tar.zst' >/dev/null; then
        repo-add --quiet --sign --key "$fpr" "$repo.db.tar.zst" ./*.pkg.tar.zst
    fi
done

gpg --batch --export --armor "$fpr" > "$repo_dir/$repo.gpg"
echo "repository ready in $repo_dir"
