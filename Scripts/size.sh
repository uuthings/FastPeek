#!/bin/zsh
# 编译发布版，打成 DMG，量体积，按 1 MB = 1000000 字节算。只用来量大小：没有公证，不能发给别人。
set -euo pipefail
cd "${0:A:h}/.."
app=$(Scripts/build.sh Release 2>/dev/null | tail -1)
out=.local/build/size
rm -rf $out && mkdir -p $out
Scripts/dmg.sh $app $out/FastPeek.dmg
size() { find $1 -type f -exec stat -f %z {} + | awk '{s+=$1} END {printf "%.2f MB", s/1e6}' }
print "装好 $(size $app)，其中两个程序的代码 $(size $app/Contents/Frameworks/FastPeekKit.framework)；DMG $(size $out/FastPeek.dmg)"
rm -rf $out
