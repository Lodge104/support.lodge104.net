#!/bin/bash
# Downloads the newest osTicket release inside OSTICKET_MINOR (e.g. 1.18 ->
# newest v1.18.x), verifies its sha256 against the digest GitHub publishes for
# the release asset, and installs it:
#   /opt/osticket/release   full release (incl. setup/, used only by the CLI
#                           first-install helper on fresh dev/test databases)
#   ${WEB_ROOT}             what Apache serves (no setup/ directory)
#
# Env: OSTICKET_MINOR, WEB_ROOT
set -euo pipefail

: "${OSTICKET_MINOR:?}" "${WEB_ROOT:?}"

api="https://api.github.com/repos/osTicket/osTicket/releases?per_page=100"
pattern="^v${OSTICKET_MINOR//./\\.}\\.[0-9]+$"

release="$(curl -fsSL --retry 5 -H 'Accept: application/vnd.github+json' "$api" | jq -c --arg re "$pattern" '
  [ .[] | select((.draft or .prerelease) | not) | select(.tag_name | test($re)) ]
  | sort_by(.tag_name | ltrimstr("v") | split(".") | map(tonumber))
  | last')"

[[ -n "$release" && "$release" != "null" ]] || {
  echo "no osTicket release matches ${pattern}" >&2
  exit 1
}

tag="$(jq -r .tag_name <<<"$release")"
asset="$(jq -c --arg n "osTicket-${tag}.zip" '.assets[] | select(.name == $n)' <<<"$release")"
url="$(jq -r .browser_download_url <<<"$asset")"
digest="$(jq -r '.digest // empty' <<<"$asset")"

[[ "$digest" == sha256:* ]] || {
  echo "release asset for ${tag} has no sha256 digest; refusing to install" >&2
  exit 1
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 5 -o "$work/osticket.zip" "$url"
echo "${digest#sha256:}  $work/osticket.zip" | sha256sum -c -

unzip -q "$work/osticket.zip" -d "$work"

rm -rf /opt/osticket/release
install -d -m 0755 /opt/osticket
cp -a "$work/upload" /opt/osticket/release

install -d -m 0755 "$WEB_ROOT"
rsync -a --delete --exclude '/setup/' --exclude '/include/ost-config.php' \
  "$work/upload/" "$WEB_ROOT/"

echo "$tag" >/opt/osticket/VERSION
echo "installed osTicket ${tag} (${digest})"
