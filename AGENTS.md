# AGENTS.md

本文件面向在新机器上协助用户部署、配置或维护本仓库的 AI Agent（及开发者）。

---

## 1. 仓库边界与基本原则

- **入口文件**：[main.ahk](main.ahk)（单进程承载全部热键与切换器）。
- **公开配置**：[config/defaults.ahk](config/defaults.ahk) 定义所有公开配置项与默认快捷键；其中 `USER_APP_PATHS` 全部默认留空（`""`），**严禁将本机特定路径写入受 Git 追踪的文件**。
- **个人本地文件（已被 `.gitignore` 忽略）**：
  - `config/user_config.local.ahk`：只覆盖与 `defaults.ahk` 不同的值（应用路径、热键覆盖/禁用、标量开关）。
  - `local/local_features.ahk`：仅适用于当前机器的私有热键或窗口规则。
- **子模块**：`vd/` 为 Git submodule（`FuPeiJiang/VD.ahk`），提供虚拟桌面能力。

---

## 2. 新机器 Clone 后的标准接入流程

当用户在新电脑（如笔记本）上刚刚 clone 本仓库并要求配置运行环境时，按以下顺序执行，**不要跳过验证步骤**。

### Step 1：检查运行环境与子模块

1. **操作系统**：Windows 10 / Windows 11（需要系统虚拟桌面与 DWM 缩略图支持）。
2. **AutoHotkey v2.0+**：确认已安装 AutoHotkey v2（本仓库所有脚本均声明 `#Requires AutoHotkey v2.0`）。
   - 若要运行 `-Mode Full` 编译检查，还需确保 `Ahk2Exe` 可用（通常随 AutoHotkey v2 安装包提供）。
3. **Git 子模块 `vd`**：检查 `vd/VD.ah2` 是否存在。若 clone 时未带 `--recurse-submodules`，先执行：
   ```powershell
   git submodule update --init --recursive
   ```
   > 常见故障：缺少 `vd/VD.ah2` 会导致 `main.ahk` 启动直接报 `#Include` 找不到文件。

### Step 2：初始化本地配置文件

运行仓库自带的初始化脚本（不会覆盖已存在的本地文件）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\initialize.ps1
```

该脚本会从模板生成：
- `config/user_config.local.ahk`（来自 [config/user_config.example.ahk](config/user_config.example.ahk)）
- `local/local_features.ahk`（来自 [local/local_features.example.ahk](local/local_features.example.ahk)）

### Step 3：探测本机已安装软件并填写 `config/user_config.local.ahk`

**核心原则：不需要把 15 个应用全部配齐。只配置这台机器上实际安装且用户需要的软件；未安装的软件保持留空或在 `USER_HOTKEYS` 中设为 `""` 禁用即可。**

Agent 应主动扫描本机常见位置（`where.exe`、`%LOCALAPPDATA%`、`%ProgramFiles%`、`%ProgramFiles(x86)%`、开始菜单快捷方式 `A_Programs` / `A_ProgramsCommon`），核实路径真实存在后再写入 `config/user_config.local.ahk`：

| 配置键（`USER_APP_PATHS[...]`） | 对应软件 | 默认热键 | 常见路径线索（优先使用环境变量或 `.lnk`） |
| :--- | :--- | :--- | :--- |
| `terminal` | Windows Terminal | `#Enter` / `#+Enter` / `^!t` | `EnvGet("LOCALAPPDATA") . "\Microsoft\WindowsApps\wt.exe"` |
| `vscode` | Visual Studio Code | `>!v` / `^!v` | `A_Programs . "\Visual Studio Code\Visual Studio Code.lnk"` 或 `%LOCALAPPDATA%\Programs\Microsoft VS Code\Code.exe` |
| `vscodium` | VSCodium | `>!+v` | `A_Programs . "\VSCodium\VSCodium.lnk"` |
| `chrome` | Google Chrome | `>!c` | `A_ProgramsCommon . "\Google Chrome.lnk"` |
| `chromium` | Chromium | `>!+c` | 本机 Chromium 安装目录或快捷方式 |
| `edge` | Microsoft Edge | `>!e` | `A_ProgramsCommon . "\Microsoft Edge.lnk"` |
| `firefox` | Mozilla Firefox | `>!f` | `A_ProgramsCommon . "\Firefox.lnk"` |
| `zen` | Zen Browser | `>!b` | `A_ProgramsCommon . "\Zen.lnk"` 或 `%ProgramFiles%\Zen Browser\zen.exe` |
| `obsidian` | Obsidian | `>!o` | `A_Programs . "\Obsidian.lnk"` 或 `%LOCALAPPDATA%\Programs\Obsidian\Obsidian.exe` |
| `word` | Microsoft Word | `>!w` | `A_ProgramsCommon . "\Word.lnk"` |
| `powerpoint` | Microsoft PowerPoint | `>!p` | `A_ProgramsCommon . "\PowerPoint.lnk"` |
| `thunderbird` | Mozilla Thunderbird | `>!m` | `A_ProgramsCommon . "\Mozilla Thunderbird.lnk"` |
| `zotero` | Zotero | `>!z` | `A_ProgramsCommon . "\Zotero.lnk"` |
| `tortoisesvn` | TortoiseSVN | `>!s` | `%ProgramFiles%\TortoiseSVN\bin\TortoiseProc.exe` |
| `debian` | WSL Debian | `>!d` | `EnvGet("LOCALAPPDATA") . "\Microsoft\WindowsApps\debian.exe"` |

