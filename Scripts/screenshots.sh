#!/bin/zsh
# 用本机真实数据离屏渲染界面截图到 docs/screenshots（浅色 + 深色）
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-docs/screenshots}
mkdir -p build "$OUT"
swiftc -parse-as-library -swift-version 5 -suppress-warnings -D SNAPSHOT -target arm64-apple-macos14.0 \
  -o build/snapshot Sources/AwakeLid/*.swift Tools/snapshot.swift
build/snapshot "$OUT"
