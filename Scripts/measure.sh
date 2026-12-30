#!/bin/zsh
# 从外面量正在跑的 FastPeek 占多少内存和 CPU。用法：Scripts/measure.sh [秒数]。想和别的程序一起量，写 ALSO="程序名 …"
# CPU 百分比会随核心频率变，不同时候量的要比“每秒指令”，原因见 docs/02-技术方案.md 的“占用目标”。
set -euo pipefail
cd "${0:A:h}/.."
tool=.local/build/tools/meter
mkdir -p ${tool:h}
[ $tool -nt Scripts/tools/meter.c ] || /usr/bin/clang -O2 -o $tool Scripts/tools/meter.c
list=()
for name in FastPeek FastPeekWindow ${=ALSO:-}; do for id in $(pgrep -x $name || true); do list+=("$name=$id"); done; done
(( $#list )) || { print "没有在跑的"; exit 1; }
$tool ${1:-20} $list
