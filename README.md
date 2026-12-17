# pacman-repo

The Arch Linux package repository `wentthefox`, served at <https://pacman.went.tf/wentthefox/os/$arch/> for `x86_64` and `aarch64`.
Only public WentTheFox software is published here.

## Use it

Add the repository to `/etc/pacman.conf`:

```ini
[wentthefox]
SigLevel = Required DatabaseOptional
Server = https://pacman.went.tf/$repo/os/$arch
```

Trust the signing key once. Check the fingerprint against this README, not only against the server:

```sh
curl -fsSL https://pacman.went.tf/wentthefox.gpg | sudo pacman-key --add -
sudo pacman-key --lsign-key 1C498D6FBF17D4211AD71139AB760BC6CDE28BB2
sudo pacman -Sy foxcloud
```

Signing key: "WentTheFox pacman repository", ed25519, fingerprint
`1C49 8D6F BF17 D421 1AD7  1139 AB76 0BC6 CDE2 8BB2`, expires 2031-12-16 (the public key is also in `keys/wentthefox.asc`).

## How it works

Each package is a folder with a `PKGBUILD`. CI builds them in an Arch container, signs the packages and the repository database with the key kept in the
GitHub secrets `GPG_PRIVATE_KEY` and `GPG_PASSPHRASE`, and publishes the whole tree as an nginx image (`ghcr.io/wentthefox/pacman-repo`).
The cluster that hosts it only serves files and never sees the key.

## Packages

| Package | What | Source |
|---|---|---|
| `foxcloud` | FoxCloud CLI, daemon (systemd user service) and tray | repackages the upstream release archives |
| `foxcloud-plasmoid` | Plasma 6 system tray widget for FoxCloud | same archive, `any` |

Next: `dev-stack-tray` (needs a tag and a few packaging changes in its own repository first).

## Adding or updating a package

1. `packages/<name>/PKGBUILD` (plus an optional `.install`). `arch=(x86_64 aarch64)` for a package with per-architecture sources, `arch=(any)` for scripts: an `any` package is built once and
   copied into both architecture directories. Only public software goes in, and its sources must be public.
2. Updating means a new `pkgver` (reset `pkgrel=1`) or a bumped `pkgrel`, plus the new checksums. A published `<name>-<ver>-<rel>-<arch>` file is never rebuilt or overwritten.
3. Push to `main`. The workflow scans the tree with Trivy, builds in an `archlinux` container, signs every package and the databases, and pushes
   `ghcr.io/wentthefox/pacman-repo:sha-<7 hex>` (and `latest`). The cluster follows the `sha-` tag by itself. The newest 3 versions of each package are kept.

The very first publish needs a manual run of the workflow with `first_run` ticked. Afterwards a missing `latest` image is an error, so a registry hiccup can
never publish a repository that lost its older packages.

## Building locally

Needs Docker and a signing key (use a throwaway test key, never the real one):

```sh
mkdir repo
docker run --rm -e GPG_PRIVATE_KEY -e GPG_PASSPHRASE -v "$PWD:/src:ro" -v "$PWD/repo:/out" archlinux:latest bash /src/scripts/container-build.sh
docker build -t pacman-repo-test . && docker run --rm -p 8080:8080 pacman-repo-test
```

## Files

- `scripts/build-repo.sh`: the build, sign and database logic (runs as a normal user in the container).
- `Dockerfile`, `nginx.conf`: the image. Contract with the cluster: uid 65532, port 8080, `/healthz`, tree in `/srv/repo`, databases never cached, package files immutable.
- `keys/wentthefox.asc`: the public signing key (also served as `/wentthefox.gpg`).
