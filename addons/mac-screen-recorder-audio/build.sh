#!/bin/sh
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HOME/.config/hive/addons/mac-screen-recorder-audio/bin/hive-record}"
mkdir -p "$(dirname "$OUT")"
swiftc -O -parse-as-library \
  -framework ScreenCaptureKit \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework CoreVideo \
  -framework CoreGraphics \
  -framework AppKit \
  "$DIR/Sources/hive-record.swift" -o "$OUT"
chmod +x "$OUT"
echo "$OUT"
