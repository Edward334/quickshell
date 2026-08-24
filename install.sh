#!/usr/bin/env bash
set -euo pipefail

SHELL_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/my-shell"
REPO_URL="https://github.com/Edward334/quickshell.git"

echo "==> Clavis Quickshell 安装脚本"

# 检查依赖
check_dep() {
  if ! command -v "$1" &>/dev/null; then
    echo "缺少依赖: $1"
    return 1
  fi
}

echo "==> 检查必要依赖..."
MISSING=()
for dep in git cmake gcc g++ qs niri wl-copy wl-paste; do
  check_dep "$dep" || MISSING+=("$dep")
done

if [ ${#MISSING[@]} -gt 0 ]; then
  echo ""
  echo "请先安装以下依赖:"
  echo "  Arch:  sudo pacman -S git cmake gcc qs niri wl-clipboard"
  echo "  Fedora: sudo dnf install git cmake gcc-c++ qs niri wl-clipboard"
  echo ""
  exit 1
fi

# 克隆或更新仓库
if [ -d "$SHELL_DIR/.git" ]; then
  echo "==> 更新已有配置..."
  git -C "$SHELL_DIR" pull --rebase
else
  echo "==> 克隆配置..."
  mkdir -p "$(dirname "$SHELL_DIR")"
  git clone "$REPO_URL" "$SHELL_DIR"
fi

cd "$SHELL_DIR"

# 构建 core (key CLI)
if [ -d "core" ] && [ ! -f "core/build/bin/key" ]; then
  echo "==> 构建 key CLI..."
  cmake -S core -B core/build
  cmake --build core/build
  echo "==> 安装 key CLI (需要 sudo)..."
  sudo cmake --install core/build
  sudo cp -a core/build/Clavis core/build/M3Shapes /usr/lib64/qt6/qml/ 2>/dev/null || true
fi

# 安装 systemd 服务
if [ -d "systemd/user" ]; then
  echo "==> 安装 systemd 服务..."
  mkdir -p "$HOME/.config/systemd/user"
  cp systemd/user/clavis-cliphist.service "$HOME/.config/systemd/user/" 2>/dev/null || true
  systemctl --user daemon-reload 2>/dev/null || true
fi

# 安装 matugen 模板
if [ -d "matugen" ]; then
  echo "==> 安装 matugen 模板..."
  mkdir -p "$HOME/.config/matugen"
  cp matugen/config.toml "$HOME/.config/matugen/" 2>/dev/null || true
  mkdir -p "$HOME/.config/matugen/templates"
  cp matugen/templates/* "$HOME/.config/matugen/templates/" 2>/dev/null || true
fi

echo ""
echo "==> 安装完成!"
echo ""
echo "启动方式 (在 niri config.kdl 中添加):"
echo ""
echo "  spawn-at-startup \"qs\" \"-p\" \"$SHELL_DIR\""
echo ""
echo "或者手动运行:"
echo "  qs -p $SHELL_DIR"
echo ""
