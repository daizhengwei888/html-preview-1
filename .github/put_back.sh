#!/bin/bash
# 把一个文件夹放回临时分支。两份任务可能同时放，被挤掉就拉一下再放
set -e
[ "$GITHUB_REF_NAME" = ipad-build ] || exit 0
git config user.name Claude; git config user.email noreply@anthropic.com
git add -f "$1" && git commit -qm "$2"
for _ in 1 2 3 4; do
  git pull -q --rebase origin ipad-build && git push -q origin HEAD:ipad-build && exit 0
  sleep 5
done
exit 1
