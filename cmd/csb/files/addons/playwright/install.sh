#!/bin/bash
# Playwright's system dependencies (the shared libraries and fonts its browsers
# need), installed into the image. The browsers themselves are not: each
# Playwright version wants its own build, so a project's own Playwright
# downloads the matching ones into ~/.cache/ms-playwright (the home volume),
# where they persist across runs.
#
#   csb --addon playwright                # deps for chromium, firefox, webkit
#   csb --addon "playwright chromium"     # deps for just the named browsers
#
# Firefox and WebKit want more shared memory than the 64 MB container default.
# csb:run-arg --shm-size=1g

set -euo pipefail

apt-get install -y --no-install-recommends ca-certificates curl xz-utils

# `playwright install-deps` is what knows the right Debian package list, and it
# needs Node. The image shouldn't carry Node (mise or the project supplies it,
# and purging a distro nodejs afterwards could remove one the user asked for),
# so use a throwaway Node that never lands in the image. Its tarball is kept in
# the build's download cache ($CSB_CACHE_DIR), verified against a freshly
# fetched checksum list before reuse, like selkies does with its .deb.
case "$(dpkg --print-architecture)" in
    amd64) _node_arch=x64 ;;
    arm64) _node_arch=arm64 ;;
    *) echo "playwright install: unsupported architecture $(dpkg --print-architecture)" >&2; exit 1 ;;
esac

_tmpdir=$(mktemp -d)
trap 'rm -rf "$_tmpdir"' EXIT
_cache="${CSB_CACHE_DIR:-$_tmpdir}/playwright"
mkdir -p "$_cache"

_base_url=https://nodejs.org/dist/latest-v24.x
curl -fsSL "$_base_url/SHASUMS256.txt" -o "$_tmpdir/SHASUMS256.txt"
_tar=$(awk -v s="-linux-${_node_arch}.tar.xz" \
    'index($2, "node-v") == 1 && substr($2, length($2) - length(s) + 1) == s { print $2; exit }' \
    "$_tmpdir/SHASUMS256.txt")
[ -n "$_tar" ] || { echo "playwright install: no Node tarball for $_node_arch in $_base_url" >&2; exit 1; }

_verify() {
    awk -v f="$_tar" '$2 == f' "$_tmpdir/SHASUMS256.txt" \
        | ( cd "$_cache" && sha256sum --check --status - )
}
if ! _verify 2>/dev/null; then
    rm -f "$_cache"/node-v*.tar.xz
    curl -fsSL "$_base_url/$_tar" -o "$_cache/$_tar"
    _verify || { echo "playwright install: checksum mismatch for $_tar" >&2; exit 1; }
fi

mkdir "$_tmpdir/node"
tar -xJf "$_cache/$_tar" -C "$_tmpdir/node" --strip-components=1

# Runs as root (the build), so apt gets called directly. Arguments, if any, are
# the browsers to install dependencies for.
PATH="$_tmpdir/node/bin:$PATH" npm_config_cache="$_cache/npm" \
    npx --yes playwright@latest install-deps "$@"

install -D -m 0644 help /etc/csb/help.d/playwright
