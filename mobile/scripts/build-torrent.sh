#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
export PATH="$ROOT/tools/go/bin:$ROOT/tools/bin:$PATH"
export GOPATH="$ROOT/tools/gopath"
export GOCACHE="$ROOT/tools/go-cache"
export GOBIN="$ROOT/tools/bin"
cd "$ROOT/mobile/TorrentEngine"
gomobile bind -target=ios/arm64,iossimulator/arm64 -iosversion=17.0 -tags=nosqlite,noboltdb -trimpath -ldflags='-s -w' -o "$ROOT/mobile/Vendor/Torrentbridge.xcframework" .
