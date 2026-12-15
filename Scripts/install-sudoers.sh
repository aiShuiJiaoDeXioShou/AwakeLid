#!/bin/zsh
# 命令行配置 / 移除免密白名单（App 的“概览 → 通用 → 免密授权”里也可以一键配置）
#   Scripts/install-sudoers.sh            为当前用户安装
#   Scripts/install-sudoers.sh --remove   移除
# 白名单只允许当前用户免密执行：pmset -a disablesleep 0 / pmset -a disablesleep 1
set -euo pipefail
FILE=/etc/sudoers.d/awakelid

if [[ "${1:-}" == "--remove" ]]; then
  sudo rm -f "$FILE" && echo "已移除 $FILE"
  exit 0
fi

USER_NAME=${SUDO_USER:-$USER}
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
printf '%s\n' "$USER_NAME ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" > "$TMP"
visudo -cf "$TMP" >/dev/null
sudo mkdir -p /etc/sudoers.d
sudo install -m 0440 -o root -g wheel "$TMP" "$FILE"
echo "已安装 $FILE："
sudo cat "$FILE"
