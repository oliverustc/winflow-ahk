# 使用指南

本文保存安装、配置、快捷键和日常排障信息。项目效果展示见仓库根目录的 `README.md`，实现细节见 `ARCHITECTURE.md`。

## 环境要求

- Windows 11
- AutoHotkey v2.0 或更高稳定版
- Git
- 可选：Ahk2Exe，用于完整编译检查

虚拟桌面功能使用 `FuPeiJiang/VD.ahk` 的 `v2_port` 分支。项目不依赖 AutoHotkey 2.1 alpha。

## 安装

克隆仓库及 VD 子模块：

```powershell
git clone --recurse-submodules <repository-url>
cd autohotkey
```

已有仓库缺少子模块时：

```powershell
git submodule update --init --recursive
```

创建不会被 Git 跟踪的本地配置：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\initialize.ps1
```

编辑 `config/user_config.local.ahk`，填写需要使用的应用路径；纯个人功能放在 `local/local_features.ahk`。初始化脚本重复运行不会覆盖已有文件。详细覆盖规则见 `CONFIGURATION.md`。

运行完整检查：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1 -Mode Full
```

最后只运行 `main.ahk`。其他 AHK 文件都是模块，不应分别启动。

## 开机启动与运行权限

关闭窗口通过向目标窗口发送关闭消息实现。Windows 的 UIPI 会阻止低权限进程向高权限窗口发送消息，因此任务管理器这类以管理员身份运行的程序，只有在脚本自身也是管理员进程时才能被 `Alt + Q` 关闭，否则关闭请求会被系统拒绝，显示失败通知并保留卡片。`Win + Q` 走前台窗口的 `Alt + F4`，受同样的限制。

需要关闭高权限窗口时，用登录触发的计划任务启动脚本：

```text
AutoHotkey64.exe /restart /script "<仓库路径>\main.ahk"
```

触发器选择当前用户登录时；运行选项选择“仅当用户登录时运行”，并勾选“使用最高权限运行”。起始目录设为仓库根目录；关闭运行时长限制，并允许电池供电时运行。创建任务时需要一次管理员授权，之后登录时通常不再弹出 UAC。`/restart` 会让新实例先关闭上一个实例；`/script` 对未编译的解释器是空操作，保留它只是沿用本机的任务命令行。

不需要管理员权限时，按传统方式放一份快捷方式即可：

```text
%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup
```

启动目录和计划任务二选一，只保留一个入口，避免出现两个脚本实例重复接管同一批热键。

脚本以管理员身份运行时，应用启动统一交给当前桌面的 Explorer，以桌面用户的普通权限启动。此规则覆盖应用快捷键、新建窗口、资源管理器中的终端和 VS Code、搜索浏览器，以及托盘打开配置和文档。已有的管理员应用实例不会被降权；应用自身要求管理员权限、快捷方式勾选管理员运行或终端配置要求提权时，仍由 Windows 或应用决定。

桌面 Explorer 不可用时会显示启动失败，不回退到管理员启动。私人功能请使用 `RunApplication()` 或 `RunAsDesktopUser()`；直接 `Run` 仍会继承脚本权限。

## 全局应用切换器

| 按键 | 功能 |
| --- | --- |
| Alt + Tab / Alt + Shift + Tab | 选择下一个/上一个应用 |
| Left/Right 或 h/l | 选择应用 |
| Down/Up 或 j/k | 选择当前应用的窗口 |
| Home/End | 选择第一个/最后一个窗口 |
| 1–9（含小键盘） | 直接选择对应编号的窗口 |
| Alt + `` ` `` / Alt + Shift + `` ` `` | 选择当前应用的下一个/上一个窗口 |
| Space | 固定面板；再次按下取消 |
| Enter 或松开 Alt | 激活当前选择 |
| Alt + Q / Q | 关闭当前高亮的窗口，面板保持打开并继续浏览 |
| `/` / Alt + `/` / Alt + F / Ctrl + F | 进入搜索模式（自动固定面板），支持应用名、窗口标题、别名与中文拼音首字母过滤；Alt + H/L 左右切应用，Alt + J/K 或 ↑/↓ 切窗口，Alt + Q 关闭选中窗口，Enter 直达，Esc 一键关闭切换器 |
| Esc | 取消并返回原窗口 |

