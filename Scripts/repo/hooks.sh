#!/bin/sh
# 装上提交和推送前的检查，只管这一份仓库。取消：git config --local --unset core.hooksPath
set -eu
cd "$(dirname "$0")/../.."
python3 Scripts/repo/gitleaks.py >/dev/null
git config --local core.hooksPath .githooks
echo "装好了：提交和推送前会先跑公开范围检查"
