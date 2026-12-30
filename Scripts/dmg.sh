#!/bin/zsh
# 把软件装进 DMG：里面是软件和“应用程序”的链接。用法：Scripts/dmg.sh FastPeek.app 输出.dmg
# 签名、公证不归这里管。两处省地方的做法（2026-12-24 量的）：
# - 两个程序各带一份一样的图标，在 DMG 里连成同一个文件，只占一份，少 0.2 MB。内容没变，签名照认。
# - 用 HFS+，不用系统默认的 APFS，再少 0.3 MB。
set -euo pipefail
app=${1:A} dmg=${2:A}
stage=$(mktemp -d) work=$(mktemp -d); trap 'rm -rf $stage $work' EXIT
ditto $app $stage/FastPeek.app
ln -s /Applications $stage/Applications
icon=$stage/FastPeek.app/Contents/Resources/Assets.car same=$stage/FastPeek.app/Contents/Helpers/FastPeekWindow.app/Contents/Resources/Assets.car
cmp $icon $same && ln -f $icon $same
# 先做没压的，再转一遍：直接做压好的，里面会白白空出 18 KB
hdiutil create -quiet -volname FastPeek -srcfolder $stage -fs HFS+ -format UDRO $work/raw.dmg
hdiutil convert -quiet $work/raw.dmg -format ULMO -ov -o $dmg
