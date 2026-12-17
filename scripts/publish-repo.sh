#!/usr/bin/env bash
# Phase 2 of the build, WITH the signing key (never run next to a PKGBUILD): sign the staged packages, add them to REPO_DIR, prune old versions
# and (re)create the signed repository databases.
#
# Layout of REPO_DIR (the site root):
#   wentthefox.gpg                         the public signing key
#   wentthefox/os/<arch>/<pkg>.pkg.tar.zst, .sig, wentthefox.db(.tar.zst)(.sig), wentthefox.files(...)
#
#   REPO_DIR   the tree published so far; updated in place
#   STAGE_DIR  the new package files from build-packages.sh
#   KEEP_VERSIONS  files kept per package (default 3)
#   GPG_PRIVATE_KEY (armored, passphrase protected) and GPG_PASSPHRASE in the environment
set -euo pipefail

repo=wentthefox
repo_dir=${REPO_DIR:?}
stage=${STAGE_DIR:?}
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

sign() { gpg --batch --yes --detach-sign --no-armor --local-user "$fpr" --output "$1.sig" "$1"; }

for a in "${arches[@]}"; do
    d=$repo_dir/$repo/os/$a
    mkdir -p "$d"
    # a published file is never replaced: its signature and checksum stay valid
    for f in "$stage/$a"/*.pkg.tar.*; do
        [ -e "$f" ] || continue
        t=$d/$(basename "$f")
        if [ ! -e "$t" ]; then cp "$f" "$t"; sign "$t"; echo "published $a/$(basename "$f")"; fi
    done

    cd "$d"
    # packages listed in removed.txt (REMOVED_FILE) are dropped with their signatures
    if [ -n "${REMOVED_FILE:-}" ] && [ -f "$REMOVED_FILE" ]; then
        while read -r name _; do
            case "$name" in ""|"#"*) continue ;; esac
            for f in "$name"-[0-9]*.pkg.tar.*; do
                [ -e "$f" ] && [ "${f%-*-*-*}" = "$name" ] && { echo "removing $a/$f"; rm -f "$f"; }
            done
        done < "$REMOVED_FILE"
    fi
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
