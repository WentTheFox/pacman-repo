#!/usr/bin/env bash
# Entry point inside an archlinux container (see .github/workflows/build.yml and README "Building locally").
#   /src  the checkout including the fetched packages/, mounted read-only
#   /out  the repository tree (seeded from the previous image), read-write; ends up owned like /src
# Phase 1 builds the packages as user `builder` in a clean environment WITHOUT the signing key; phase 2 signs and updates the repository as user
# `signer`, which is the only one that gets the key. The upstream PKGBUILDs therefore never run where the key is.
set -euo pipefail
: "${GPG_PRIVATE_KEY:?}" "${GPG_PASSPHRASE:?}"

pacman -Syu --noconfirm --needed base-devel git >/dev/null
for u in builder signer; do id "$u" >/dev/null 2>&1 || useradd -m "$u"; done
cp -r /src /home/builder/work
chown -R builder: /home/builder/work
chmod -R a+rX /out

# build dependencies of the PKGBUILDs (read as the unprivileged user)
makedeps=$(runuser -u builder -- bash -c 'for f in /home/builder/work/packages/*/PKGBUILD; do (source "$f"; echo "${makedepends[@]}"); done' | tr ' ' '\n' | sort -u | grep -v '^$' || true)
# shellcheck disable=SC2086
[ -z "$makedeps" ] || pacman -S --noconfirm --needed $makedeps >/dev/null

stage=/stage
install -d -o builder -m 755 "$stage"   # outside builder's home (mode 700) so that the signer can read it
runuser -u builder -- env -i HOME=/home/builder PATH=/usr/local/bin:/usr/bin LANG=C.UTF-8 \
    REPO_DIR=/out STAGE_DIR="$stage" bash /home/builder/work/scripts/build-packages.sh

chown -R signer: /out
chmod -R a+rX "$stage"
runuser -u signer -- env HOME=/home/signer PATH=/usr/local/bin:/usr/bin LANG=C.UTF-8 \
    GPG_PRIVATE_KEY="$GPG_PRIVATE_KEY" GPG_PASSPHRASE="$GPG_PASSPHRASE" KEEP_VERSIONS="${KEEP_VERSIONS:-3}" \
    REPO_DIR=/out STAGE_DIR="$stage" REMOVED_FILE=/src/removed.txt bash /src/scripts/publish-repo.sh

chmod -R a+rX /out
chown -R --reference=/src /out
