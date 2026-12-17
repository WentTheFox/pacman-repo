#!/usr/bin/env bash
# Entry point inside an archlinux container (see .github/workflows/build.yml and README "Building locally").
#   /src  the checkout, mounted read-only
#   /out  the repository tree (seeded from the previous image), read-write; ends up owned like /src
# makepkg refuses to run as root, so this installs the toolchain and hands over to an unprivileged user.
set -euo pipefail
: "${GPG_PRIVATE_KEY:?}" "${GPG_PASSPHRASE:?}"

pacman -Syu --noconfirm --needed base-devel git >/dev/null
id builder >/dev/null 2>&1 || useradd -m builder
cp -r /src /home/builder/work
chown -R builder: /home/builder/work /out

runuser -u builder -- env HOME=/home/builder REPO_DIR=/out \
    GPG_PRIVATE_KEY="$GPG_PRIVATE_KEY" GPG_PASSPHRASE="$GPG_PASSPHRASE" \
    KEEP_VERSIONS="${KEEP_VERSIONS:-3}" \
    bash /home/builder/work/scripts/build-repo.sh

chmod -R a+rX /out
chown -R --reference=/src /out
