#!/bin/sh
# 仅在用户登录后后台启动 GUI Emacs；已有实例时不打扰当前窗口。
set -eu
if /usr/bin/pgrep -f '^/Applications/Emacs.app/Contents/MacOS/[E]macs' >/dev/null 2>&1; then
  exit 0
fi
exec /usr/bin/open -g -j -a /Applications/Emacs.app --args --eval \
  '(when (display-graphic-p) (set-frame-parameter nil (quote fullscreen) (quote fullboth)))'
