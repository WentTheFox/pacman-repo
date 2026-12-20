# pacman-repo

The Arch Linux package repository `wentthefox`, served at <https://pacman.went.tf/wentthefox/os/$arch/> for `x86_64` and `aarch64`.
Only public software by WentTheFox is published here.

## AI coding assistance disclosure

Most, if not all of the code I write these days uses some form of AI coding assistance. This includes the apps and tools offered by this repository. They are built by and primarily for me, any may offer little to no use for anyone else. This repo serves as a convenient way to install them and keep them updated for myself on my own machines.

If you have any moral objections to AI coding tool usage or do not wish to put your trust into someone else's software that made use of such assistance, now is the best time to turn back. As with any un-trusted code you run on your Arch-based machine, the choice is always in your hands.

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

The PKGBUILDs live in the upstream repositories, next to the code they package (`packaging/arch/`). This repository only lists them (`sources.txt`) and does the building, signing and hosting:

1. The workflow runs within minutes of an upstream release (the upstream release workflow dispatches it, using the `PACMAN_REPO_TOKEN` secret there), every hour as a fallback, on a push that changes the build, and by hand. `scripts/fetch-packages.sh` reads the newest `vX.Y.Z` tag of each upstream repository and fetches the PKGBUILD
   directory from its default branch. If the PKGBUILD's `pkgver` is not that tag, the fetched copy gets `pkgver` = the tag (with a warning in the log).
   `pkgrel` is always set here: 1 plus the number of commits since the tag that changed the packaging.
   If the published repository already has every `name-version-release`, the run stops there.
2. Otherwise CI builds the missing packages in an `archlinux` container, **without the signing key** (`scripts/build-packages.sh`). It does this as an unprivileged user in a clean
   environment, because the upstream PKGBUILD is code from another repository.
3. A second step, as another user, signs the new packages and the databases with the key kept in the GitHub secrets `GPG_PRIVATE_KEY` and `GPG_PASSPHRASE`
   (`scripts/publish-repo.sh`) and keeps the newest 3 versions of each package.
4. `scripts/upload-packages.sh` uploads new package files to the `packages` release of this repository. The rest of the tree becomes an nginx image
   (`ghcr.io/wentthefox/pacman-repo:sha-<7 hex>` and `latest`) with a list of the package files and their checksums (`packages.sha256`).
5. When the cluster rolls the image out, an init container (`image/sync-packages.sh`) downloads the listed files its volume lacks, and only then does the new pod
   serve (`image/start.sh`). The cluster never sees the key.

Each run starts from the tree inside the previous `latest` image, so older versions carry over, and a published package file is never rebuilt or replaced.

## Packages

