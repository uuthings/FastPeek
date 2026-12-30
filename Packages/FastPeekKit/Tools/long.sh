#!/bin/zsh
# 长开检查：把开几天才会遇到的事在一分钟里反复做几百遍，占用涨了就报错。每次给出新的一份以前跑，在仓库根目录：
#
#   zsh Packages/FastPeekKit/Tools/long.sh [几秒] [历史库]
#
# 不写就是 45 秒。历史库是只读地打开的，不写就当没有历史。marks-old 是改以前的写法，它必须报错，不报错就是这套检查不灵了。
# 屏幕上看不见东西，也不碰鼠标、键盘。只想连着开久一点：.local/build/kit/debug/long-run win-open:procs 1800
build=.local/build/kit secs=${1:-45} past=$2 out=$(mktemp -d) bad=0
swift build --package-path Packages/FastPeekKit --scratch-path $build --product long-run 2>&1 | grep -E "error|warning:"
kinds=(marks marks-old sockets procs keep panel win-turn win-theme win-churn win-seen win-hover:procs win-hover:history); jobs=()
for k in $kinds; do perl -e 'alarm shift; exec @ARGV' $((secs + 60)) $build/debug/long-run $k $secs $past > $out/$k 2>&1 & jobs+=$!; done
for i in {1..$#kinds}; do
    wait $jobs[i]; code=$?; k=$kinds[i]; if [[ $k == marks-old ]]; then (( code == 1 )) && code=0 && print -n "（照旧写法，该报错）" || code=1; fi
    cat $out/$k; (( code )) && { bad=1; print "✘ $k 没过，退出码 $code"; }
done
rm -r $out; exit $bad
