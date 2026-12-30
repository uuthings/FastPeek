#!/bin/zsh
# 把软件图标编成 Vendor/icon/Assets.car（不进 Git），两个程序装的都是这一份。图标没动过就什么都不做。
# 不让 Xcode 在两个程序里各编一遍：那样两份的字节对不上，做 DMG 时没法只放一份（见 dmg.sh）。
# 后两个选项是为了小：macOS 26 起用分层的那份，再早的系统只留一张平面图，不带给商店用的大图，1.5 MB 变成 0.2 MB。
set -euo pipefail
cd "${0:A:h}/.."
# 要写全路径：干活的是后台一直开着的那个进程，写半截的，它会照上一次的文件夹去找
src=$PWD/App/Icon/AppIcon.icon out=Vendor/icon/Assets.car
[[ -f $out && -z $(find $src Scripts/icon.sh -newer $out) ]] && exit 0
work=$(mktemp -d); trap 'rm -rf $work' EXIT
log=$(xcrun actool $src --compile $work --platform macosx --output-partial-info-plist $work/info.plist --output-format human-readable-text \
  --errors --warnings --minimum-deployment-target 26.0 --skip-app-store-deployment --optimization space 2>&1) || true
[[ -f $work/Assets.car ]] || { print -u2 "图标没编成：\n$log"; exit 1; }
mkdir -p ${out:h} && mv $work/Assets.car $out
print "图标：$(( $(stat -f %z $out) / 1000 )) KB"
