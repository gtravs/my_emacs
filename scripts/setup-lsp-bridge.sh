#!/usr/bin/env bash
# 为 lsp-bridge 准备独立的 Python 虚拟环境，并拉取 lsp-bridge 源码。
#
# 用法：
#   bash scripts/setup-lsp-bridge.sh              # 默认安装到 ~/.emacs.d
#   bash scripts/setup-lsp-bridge.sh /path/to/.emacs.d
#
# 幂等：重复执行只会补齐缺失的部分，不会删除已有目录。

set -euo pipefail

EMACS_DIR="${1:-$HOME/.emacs.d}"
LSP_DIR="$EMACS_DIR/site-lisp/lsp-bridge"
VENV="$EMACS_DIR/var/lsp-bridge-venv"
REPO="https://github.com/manateelazycat/lsp-bridge.git"

pick_python() {
  local candidate
  for candidate in python3.14 python3.13 python3.12 python3.11 python3; do
    if command -v "$candidate" >/dev/null 2>&1 &&
       "$candidate" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' >/dev/null 2>&1; then
      command -v "$candidate"
      return 0
    fi
  done
  return 1
}

echo "==> 配置目录：$EMACS_DIR"
if ! PYTHON="$(pick_python)"; then
  echo "错误：需要 Python >= 3.11（lsp-bridge 官方要求 3.13+，3.11 亦可运行）。" >&2
  exit 1
fi
echo "==> Python：$PYTHON ($("$PYTHON" -V 2>&1))"

mkdir -p "$EMACS_DIR/site-lisp" "$EMACS_DIR/var"

if [ ! -d "$LSP_DIR/.git" ] && [ ! -f "$LSP_DIR/lsp-bridge.el" ]; then
  echo "==> 克隆 lsp-bridge 到 $LSP_DIR"
  git clone --depth 1 "$REPO" "$LSP_DIR"
else
  echo "==> lsp-bridge 已存在：$LSP_DIR"
fi

if [ ! -x "$VENV/bin/python" ]; then
  echo "==> 创建虚拟环境：$VENV"
  "$PYTHON" -m venv "$VENV"
fi

echo "==> 安装 Python 依赖"
"$VENV/bin/python" -m pip install --disable-pip-version-check --quiet --upgrade pip
"$VENV/bin/python" -m pip install --disable-pip-version-check \
  epc orjson packaging sexpdata six setuptools paramiko rapidfuzz watchdog

echo "==> 校验依赖"
"$VENV/bin/python" -c 'import epc, orjson, packaging, sexpdata, six, paramiko, rapidfuzz, watchdog; print("依赖齐全")'

echo
echo "完成。在 Emacs 里执行 M-x my/lsp-doctor 可查看自检报告。"
