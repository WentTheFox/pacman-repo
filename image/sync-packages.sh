#!/bin/sh
# Init container: download every package file listed in this image that the volume does not have yet. Exits non-zero if one cannot be had,
# so that a pod never serves a database that lists a missing package. Files no longer listed are deleted RETAIN_DAYS after first being unlisted.
set -eu
manifest=${MANIFEST:-/srv/repo/packages.sha256}
dir=${PACKAGES_DIR:-/srv/packages}
url=${PACKAGES_URL:-https://github.com/WentTheFox/pacman-repo/releases/download/packages}
retain=${RETAIN_DAYS:-7}
[ -f "$manifest" ] || { echo "no package list in this image: nothing to do"; exit 0; }

matches() { [ -f "$2" ] && [ "$(sha256sum < "$2")" = "$1  -" ]; }

while read -r sum path; do
    file=$dir/$path
    rm -f "$file.unlisted"
    matches "$sum" "$file" && continue
    mkdir -p "${file%/*}"
    echo "downloading $path"
    wget -q -O "$file.part" "$url/${path##*/}"
    matches "$sum" "$file.part" || { echo "checksum mismatch: $path" >&2; rm -f "$file.part"; exit 1; }
    mv "$file.part" "$file"
done < "$manifest"

# the marker's age is how long the file has been unlisted (a rollback or an older pod may still want it)
find "$dir" -type f -name '*.pkg.tar.zst' | while read -r file; do
    grep -qF "  ${file#"$dir"/}" "$manifest" && continue
    if [ ! -e "$file.unlisted" ]; then
        : > "$file.unlisted"
    elif [ -n "$(find "$file.unlisted" -mtime "+$retain")" ]; then
        echo "deleting ${file#"$dir"/}"
        rm -f "$file" "$file.unlisted"
    fi
done
