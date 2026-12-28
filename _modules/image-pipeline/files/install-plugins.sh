#!/bin/bash
# Builds the osTicket core plugins from the osTicket-plugins repository at a
# pinned commit and installs them into ${WEB_ROOT}/include/plugins.
#
# The layout matches the Lightsail install (ost_plugin.install_path is keyed
# on it): PLUGIN_DIRS are installed as hydrated folders
# (plugins/<name>), PLUGIN_PHARS as archives (plugins/<name>.phar).
#
# Env: PLUGINS_REF, WEB_ROOT, PLUGIN_DIRS, PLUGIN_PHARS (space-separated)
set -euo pipefail

: "${PLUGINS_REF:?}" "${WEB_ROOT:?}"

src=/opt/osticket/plugins-src
rm -rf "$src"
git init -q "$src"
git -C "$src" remote add origin https://github.com/osTicket/osTicket-plugins.git
git -C "$src" fetch -q --depth 1 origin "$PLUGINS_REF"
git -C "$src" checkout -q FETCH_HEAD

# Image Builder runs steps as root without HOME, which Composer requires.
composer_home="$(mktemp -d)"
trap 'rm -rf "$composer_home"' EXIT
export COMPOSER_HOME="$composer_home" COMPOSER_ALLOW_SUPERUSER=1

cd "$src"
# storage-s3 loads lib/GuzzleHttp/functions.php, which Guzzle 8 removed, and
# upstream does not constrain the version: keep Composer on Guzzle 7.
sed -i "s|'requires' => array(|&\n        'guzzlehttp/guzzle' => array('version' => '^7.9'),|" storage-s3/plugin.php
grep -q "'guzzlehttp/guzzle' => array" storage-s3/plugin.php

# Resolves composer dependencies (AWS SDK for storage-s3, OAuth2 client, ...)
# into lib/ and maps them into each plugin folder.
php make.php hydrate

dest="$WEB_ROOT/include/plugins"
install -d -m 0755 "$dest"

for p in ${PLUGIN_DIRS:-}; do
  test -f "$p/plugin.php"
  rm -rf "${dest:?}/$p"
  cp -a "$p" "$dest/$p"
done

for p in ${PLUGIN_PHARS:-}; do
  php -d phar.readonly=0 make.php build "$p"
  install -m 0644 "$p.phar" "$dest/$p.phar"
done

if [[ -d "$dest/storage-s3" ]]; then
  php -r 'chdir($argv[1]); require "lib/Aws/functions.php"; require "lib/GuzzleHttp/functions.php";' "$dest/storage-s3"
fi

git -C "$src" rev-parse HEAD >/opt/osticket/PLUGINS_REF
cd /
rm -rf "$src"
ls -l "$dest"