| Package | Upstream | PKGBUILD |
|---|---|---|
| `foxcloud` | [WentTheFox/FoxCloud](https://github.com/WentTheFox/FoxCloud) | `packaging/arch/PKGBUILD` (builds from source; also the AUR package) |
| `dev-stack-tray` | [WentTheFox/DevStackTray](https://github.com/WentTheFox/DevStackTray) | `packaging/arch/PKGBUILD` (`arch=any`) |
| `gravatar-sync` | [WentTheFox/GravatarSyncService](https://github.com/WentTheFox/GravatarSyncService) | `packaging/arch/PKGBUILD` (`arch=any`; systemd timer) |
| `spectacle-http-upload` | [WentTheFox/SpectacleHttpUpload](https://github.com/WentTheFox/SpectacleHttpUpload) | `packaging/arch/PKGBUILD` (`arch=any`) |
| `krdp-display-switch` | [WentTheFox/KrdpDisplaySwitch](https://github.com/WentTheFox/KrdpDisplaySwitch) | `packaging/arch/PKGBUILD` (`arch=any`; systemd user units) |
| `splitsecpclive` | [splitsecpclive/desktop](https://github.com/splitsecpclive/desktop) | `packaging/arch/PKGBUILD` (builds from source) |
| `vrcx-headless` | [WentTheFox/VRCX-Headless](https://github.com/WentTheFox/VRCX-Headless) | `packaging/arch/PKGBUILD` (repackages the release AppImages; system .NET runtime) |
| `steam-ntfs-compatdata-fix` | [WentTheFox/steam-ntfs-compatdata-fix](https://github.com/WentTheFox/steam-ntfs-compatdata-fix) | `packaging/arch/PKGBUILD` (`arch=any`) |
| `cargo-cleanup` | [WentTheFox/cargo-cleanup](https://github.com/WentTheFox/cargo-cleanup) | `packaging/arch/PKGBUILD` (`arch=any`; systemd user timer) |

## Adding a package

1. Put a `PKGBUILD` (and any `.install` file) in the upstream repository, in a directory such as `packaging/arch/`. It builds from the tagged source (`source=("$pkgname::git+$url.git#tag=v$pkgver")`).
   `arch=(x86_64 aarch64)` for a package that compiles, `arch=(any)` for scripts (built once, offered to both architectures). Only public software, with public sources.
2. A PKGBUILD that compiles must follow the target architecture (`CARCH`): the aarch64 package is built on an x86_64 machine, so a Go PKGBUILD maps `CARCH` to `GOARCH`
   (see FoxCloud's) and sets `options=('!strip' '!debug')`. pacman would accept a package built for the wrong architecture.
3. Add a line to `sources.txt` (name, upstream repository, directory) and push. The upstream needs a `vX.Y.Z` tag; with release-please that is the release PR.

For a package made from release files instead of source, also list them in `packaging/arch/release-assets`, one per line with `@VER@` for the version. A tag counts once its release has all of them.

A new release upstream needs nothing here. A packaging-only change (a dependency, an installed file) only needs a push upstream: it gets the next `pkgrel` and is published by the next hourly run. The `pkgrel` written in the upstream PKGBUILD is ignored.

## Removing, merging or renaming a package

Adding the old name to `removed.txt` only deletes its files here. Machines that have it installed keep it, and if it depends on an exact version
of another package (as `foxcloud-plasmoid` did on `foxcloud=1.0.1`), their whole `pacman -Syu` fails with `breaks dependency`.

When a package is merged into or renamed to another one, do this in the upstream PKGBUILD of the package that takes over, before or together with the `removed.txt` line:

```bash
replaces=('old-name')   # pacman -Syu offers to swap the old package out
conflicts=('old-name')  # the two cannot both be installed
```

Add `provides=('old-name')` too if other packages may depend on the old name. Keep these lines in later releases: a machine can upgrade long after the change.
A package that is dropped with no successor needs a note to its users to `pacman -R` it.

The very first publish of an empty repository needs a manual run of the workflow with `first_run` ticked. Afterwards a missing `latest` image is an error, so a registry failure
cannot publish a repository that lost its older packages.

## Building locally

Needs Docker, a git checkout of this repository and a signing key (use a throwaway test key, never the real one):

```sh
scripts/fetch-packages.sh                                   # writes packages/ from the upstream repositories
mkdir repo
docker run --rm -e GPG_PRIVATE_KEY -e GPG_PASSPHRASE -v "$PWD:/src:ro" -v "$PWD/repo:/out" archlinux:latest bash /src/scripts/container-build.sh
docker build -t pacman-repo-test .
# the package files are not in the image: put them where the volume goes
docker run --rm -p 8080:8080 -v "$PWD/repo:/srv/packages:ro" pacman-repo-test
```

## Files

- `sources.txt`: which upstream repositories are packaged.
- `scripts/fetch-packages.sh`, `build-packages.sh` (phase 1, no key), `publish-repo.sh` (phase 2, signs), `container-build.sh` (runs both as different users).
- `Dockerfile`, `nginx.conf`, `image/`: the image. Contract with the cluster: uid 65532, port 8080, `/healthz`, a writable `/tmp`, the package volume at `/srv/packages`, databases never cached, package files immutable.
- `site/`: files that belong to the site itself, not to the package tree (`GitHub.url` is listed in the root directory, and nginx redirects a browser that opens it to this repository).
- `removed.txt`: packages to delete from the published repository.
- `keys/wentthefox.asc`: the public signing key (also served as `/wentthefox.gpg`).
