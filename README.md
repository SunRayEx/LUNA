# LUNA

**Launchpad of Umbriel NoctAlia** — 为 [Umbriel](https://github.com/noctalia-dev/umbriel) 打造的全屏应用启动器。

LUNA 是一个 Wayland 覆盖层弹窗，而不是普通应用窗口：不占平铺位置，采用类 Omarchy 的终端界面风格，支持模糊搜索、分类筛选、右键管理和实时刷新，并跟随 Umbriel 主题配色。

## 功能

- **全屏覆盖层**：点击 Dock 中的启动器或按 `Mod+Space` 打开；不占平铺窗口位置。
- **实时主题**：订阅 `umbriel subscribe theme`，背景、文字、强调色和分隔线随 Umbriel 配置实时变化。
- **模糊搜索**：支持按顺序跳字匹配（例如 `frfx` → Firefox），匹配项优先显示，其余应用淡出。
- **应用网格**：图标异步加载，只创建视口附近的项目；搜索和分类切换时复用现有图标。
- **分类筛选**：右侧分类栏，`PgUp` / `PgDn` 快速切换分类，每次打开默认选中「全部」。
- **固定与隐藏**：右键应用可固定到「已固定」、打开 `.desktop` 文件位置、编辑启动配置或从启动器移除。
- **可靠启动**：通过 GIO `DesktopAppInfo` 启动，正确处理终端应用和 `%U`、`%F` 等启动参数。
- **自动刷新**：监听 `.desktop` 条目变化，打开期间定期检查可执行文件是否仍然存在。

## 依赖

- [Umbriel](https://github.com/noctalia-dev/umbriel)（Wayland 合成器）
- [Quickshell](https://quickshell.org/)（Qt 6 / QML）
- Python 3 + PyGObject（`python3-gi` / `python-gobject`）
- `umbriel` 命令行工具
- 可选：`dolphin`（打开文件位置）、`kwrite`（编辑启动配置）、`libnotify`（启动失败通知）、`desktop-file-validate`
- 图标主题：默认优先使用 `Papirus-Dark`，不存在时会回退到系统图标

## 安装

```bash
git clone https://github.com/SunRayEx/LUNA.git
cd LUNA
./install.sh
```

安装脚本会将文件部署到：

| 内容 | 路径 |
| --- | --- |
| QML 与辅助脚本 | `~/.config/umbriel/luna/` |
| 启动命令 | `~/.local/bin/luna` |
| Desktop Entry | `~/.local/share/applications/local.umbriel.Launchpad.desktop` |
| 兼容别名 | `~/.local/bin/umbriel-launchpad` → `luna` |

然后在 Umbriel 配置中绑定：

```toml
[keybinds]
"Mod+Space" = { action = 'spawn "$HOME/.local/bin/luna"', repeat = false }
```

如果要在 Noctalia Dock 中显示启动器，将 `local.umbriel.Launchpad` 加入 `dock.pinned` 并关闭自带的 Dock 启动按钮即可。

## 使用

| 操作 | 效果 |
| --- | --- |
| 单击应用 | 启动应用 |
| 双击 / 方向键 + 回车 | 启动当前高亮应用 |
| 输入文字 | 模糊搜索 |
| 清空搜索框 | 按当前分类恢复完整列表 |
| `PgUp` / `PgDn` | 上一个 / 下一个分类（首尾循环） |
| 右键应用 | 固定、查看文件位置、编辑启动配置、移除或恢复 |
| `Esc` | 关闭启动器 |

固定的应用和最常用的分类会保存在 `~/.local/state/umbriel-launchpad.ini`，移除应用只影响启动器显示，不会卸载软件。

## 主题与外观

配色无需写入配置文件：LUNA 启动时会读取 Umbriel 当前 `[colors]`，并在 Umbriel 主题变化时自动更新。若暂时无法连接 Umbriel，会使用 Tokyo Night 风格的默认配色。

可在已安装的 `~/.config/umbriel/luna/shell.qml` 顶部调整：

```qml
readonly property real backgroundOpacity: 0.88 // 0 透明，1 不透明
readonly property int animationMs: 150          // 动画时长（毫秒）
readonly property string mono: 'JetBrainsMono Nerd Font'
```

修改后重新打开启动器即可。重新运行 `install.sh` 会用仓库版本覆盖这些本地改动，因此也可以直接修改仓库中的 `shell.qml` 后再安装。

## 项目结构

```text
LUNA/
├── shell.qml                         # Quickshell/QML 主界面与状态
├── bin/luna                          # 切换启动器的 IPC 客户端
├── lib/
│   ├── catalog.py                    # 扫描并校验可启动的 .desktop 应用
│   └── desktop.py                    # 启动、定位和编辑 .desktop 文件
├── packaging/
│   └── local.umbriel.Launchpad.desktop
├── install.sh
└── README.md
```

## 说明

- LUNA 通过 PyGObject 的 GIO 启动应用，以便支持 `Terminal=true` 和文件参数占位符。
- 未安装的应用、找不到可执行文件的常规启动项不会出现在列表中。
- 若使用 Flatpak、AppImage 或自定义 `Exec`，请确保 `.desktop` 文件中的命令在当前用户环境中可执行；可通过右键「编辑启动配置」修改。

## License

[MIT](LICENSE)
