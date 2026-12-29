#!/bin/sh
# Puts the released program in bin/, so nobody needs Blood to try flipbook. The checksum comes from
# this repository, not from the download, so a changed file is refused.
set -eu
cd "$(dirname "$0")/.."

say() { echo "flipbook: $*" >&2; }

version=$(sed -n 's/^ *version: "\([0-9.]*\)".*/\1/p' package.blood)
host="$(uname -s)-$(uname -m)"
if [ "$host" != Darwin-arm64 ]; then
  say "there is no ready-made program for $host"
  exit 3
fi
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 15 ]; then
  say "the ready-made program needs macOS 15 or newer"
  exit 3
fi

file="flipbook-$version-macos-arm64.tar.gz"
sum=$(sed -n "s/^\([0-9a-f]\{64\}\)  $file\$/\1/p" tools/checksums.txt)
if [ -z "$sum" ]; then
  say "version $version has no ready-made program"
  exit 3
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
from="${FLIPBOOK_RELEASES:-https://github.com/rashedInt32/flipbook/releases/download}/v$version/$file"
# Some versions of curl say all went well after a failed download, so the file itself is the answer.
curl -fsSL --retry 2 -o "$tmp/$file" "$from" || true
if [ ! -s "$tmp/$file" ]; then
  say "could not download $from"
  exit 1
fi
if ! echo "$sum  $tmp/$file" | shasum -a 256 -c - >/dev/null 2>&1; then
  say "the download is not the released program, so it was thrown away"
  exit 1
fi
tar -xzf "$tmp/$file" -C "$tmp" flipbook
mkdir -p bin
# A move, so a flipbook that is running keeps its own file.
mv -f "$tmp/flipbook" bin/flipbook
say "version $version is ready in bin/"
