#!/bin/bash
# 从 origin/main 恢复 Emacs 配置；先备份整个配置目录（不包含 Git 数据）。
set -euo pipefail

config_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
backup_dir="$(dirname -- "$config_dir")/emacs-config-backups"
cd "$config_dir"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
   [ "$(git rev-parse --show-toplevel)" != "$config_dir" ]; then
  echo "错误：脚本必须位于 Emacs 配置 Git 仓库的根目录。" >&2
  exit 1
fi
if [ "$(git branch --show-current)" != "main" ]; then
  echo "错误：当前不在 main 分支，为保护其他分支已停止。" >&2
  exit 1
fi

echo "配置目录：$config_dir"
echo "远端：$(git remote get-url origin)"
echo "正在获取 GitHub 的 main 分支……"
git fetch origin main
revision="$(git rev-parse FETCH_HEAD)"
printf '\n目标版本：%s\n' "$revision"
git log -1 --format='%h %s' "$revision"
printf '\n当前本地改动：\n'
git status --short
printf '\n恢复会覆盖受 Git 管理的本地文件；未跟踪文件通常保留。\n'
printf '整个配置目录（不含 .git）会先备份到：%s\n' "$backup_dir"
printf '输入 RESTORE 继续，其他输入取消：'
IFS= read -r answer || exit 1
if [ "$answer" != RESTORE ]; then
  echo "已取消，没有修改配置。"
  exit 0
fi

umask 077
mkdir -p "$backup_dir"
backup_file="$backup_dir/emacs-config-$(date +%Y%m%d-%H%M%S)-$$.tar.gz"
echo "正在备份配置，插件较多时可能需要一些时间……"
if ! tar -czf "$backup_file" --exclude='./.git' -C "$config_dir" .; then
  rm -f "$backup_file"
  echo "错误：备份失败，已停止恢复。" >&2
  exit 1
fi

echo "备份完成：$backup_file"
echo "正在恢复到已获取的版本……"
git reset --hard "$revision"
printf '\n恢复完成。当前状态：\n'
git status --short --branch
printf '\n备份文件：%s\n重启 Emacs 后生效。\n' "$backup_file"