## 应用快捷键

公开模板不预设应用路径。以下是默认绑定，只有配置对应应用后才会启动它。

| 快捷键 | 默认用途 |
| --- | --- |
| 右 Alt + B/F/C | Zen / Firefox / Chrome |
| 右 Alt + Shift + C | Chromium |
| 右 Alt + E | Edge |
| 右 Alt + O/W/P | Obsidian / Word / PowerPoint |
| 右 Alt + M/S/Z | Thunderbird / TortoiseSVN / Zotero |
| 右 Alt + V / 右 Alt + Shift + V | VS Code / VSCodium |
| 右 Alt + D | Debian WSL |
| Win + Enter | 启动、激活或最小化 Windows Terminal |
| Win + Shift + Enter | 新建 Windows Terminal 窗口 |

专属窗口选择器中可使用方向键、`h/j/k/l`、Home/End、Tab、Shift + Tab 和数字键（含小键盘）；Enter 激活，`Q` 关闭当前选中窗口，`N` 新建窗口，Esc 取消。

## 资源管理器与窗口

| 快捷键 | 功能 |
| --- | --- |
| Ctrl + Alt + T | 在资源管理器当前目录打开 Terminal |
| Ctrl + Alt + V | 用 VS Code 打开资源管理器当前目录 |
| Win + Q | 关闭当前窗口 |
| Win + `/` | 打开或关闭 Fluent 快捷键速查浮层（也可从托盘菜单打开） |
| Ctrl + Alt + Shift + C | 显示当前窗口 class |

> 选中文本快捷搜索（Google / GitHub / Google Scholar / DBLP）已默认注释停用，如需启用可在 `config/defaults.ahk` 与 `features/app_hotkeys.ahk` 中取消注释。

## 虚拟桌面

| 快捷键 | 功能 |
| --- | --- |
| CapsLock + 1/2/3/4 | 切换到桌面 1/2/3/4 |
| CapsLock + Left/Right | 切换到相邻桌面 |
| CapsLock + Q/W/E/R | 移动活动窗口到桌面 1/2/3/4 并跟随 |
| CapsLock + A/S/D/F | 移动活动窗口但不跟随 |
| CapsLock + P | 切换活动窗口是否固定到所有桌面 |
| Win + Alt + Left/Right | 移到相邻桌面并跟随 |

创建、删除、重命名桌面等管理操作统一在 ``Alt + ` `` 虚拟桌面面板内完成（`Alt + N/X/R/P`）。以上全部虚拟桌面热键均已纳入 `USER_HOTKEYS`，可在 `config/user_config.local.ahk` 中覆盖或置空禁用。

按下 ``Alt + ` `` 打开虚拟桌面切换面板后，直接输入任意字母（或按 `/` / `Ctrl + F` / `Alt + F`）即可自动进入跨桌面搜索模式，支持右侧实时 DWM 窗口缩略图预览、按应用名/窗口标题/桌面名（如 `vd2`）及中文拼音首字母过滤；搜索中可用 `Alt + J/K`（或 `↑/↓`、`Tab`）上下翻阅、`Alt + Q` 直接关闭选中窗口、`Enter` 跨桌面直达、`Esc` 一键关闭面板。面板常规操作使用 `Alt + H/J/K/L`、方向键、Home/End 与 `1–9`（含小键盘）导航，以及 `Alt + M/N/X/R/P/Q` 管理桌面与窗口。自定义别名可在 `config/user_config.local.ahk` 中覆盖或追加 `SWITCHER_SEARCH_ALIASES`。

