# The repository tree without the package files (signatures, signed databases, the public key, the list of package files) baked into an unprivileged nginx. The cluster
# (WentTheFox/Rathalos, base/pacman-repo) runs it as uid 65532 with a read-only root filesystem; /tmp is the only writable path.
# Contract with that deployment: listen on 8080, /healthz answers 200, package volume at /srv/packages, db files never cached.
# No RUN step on purpose: the multi-arch build then needs no emulation.
FROM nginxinc/nginx-unprivileged:stable-alpine

COPY nginx.conf /etc/nginx/nginx.conf
# without the package files (see .dockerignore): the cluster keeps those on a volume, filled by sync-packages
COPY repo/ /srv/repo/
COPY image/sync-packages.sh /usr/local/bin/sync-packages
COPY image/start.sh /usr/local/bin/start-repo
# files that are part of the site itself and not of the package tree (GitHub.url: a link shown in the directory listing)
COPY site/ /srv/repo/

USER 65532:65532
EXPOSE 8080
# The base image's entrypoint scripts try to edit /etc/nginx/conf.d, which a read-only root filesystem refuses.
ENTRYPOINT []
CMD ["/usr/local/bin/start-repo"]
