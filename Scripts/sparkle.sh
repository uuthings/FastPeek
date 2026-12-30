#!/bin/zsh
# 准备更新用的 Sparkle，放到 Vendor/Sparkle.framework（不进 Git）。已经有了就什么都不做。
# 先用本机 SwiftPM 缓存里的，没有才从官方的发布页下载（10 MB）。两种都核对校验值，对不上就停。
# 瘦身：只留 arm64 和中英文，删掉只有沙盒里才用的 XPCServices、头文件的私有部分。Xcode 装进软件时会重新签名。
set -euo pipefail
cd "${0:A:h}/.."
version=2.10.0 sum=17e28312b8e18ab7cdbbe09a6fb28cc55a5479ec6c371dbc07cdecd2a14fd959
out=Vendor/Sparkle.framework
[[ -f Vendor/version && $(<Vendor/version) == $version && -d $out && -d Vendor/bin ]] && exit 0

work=$(mktemp -d); trap 'rm -rf $work' EXIT
zip=$work/sparkle.zip
cached=~/Library/Caches/org.swift.swiftpm/artifacts/https___github_com_sparkle_project_Sparkle_releases_download_${version//./_}_Sparkle_for_Swift_Package_Manager_zip
if [[ -f $cached ]]; then cp $cached $zip
else curl -fL --retry 2 -o $zip https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-for-Swift-Package-Manager.zip; fi
[[ $(shasum -a 256 $zip | cut -d ' ' -f 1) == $sum ]] || { print -u2 "Sparkle 的校验值不对，没有用它"; exit 1; }

ditto -x -k $zip $work/all
rm -rf Vendor && mkdir -p Vendor
ditto $work/all/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework $out
v=$out/Versions/B
rm -rf $v/XPCServices $v/PrivateHeaders $out/XPCServices $out/PrivateHeaders
find $out -type d -name '*.lproj' ! -name en.lproj ! -name Base.lproj ! -name zh_CN.lproj -prune -exec rm -rf {} +
for f in $v/Sparkle $v/Autoupdate $v/Updater.app/Contents/MacOS/Updater; do lipo -thin arm64 $f -output $f.thin && mv $f.thin $f && chmod 755 $f; done
# 这两个小程序要开着“强化运行时”，Xcode 重签时照抄，少了公证通不过
codesign -f -s - -o runtime $v/Autoupdate $v/Updater.app $out 2>/dev/null
cp $work/all/LICENSE Vendor/Sparkle-LICENSE.txt
# 给安装包和清单签名用的工具
mkdir Vendor/bin && cp $work/all/bin/{sign_update,generate_keys} Vendor/bin
# “关于”页里的“开源许可”打开的就是这一份，换了版本跟着换。先写自己的，再写用到的别人的；空两行是换一家，头一行写是谁
{ print "FastPeek — https://github.com/uuthings/FastPeek\n\nCopyright 2026 uuthings\n
Licensed under the Apache License, Version 2.0 (the \"License\");
you may not use this software except in compliance with the License.
You may obtain a copy of the License at\n\nhttp://www.apache.org/licenses/LICENSE-2.0\n
Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an \"AS IS\" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.\n
FastPeek includes code from the projects below, under their own licenses."
  print "\n\nSparkle $version — https://sparkle-project.org\n"; cat Vendor/Sparkle-LICENSE.txt
  print "\n\nStats — https://github.com/exelban/stats\nThe names of the temperature, voltage, current, power and fan sensors.\n"; cat Packages/FastPeekKit/Sources/Probe/LICENSE-Stats.txt } > App/Window/Licenses.txt
print $version > Vendor/version
print "Sparkle $version：$(du -sk $out | cut -f 1) KB"
