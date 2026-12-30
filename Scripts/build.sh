#!/bin/zsh
# 生成工程并编译，最后一行打印做出来的软件在哪。用法：Scripts/build.sh [Debug|Release]
set -euo pipefail
cd "${0:A:h}/.."
config=${1:-Debug}
Scripts/sparkle.sh
Scripts/icon.sh
xcodegen generate --quiet
# 工程里写的 ARCHS 管不到本地包，发布版会把包连 Intel 一起编，而历史库用的 Float16 在 Intel 上没有，所以在这里再写一遍
xcodebuild -project FastPeek.xcodeproj -scheme FastPeek -configuration $config -derivedDataPath .local/build/app -quiet ARCHS=arm64 build
print ".local/build/app/Build/Products/$config/FastPeek.app"
