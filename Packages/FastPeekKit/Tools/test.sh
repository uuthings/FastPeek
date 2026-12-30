#!/bin/zsh
# 只编译、只跑指定的几份测试，别的库写到一半编译不过也不受影响。在仓库根目录跑：
#
#   zsh Packages/FastPeekKit/Tools/test.sh KitTests [CoreTests …] [构建目录]
#
# 带斜杠的当构建目录，不写就用 .local/build/kit。写了几份就先后编译，再同时跑。
# 全部测试：swift test --package-path Packages/FastPeekKit --scratch-path .local/build/kit
#
# 编译不过就停在那儿，不接着跑上一次留下的旧测试；有一条没过，退出码不是 0。
set -o pipefail
build=.local/build/kit names=()
for a in $@; do if [[ $a == */* ]]; then build=$a; else names+=($a); fi; done
(( $#names )) || { print "写上测试名，比如 KitTests"; exit 2; }
for name in $names; do
    out=$(swift build --package-path Packages/FastPeekKit --scratch-path $build --product $name 2>&1); ok=$?
    print -r -- $out | grep -E "error|warning:|Build"
    (( ok == 0 )) || { print "$name 没编译过，测试没有跑"; exit $ok; }
done
run() { xcrun xctest $build/debug/$1.xctest 2>&1 | grep -E "✔|✘|↳ [^T]|recorded|Test run with"; }
jobs=(); for name in $names; do run $name & jobs+=$!; done
bad=0; for j in $jobs; do wait $j || bad=1; done; exit $bad
