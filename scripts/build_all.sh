#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build"
OUT="$ROOT/build-frameworks"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CXX="$(xcrun --sdk iphoneos --find clang++)"

LLAMA_SHA="f48be4fe737031fc660e2fc8955b47f27f69af71"
SD_SHA="400a53052b71177602590abfb33f8a39829d7d0a"

mkdir -p "$WORK" "$OUT"

clone_at() {  # $1 url, $2 sha, $3 dir
  if [ ! -d "$3/.git" ]; then
    mkdir -p "$3"
    git -C "$3" init -q
    git -C "$3" remote add origin "$1" 2>/dev/null || true
    git -C "$3" fetch --depth 1 origin "$2"
    git -C "$3" checkout -q FETCH_HEAD
  fi
}

XCODE_SIGN_ARGS=(
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY=""
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
  -DCMAKE_XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS_PLACEHOLDER=1
)
