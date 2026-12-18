#!/bin/sh
# Put the site together and run nginx. The image holds everything but the package files (/srv/repo); those are on a volume (/srv/packages,
# filled by sync-packages). The served tree is a copy of the former with a link for every listed package, so directory listings show both.
set -eu
site=/tmp/site
rm -rf "$site"
cp -a /srv/repo "$site"
if [ -f "$site/packages.sha256" ]; then
    while read -r _ path; do
        [ -f "/srv/packages/$path" ] && ln -sf "/srv/packages/$path" "$site/$path"
    done < "$site/packages.sha256"
fi
exec nginx -g 'daemon off;'
