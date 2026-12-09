#!/usr/bin/env bash
# 在 macOS 上安装与本配置兼容的 Appine，不覆盖现有安装。
set -euo pipefail
EMACS_DIR="${1:-$HOME/.emacs.d}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APPINE_DIR="$EMACS_DIR/site-lisp/appine"
APPINE_REV=b68ecefb23b42251a2eb29b41cd99185087f4ea6
if [ "$(uname -s)" != Darwin ]; then
  echo "Appine 仅支持 macOS 图形版 Emacs；终端可使用 EWW。" >&2
  exit 1
fi
if [ -e "$APPINE_DIR" ]; then
  echo "Appine 目录已存在，不自动覆盖：$APPINE_DIR" >&2
  exit 1
fi
mkdir -p "$EMACS_DIR/site-lisp"
git clone https://github.com/chaoswork/appine.git "$APPINE_DIR"
git -C "$APPINE_DIR" checkout --detach "$APPINE_REV"
git -C "$APPINE_DIR" apply "$SCRIPT_DIR/appine-local-fixes.patch"
make -C "$APPINE_DIR"
echo "Appine 已安装。首次使用前重载 lisp/tools/init-browse.el。"
