#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=0.0.28
archive="blood-$version-macos-arm64.tar.gz"
sha=67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1
mkdir -p .build
stage=$(mktemp -d .build/blood-download.XXXXXX)
trap 'rm -rf "$stage"' EXIT
curl --fail --location --retry 3 --silent --show-error \
  "https://github.com/anomalyco/blood/releases/download/v$version/$archive" -o "$stage/$archive"
echo "$sha  $stage/$archive" | shasum -a 256 -c -
mkdir -p .build/blood-tool
tar -xzf "$stage/$archive" -C .build/blood-tool
.build/blood-tool/blood --version
