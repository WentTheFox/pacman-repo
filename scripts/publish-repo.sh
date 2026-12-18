#!/usr/bin/env bash
# Phase 2 of the build, WITH the signing key (never run next to a PKGBUILD): sign the staged packages, add them to REPO_DIR, prune old versions
# and (re)create the signed repository databases.
#
# Layout of REPO_DIR (the site root):
#   wentthefox.gpg                         the public signing key
#   packages.sha256                        every published package file (most are not in this tree, see image/sync-packages.sh)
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

# The package files are not all here: the published image carries only this list of them (`<sha256>  <path>`), and the databases are
# updated in place. A file that is present but not listed (a new one, or a tree from before the list existed) gets listed.
manifest=$repo_dir/packages.sha256
declare -A listed=()
if [ -f "$manifest" ]; then
    while read -r sum path; do listed[$path]=$sum; done < "$manifest"
fi

for a in "${arches[@]}"; do
    rel_dir=$repo/os/$a
    d=$repo_dir/$rel_dir
    mkdir -p "$d"
    added=()
    # a published file is never replaced: its signature and checksum stay valid
    for f in "$stage/$a"/*.pkg.tar.*; do
        [ -e "$f" ] || continue
        n=$(basename "$f")
        if [ -z "${listed[$rel_dir/$n]:-}" ] && [ ! -e "$d/$n" ]; then
            cp "$f" "$d/$n"; sign "$d/$n"; added+=("$n"); echo "published $a/$n"
        fi
    done

    cd "$d"
    for f in *.pkg.tar.zst; do
        [ -e "$f" ] && [ -z "${listed[$rel_dir/$f]:-}" ] && listed[$rel_dir/$f]=$(sha256sum < "$f" | cut -d' ' -f1)
    done

    drop() { echo "$1 $a/$2"; rm -f "$2" "$2.sig"; unset "listed[$rel_dir/$2]"; }
    names() { local k; for k in "${!listed[@]}"; do [ "${k%/*}" = "$rel_dir" ] && echo "${k##*/}"; done; return 0; }

    # packages listed in removed.txt (REMOVED_FILE) are dropped with their signatures
    removed=()
    if [ -n "${REMOVED_FILE:-}" ] && [ -f "$REMOVED_FILE" ]; then
        while read -r name _; do
            case "$name" in ""|"#"*) continue ;; esac
            removed+=("$name")
            for f in $(names); do
                [ "${f%-*-*-*}" = "$name" ] && drop removing "$f"
            done
        done < "$REMOVED_FILE"
    fi
    # keep the newest $keep files of each package (version order), drop the rest with their signatures
    for p in $(names | sed -E 's/(-[^-]+){3}$//' | sort -u); do
        for f in $(names | { grep -E "^$(printf '%s' "$p" | sed 's/[.+]/\\&/g')(-[^-]+){3}$" || true; } | sort -V | head -n "-$keep"); do
            drop pruning "$f"
        done
    done

    db=$repo.db.tar.zst
    if [ -f "$db" ]; then
        # the names the database holds (its entries are <name>-<version>-<rel>/)
        indb=$(bsdtar -tf "$db" | sed -n -E 's|^(.+)-[^-/]+-[^-/]+/$|\1|p')
        for name in "${removed[@]}"; do
            if grep -qxF "$name" <<<"$indb"; then repo-remove --quiet --sign --key "$fpr" "$db" "$name"; fi
        done
        if [ "${#added[@]}" -gt 0 ]; then repo-add --quiet --sign --key "$fpr" "$db" "${added[@]}"; fi
    else
        # no database yet: it can only be made from the files themselves
        for f in $(names); do [ -e "$f" ] || { echo "$a: no database, and $f is not here to make one" >&2; exit 1; }; done
        if compgen -G '*.pkg.tar.zst' >/dev/null; then repo-add --quiet --sign --key "$fpr" "$db" ./*.pkg.tar.zst; fi
    fi
    rm -f "$repo".db*.old* "$repo".files*.old*   # repo-add's backups
done

for path in "${!listed[@]}"; do echo "${listed[$path]}  $path"; done | sort -k2 > "$manifest"

gpg --batch --export --armor "$fpr" > "$repo_dir/$repo.gpg"
echo "repository ready in $repo_dir"
