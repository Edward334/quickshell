> [!WARNING]
> 当前项目仍未完工，仅作为demo。

## 一键安装

```bash
bash <(curl -s https://raw.githubusercontent.com/Edward334/quickshell/main/install.sh)
```

或手动：

```bash
git clone https://github.com/Edward334/quickshell.git ~/.config/quickshell/my-shell
cd ~/.config/quickshell/my-shell
bash install.sh
```

### 截图

<p align="center">
  <img src="https://raw.githubusercontent.com/StatIndet/picture/main/island1.png" alt="Clavis Shell dashboard" width="49%" />
  <img src="https://raw.githubusercontent.com/StatIndet/picture/main/island2.png" alt="Clavis Shell media" width="49%" />
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/StatIndet/picture/main/island3.png" alt="Clavis Shell wallpapers" width="49%" />
  <img src="https://raw.githubusercontent.com/StatIndet/picture/main/island4.png" alt="Clavis Shell weather" width="49%" />
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/StatIndet/picture/main/island5.png" alt="Clavis Shell dynamic island" width="49%" />
</p>

### 动态配色

Clavis 使用 [Matugen](https://github.com/InioX/matugen) 从当前壁纸或源颜色生成 Material 配色。每次切换壁纸、明暗模式或配色方案时，会同时更新 Quickshell、btop、Cava、Kitty、Fcitx5、Niri、Yazi 和 Zsh prompt 的配色。

首次使用需要手工启用以下程序：

```ini
# ~/.config/btop/btop.conf
color_theme = "matugen.theme"

# ~/.config/cava/config 的 [color] 段
theme = 'matugen'

# ~/.config/kitty/kitty.conf
include current-theme.conf

# ~/.config/fcitx5/conf/classicui.conf
Theme=Matugen
```

Niri 的 `~/.config/niri/config.kdl` 需要包含：

```kdl
include "colors.kdl"
```

### 天气图标

Meteocons 资源不纳入 Git；动画图标可从 npm 包 [`@meteocons/lottie`](https://www.npmjs.com/package/@meteocons/lottie) 下载，并将包内容放入 `assets/icons/weather/meteocons/lottie/`。

### 电源菜单

电源菜单依赖 `wlogout` 和 `envsubst`（通常由 gettext 提供）。

## Spotlight 聚焦搜索

推荐在 `~/.config/niri/config.kdl` 的 `binds` 中加入：

```kdl
binds {
    Ctrl+Space repeat=false hotkey-overlay-title="Spotlight" {
        spawn "qs" "ipc" "call" "spotlight" "toggle";
    }
}
```

可用 IPC：

```bash
qs ipc call spotlight toggle
qs ipc call spotlight open
qs ipc call spotlight close
qs ipc call spotlight web
qs ipc call spotlight openMode apps
qs ipc call spotlight openMode wallpapers
qs ipc call spotlight openMode clipboard
```

### 剪贴板历史

剪贴板功能依赖 `cliphist` 和 `wl-clipboard`。安装 `key` 和服务后启用开机自启动：

```bash
sudo cmake --install core/build
mkdir -p ~/.config/systemd/user
cp systemd/user/clavis-cliphist.service ~/.config/systemd/user/
systemctl --user disable --now cliphist.service
systemctl --user disable --now cliphist-watcher@text.service cliphist-watcher@image.service
systemctl --user daemon-reload
systemctl --user enable --now clavis-cliphist.service
```

## `key` 与系统监测

### 构建与安装

```bash
cmake -S core -B core/build
cmake --build core/build
env -u QT_QPA_PLATFORMTHEME QT_QPA_PLATFORM=offscreen ctest --test-dir core/build --output-on-failure
sudo cmake --install core/build
sudo cp -a core/build/Clavis core/build/M3Shapes /usr/lib64/qt6/qml/
```

### CLI

```bash
key sysmon snapshot --format json
key sysmon stream --format jsonl --interval 1000
key sysmon cpu --format json
key sysmon processes --sort cpu --limit 50 --format json
key top
```

### 致谢

本项目参考并复用了以下开源项目：

1. [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland)
2. [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell)
3. [caelestia-shell](https://github.com/caelestia-dots/shell)
4. [qml-niri](https://github.com/imiric/qml-niri)
5. [Breezy Weather](https://github.com/breezy-weather/breezy-weather)
6. [soramanew/m3shapes](https://github.com/soramanew/m3shapes)
7. [HyDE](https://github.com/HyDE-Project/HyDE)

### 开源协议

本项目以 [GNU GPL-3.0](LICENSE) 作为主许可证发布。第三方许可证副本存放在 [`licenses/`](licenses) 目录中。