> **注意**：
> - `Alt+Tab` 全局应用切换器、``Alt+` `` 虚拟桌面面板、`CapsLock+1~4` 虚拟桌面切换等核心功能**不依赖 `USER_APP_PATHS`**，开箱即用。
> - 只有触发某个具体应用的启动/切换热键（或资源管理器 `^!t` / `^!v`）时，才会用到对应的 `USER_APP_PATHS` 项。
> - 如果某台机器不打算使用某个软件（例如笔记本上没装 `debian` 或 `tortoisesvn`），建议在 `config/user_config.local.ahk` 中显式禁用对应热键，避免误触报错：
>   ```ahk
>   USER_HOTKEYS["debian"] := ""
>   USER_HOTKEYS["tortoisesvn"] := ""
>   ```
> - 仅在 `config/user_config.local.ahk` 中写入**需要覆盖的键值**，不要整份复制 `config/defaults.ahk`，也不要拼错标量配置名（`check.ps1` 会拦截未知的标量覆盖）。

### Step 4：按需调整标量配置与搜索别名

可在 `config/user_config.local.ahk` 按本机屏幕或习惯覆盖以下常用项（完整列表见 [config/defaults.ahk](config/defaults.ahk)）：

```ahk
; Alt+Tab 默认仅显示当前虚拟桌面（true）或跨桌面（false）
; GLOBAL_SWITCHER_CURRENT_DESKTOP_ONLY := true

; Alt+Tab 每页可见应用数（默认 9，对应 1~9 编号）
; GLOBAL_SWITCHER_VISIBLE_APP_COUNT := 9

; 至少保留的虚拟桌面数量（默认 4）
; VIRTUAL_DESKTOP_MIN_COUNT := 4

; 追加自定义搜索别名
; SWITCHER_SEARCH_ALIASES["myapp"] := "我的应用 wdyy"

; 多屏静态壁纸随机轮换（默认关闭，可按横/竖屏或物理屏号指定本地目录）
; WALLPAPER_ROTATOR_ENABLED := true
; WALLPAPER_ROTATOR_INTERVAL_MINUTES := 10
; WALLPAPER_ROTATOR_MONITOR_COUNT := 0
; WALLPAPER_ROTATOR_MONITOR_FOLDERS["landscape"] := "C:\Path\To\Landscape"
```

### Step 5：运行校验与启动测试

1. 执行仓库全量检查（包含子模块状态、热键冲突、路径存在性、快捷方式解析与 `Ahk2Exe` 编译）：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1 -Mode Full
   ```
   - 若机器未安装 `Ahk2Exe`，可先运行静态检查：
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
     ```
2. 双击或命令行启动 `main.ahk`，右键托盘图标可执行内置自检。
3. **权限提示**：如果需要在管理员权限窗口（如管理员终端、任务管理器）上响应热键或切换窗口，请以**UI Access** 或管理员身份运行 `main.ahk`（脚本内部 `RunAsDesktopUser` 会自动以普通桌面权限启动普通应用，避免继承管理员权限）。

---

## 3. 新机常见问题速查

| 现象 | 常见原因 | 处理方式 |
| :--- | :--- | :--- |
| 启动报 `vd\VD.ah2` 不存在 | clone 时未拉取子模块 | 执行 `git submodule update --init --recursive` |
| 按应用热键提示“启动失败 / 路径为空” | `config/user_config.local.ahk` 未配置该应用路径 | 填入本机真实 `.exe` 或 `.lnk` 路径，或将 `USER_HOTKEYS["..."] := ""` 禁用 |
| `check.ps1` 报 `Application paths` 失败 | 本地配置了本机不存在的路径（如直接拷贝了另一台电脑的配置） | 按 Step 3 修正为本机实际路径，或删除/置空无效项 |
| `check.ps1` 报 `Scalar overrides` 失败 | `user_config.local.ahk` 中写了 `defaults.ahk` 不存在的标量名 | 核对 [config/defaults.ahk](config/defaults.ahk) 中的拼写 |
| 某些高权限窗口里热键失效 | `main.ahk` 以普通权限运行 | 改用 AutoHotkey UI Access 或管理员权限运行 |

---

## 4. 开发与提交约束

- 修改任何 `.ahk` 脚本、配置或 `scripts/check.ps1` 后，提交前必须运行 `.\scripts\check.ps1 -Mode Full` 并确保 `0 FAIL`。
- 确认 `git status` 中不包含 `config/user_config.local.ahk` 与 `local/local_features.ahk`。
