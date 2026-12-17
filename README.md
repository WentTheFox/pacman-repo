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

Status: repository and signing key created, packages and CI to follow (FoxCloud first, then DevStackTray).