## 多屏静态壁纸随机轮换

通过 Windows 原生 `IDesktopWallpaper` 接口实现多显示器静态壁纸轮换，默认关闭（`WALLPAPER_ROTATOR_ENABLED := false`），不会产生额外进程或渲染开销。

| 快捷键 | 默认用途 |
| --- | --- |
| Win + Alt + W | 立即随机切换参与轮换的所有显示器壁纸，并重置定时倒计时（可通过 `USER_HOTKEYS["rotate_wallpaper"]` 覆盖） |

### 配置方式

在 `config/user_config.local.ahk`（或 `local/local_features.ahk`）中按需覆盖参数：

```ahk
WALLPAPER_ROTATOR_ENABLED := true
WALLPAPER_ROTATOR_INTERVAL_MINUTES := 10
WALLPAPER_ROTATOR_MONITOR_COUNT := 0 ; 0 = 自动适配全部活动显示器，>0 = 仅控制前 N 块屏
WALLPAPER_ROTATOR_ROTATE_ON_STARTUP := true
WALLPAPER_ROTATOR_OSD_ENABLED := true
WALLPAPER_ROTATOR_OSD_DURATION_MS := 1500
WALLPAPER_ROTATOR_DEFAULT_FOLDER := "C:\Path\To\Wallpapers"
WALLPAPER_ROTATOR_MONITOR_FOLDERS["landscape"] := "C:\Path\To\Wallpapers\Landscape"
WALLPAPER_ROTATOR_MONITOR_FOLDERS["portrait"] := "C:\Path\To\Wallpapers\Portrait"
; 也可按物理位置从左到右的屏号单独指定目录：
; WALLPAPER_ROTATOR_MONITOR_FOLDERS[1] := "C:\Path\To\Monitor1"
; WALLPAPER_ROTATOR_MONITOR_FOLDERS[2] := "C:\Path\To\Monitor2"
```

- **目录解析优先级**：单块显示器按「物理屏号 `1/2/...`」→「屏幕方向 `"landscape"` / `"portrait"`」→「`WALLPAPER_ROTATOR_DEFAULT_FOLDER`」依次回退；目录支持递归扫描 `.jpg` / `.jpeg` / `.png` / `.bmp` / `.webp`。
- **洗牌与防撞图**：同一目录被多块屏共用时共享洗牌队列，整轮不重复且单次切换各屏不撞图；不同目录各自维护独立洗牌队列。
- **虚拟桌面兼容**：在 Windows 11 下切换虚拟桌面后，模块会自动重施当前各屏壁纸，避免被系统覆盖回单图。

## 检查与诊断

`scripts/check.ps1` 检查仓库结构、Include、配置键、快捷键冲突、应用路径、VD 子模块和 AHK 编译。它不会注册热键或改变虚拟桌面。

托盘菜单中的环境自检用于检查正在运行的环境，不会启动应用、读取剪贴板或改变桌面。需要人工确认的 GUI、热键和桌面行为见 `SMOKE_TEST.md`。

诊断日志默认关闭。定位偶发启动或跨桌面激活问题时，可在本地配置中临时覆盖 `DIAGNOSTIC_LOGGING_ENABLED := true`。日志会脱敏用户目录和仓库路径，并限制文件大小。

## 常见问题

### 托盘出现多个 AutoHotkey 图标

退出旧实例，只运行 `main.ahk`，并检查开机启动目录是否有重复快捷方式。

### 找不到 vd/VD.ah2

```powershell
git submodule update --init --recursive
```

### 应用快捷键无法启动

检查 `config/user_config.local.ahk` 中对应路径，然后运行 Full 检查。公开默认值故意不包含任何机器路径。

### 临时恢复系统原生 Alt+Tab

在本地配置中覆盖：

```ahk
GLOBAL_APP_SWITCHER_ENABLED := false
```

重新加载 `main.ahk` 后生效。
