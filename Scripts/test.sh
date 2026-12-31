#!/bin/zsh
# 编译并运行测试。先把编好的测试包克隆一份再跑，跑着的时候重新编译也不受影响；几组一起跑，最后列出没过的。
#   Scripts/test.sh [组名 …]     组名后面可以带筛选：CoreTests=历史|设置
# 不写组名就是全部，只有 PanelTests 里会真的打开窗口、抢焦点的那几组不跑，要跑就写上 PanelTests。
# 会改整个进程状态（比如时区）的测试放在名字带“单独跑”的组里，不写筛选时自动另起一趟、一条接一条跑。
# 同一时刻只有一趟在跑，后来的排队，最多等 WAIT 秒（默认 600）；LIMIT 秒（默认 240）没跑完就全部停下；
# 进程多过该有的也当场停下：测试里再开测试进程，会越滚越多。JOBS 是编译时最多用几个核。
set -u
me=${0:A}; cd ${me:h}/..
root=Packages/FastPeekKit build=.local/build/kit
bad=$(grep -rl processExitsWith $root/Tests); [[ -n $bad ]] && { print -u2 "这些测试会再开测试进程，不跑。改成“单独跑”的写法：\n$bad"; exit 5 }
mkdir -p .local/build
# nice、lockf 是系统自带的，会清掉 DYLD_ 开头的变量，所以套在最外面
if [[ -z ${FASTPEEK_TEST:-} ]]; then FASTPEEK_TEST=1 exec lockf -k -t ${WAIT:-600} .local/build/tests.lock nice -n 10 zsh $me "$@"; fi

swift build --package-path $root --scratch-path $build --build-tests ${JOBS:+-j} ${JOBS:-} 2>&1 | grep -E 'error|warning:|Compiling|Build' | tail -20
(( pipestatus[1] == 0 )) || { print -u2 "没编译过，测试没有跑"; exit 1 }

out=$(mktemp -d -t fastpeek-tests) mark=${out:t}
xcode=$(xcode-select -p) helper=$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/libexec/swift/pm/swiftpm-testing-helper
kit=$xcode/Platforms/MacOSX.platform/Developer
export DYLD_FRAMEWORK_PATH=$kit/Library/Frameworks:$kit/Library/PrivateFrameworks DYLD_LIBRARY_PATH=$kit/usr/lib
for b in $build/debug/*.bundle(N); do cp -cR $b $out/; done
want=($@); (( $# )) || want=($root/Tests/*Tests(:t)) want[(i)PanelTests]="PanelTests=面板摆哪儿|面板主页|最上面那一条|点别处就收|图标下的提醒"
for g in $want; do [[ $g != *=* ]] && grep -rq 单独跑 $root/Tests/$g && want+=("$g=单独跑"); done

ours() { pgrep -f "test-bundle-path .*/$mark/" }
sweep() { local p r; for r in {1..20}; do p=($(ours)); (( $#p )) || return 0; kill -9 $p 2>/dev/null; sleep 0.1; done }
trap 'sweep; rm -rf $out; exit 130' INT TERM HUP
ulimit -u $(( $(ps -ax -o user= | grep -c "^$(id -un)") + 150 ))
i=0 jobs=()
for w in $want; do
  g=${w%%=*} f='' alone=''; [[ $w == *=* ]] && f=${w#*=}; [[ $f == *单独跑* ]] && alone=1; (( ++i ))
  [[ -e $out/$g.xctest ]] || cp -cR $build/debug/$g.xctest $out/ || { print -u2 "没有这一组：$g"; sweep; rm -rf $out; exit 2 }
  ( FP_ALONE=$alone $helper --test-bundle-path $out/$g.xctest/Contents/MacOS/$g ${f:+--filter} ${f:+$f} --testing-library swift-testing > $out/$i-$g.txt 2>&1; print "退出码 $?" >> $out/$i-$g.txt ) &
  jobs+=$!
done
why='' start=$SECONDS
while :; do
  n=$(ours | wc -l); (( n == 0 )) && { sleep 0.3; (( $(ours | wc -l) == 0 )) && break }
  (( n > i + 2 )) && { why="测试进程有 $((n)) 个，该是 $i 个，全部停下"; sweep; break }
  (( SECONDS - start > ${LIMIT:-240} )) && { why="过了 ${LIMIT:-240} 秒还没跑完，全部停下"; sweep; break }
  sleep 0.5
done
wait $jobs
failed=0
for l in $out/*.txt(n); do
  end=$(tail -1 $l); [[ $end == "退出码 0" ]] || failed=1
  print -r -- "${${l:t:r}#*-}  $(grep 'Test run with' $l | tail -1 | sed 's/^[^T]*//')  $end"
  [[ $end == "退出码 0" ]] || grep -E '✘|recorded an issue|Fatal|error:' $l | grep -v 'Test run' | cut -c1-420 | head -12
done
rm -rf $out
[[ -n $why ]] && { print -u2 $why; exit 4 }
exit $failed
