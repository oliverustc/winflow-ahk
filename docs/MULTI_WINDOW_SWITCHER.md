# 多窗口应用选择器代码说明

## 功能目标

多窗口选择器用于管理经常同时打开多个窗口的浏览器和编辑器。它把应用启动、窗口查找、虚拟桌面切换和新建窗口统一到原有应用快捷键中。

触发应用快捷键时：

1. 应用没有窗口时直接启动。
2. 应用已有窗口时显示仅包含该应用窗口的选择器。
3. 用户可以激活已有窗口，或者明确创建一个新窗口。
4. 目标窗口位于其他虚拟桌面时，先切换桌面，再恢复并激活窗口。

当前实现位于 [`features/app_switcher.ahk`](../features/app_switcher.ahk)，公开默认配置位于 `config/defaults.ahk`，个人覆盖位于 Git 忽略的 `config/user_config.local.ahk`，内部热键注册位于 `features/app_hotkeys.ahk`。界面使用 AutoHotkey v2 原生 `Gui`、自定义 Text 控件卡片和项目中的 `VD.ahk`。

## 支持的应用

| 应用 | 快捷键 | 新窗口参数 |
| --- | --- | --- |
| Zen Browser | 右 Alt + B | `-new-window about:blank` |
| Firefox | 右 Alt + F | `-new-window about:blank` |
| Chrome | 右 Alt + C | `--new-window` |
| Chromium | 右 Alt + Shift + C | `--new-window` |
| Edge | 右 Alt + E | `--new-window` |
| VS Code | 右 Alt + V | `--new-window` |
| VSCodium | 右 Alt + Shift + V | `--new-window` |

这些配置集中保存在 `multiWindowApps` Map 中。新增应用时应提供显示名称、启动目标和新建窗口参数。

## 用户交互

选择器打开后会临时启用一层上下文快捷键：

| 按键 | 行为 |
| --- | --- |
| 上、左、`k`、`h` | 选择上一个窗口 |
| 下、右、`j`、`l` | 选择下一个窗口 |
| Tab / Shift + Tab | 下一个 / 上一个窗口 |
| `1`–`9` | 直接激活对应序号的窗口 |
| Enter | 激活当前窗口 |
| `n` | 创建一个新窗口 |
| Esc | 关闭选择器 |
| 再按一次当前应用快捷键 | 循环选择下一个窗口 |

`j/k` 对应 Vim 的下/上。当前界面是单列卡片，因此 `h/l` 作为前一个/后一个的补充映射；如果未来改为网格布局，再把它们改为严格的左/右移动。

## 整体架构

```text
应用快捷键
    │
    ▼
ShowAppWindowSwitcher(appConfig)
    │
    ├─ 没有窗口 ───────────────► Run 启动应用
    │
    └─ 已有窗口
         │
         ▼
    GetAppWindows(appConfig)
         │
         ▼
    AppWindowSwitcher.Show()
         │
         ├─ 激活 ──────────────► ActivateAppWindow()
         └─ 新建 ──────────────► LaunchNewAppWindow()
```

同一时刻只允许存在一个 `AppWindowSwitcher` 实例，实例保存在全局变量 `activeAppWindowSwitcher` 中。

## 核心数据结构

### 应用配置

`CreateMultiWindowApp()` 创建以下对象：

- `Name`：界面显示名称。
- `LaunchTarget`：开始菜单快捷方式或程序路径。
- `ExecutablePath`：快捷方式解析后的真实程序路径。
- `NewWindowArgs`：显式创建新窗口时传入的命令行参数。

真实路径用于区分 Chrome 和 Chromium。两者的进程名都是 `chrome.exe`，只按进程名匹配会把两个应用的窗口混在一起。

### 窗口记录

`GetAppWindows()` 为每个可用窗口生成一个对象：

- `Hwnd`：Windows 窗口句柄。
- `Title`：窗口标题。
- `DesktopNum`：VD 桌面编号。
- `DesktopLabel`：界面显示的桌面名称。
- `State`：正常或已最小化。

## 窗口识别和过滤

`GetAppWindows()` 首先调用 `WinGetList()` 枚举顶层窗口，再依次检查：

1. 窗口所属进程的完整路径必须等于应用配置中的 `ExecutablePath`。
2. 窗口标题不能为空。
3. 窗口必须带有 `WS_VISIBLE` 样式。
4. 带有 `WS_EX_TOOLWINDOW` 的辅助工具窗口会被排除。

因此浏览器的渲染进程、后台进程和 VS Code 扩展宿主不会进入选择器。浏览器以窗口为单位管理，不枚举标签页。

## 选择器类

`AppWindowSwitcher` 负责界面和选择状态：

- `__New()`：创建窗口、主题、卡片区域、圆角轮廓和焦点监视器。
- `BuildCards()`：根据窗口记录计算卡片位置并逐个创建。
- `CreateCard()`：用实时预览区域、编号、标题和元信息组成一张卡片。
- `StyleCard()`：根据选中状态更新卡片表面、文字和系统强调色。
- `CloseWhenFocusLost()`：选择器失去前台焦点后自动关闭。
- `OnCardClick()`：单击卡片时只改变当前选择。
- `OnCardDoubleClick()`：双击卡片时选择并激活窗口。
- `Select()`：选择指定行并处理首尾循环。
- `Move()`：根据方向移动选择。
- `SelectNumber()`：处理数字键直选。
- `ActivateSelected()`：检查窗口仍然存在，然后关闭选择器并激活窗口。
- `CreateNewWindow()`：关闭选择器并执行新窗口命令。
- `Refresh()`：目标窗口在选择器打开期间消失时重新枚举。
- `Close()`：停止焦点监视器、释放 DWM 缩略图并销毁全部 GUI。

选择器相关按键由 `#HotIf IsAppWindowSwitcherOpen()` 限制，只在选择器存在时生效，不影响其他应用中的 Vim 键位和数字键。

## 界面层级和主题

选择器使用接近 Windows 11 原生 Alt+Tab 的缩略图布局：

1. 无标题栏主窗口使用 Windows 11 圆角和阴影，并跟随系统切换黑色/白色表面。
2. 最多三张卡片横向排列，更多窗口自动换行；卡片高度根据屏幕空间缩放。
3. 普通窗口通过 DWM 显示保持宽高比的实时缩略图。
4. 最小化或无法注册缩略图的窗口显示明确的降级提示，仍可正常恢复和激活。
5. 每张卡片使用独立的透明圆角轮廓窗口；当前卡片改用系统强调色，不再整块填充高饱和背景。
6. 窗口标题、虚拟桌面和状态位于缩略图下方；长标题使用单行省略。
7. 应用图标、名称和窗口数量位于顶部；新建窗口仅保留 `N` 快捷键，键盘提示位于底部。
8. 选择器失去前台焦点后会在约 100ms 内自动关闭。

主题相关函数：

- `ApplyDarkWindowTheme()`：通过 DWM 启用深色模式、Windows 11 圆角并延伸客户区材质。
- `GetWindowSwitcherTheme()`：读取系统浅色/深色设置及 DWM 强调色，生成完整界面配色。
- `ApplyWindowSwitcherBackdrop()`：让无标题栏窗口采用相应的系统 DWM 模式。
- `SetRoundedWindowBorder()`：创建空心圆角 Region，供卡片轮廓 Overlay GUI 使用。
- `RegisterThumbnail()`：注册 DWM 缩略图、查询源尺寸并按当前 DPI 等比放入卡片。
- `UnregisterThumbnails()`：关闭选择器前释放全部 DWM 缩略图句柄。

窗口显示后使用 `WinRedraw()` 请求系统重绘。`Gui` 对象本身没有 `Redraw()` 方法，不能写成 `this.Window.Redraw()`。

## 虚拟桌面集成

`GetWindowDesktopInfo()` 使用 VD API 查询窗口位置：

- 普通窗口显示桌面编号。
- 固定到所有桌面的窗口显示“全部”。
- 查询失败时显示 `?`，但不会阻止窗口选择器工作。

`ActivateAppWindow()` 激活窗口前比较目标桌面和当前桌面。如果不同，调用 `VD.goToDesktopNum()`，等待切换完成后再恢复和激活目标窗口。固定窗口和桌面信息未知的窗口直接使用普通窗口激活逻辑。

## 新建窗口

`LaunchNewAppWindow()` 不重复运行开始菜单快捷方式，而是调用解析后的真实程序，并附加应用配置中的 `NewWindowArgs`。这样即使程序已经运行，也会明确创建一个新窗口。

## 异常和边界情况

- 窗口在选择器打开后被关闭：激活前检查句柄，失效时重建卡片选择器。
- 超过 9 个窗口：数字键只直选前 9 个，其余通过导航键访问。
- 应用路径为空、失效或启动失败：由统一应用启动层显示可操作的错误信息，不静默失败。
- VD 查询失败：桌面显示 `?`，继续使用普通窗口激活。
- 已最小化窗口：激活前调用 `WinRestore()`。
- 触发另一多窗口应用：销毁旧选择器，再显示新应用的选择器。
- 隐私浏览窗口：当前显示系统提供的标题，没有额外脱敏。

## 如何增加一个应用

1. 在 `config/defaults.ahk` 中增加空的应用路径键和默认热键键。
2. 在 `config/apps.ahk` 的 `multiWindowApps` Map 中用 `CreateMultiWindowApp()` 描述应用。
3. 在 `features/app_hotkeys.ahk` 中通过配置键注册 `ShowAppWindowSwitcher()`。
4. 在本地配置中填写真实路径，验证新窗口参数和窗口过滤结果。
5. 更新 `USER_GUIDE.md` 的默认快捷键和本文的支持应用表。

## 验证方法

运行包含配置、路径、子模块和编译验证的完整检查：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1 -Mode Full
```

运行时至少检查：

- Chrome 与 Chromium 不互相枚举窗口。
- VS Code 与 VSCodium 不互相枚举窗口。
- 方向键、Tab、数字键和 `h/j/k/l` 正常工作。
- `n` 能创建新窗口，Esc 能关闭选择器。
- 最小化窗口能恢复。
- 其他虚拟桌面上的窗口能正确显示并激活。
- 重载后只有一个 `main.ahk` 进程。

## 已知限制和后续增强

- 当前只显示应用窗口，不枚举浏览器标签页。
- 最小化窗口使用提示卡片，不显示可能过期的 DWM 缓存画面。
- 跨虚拟桌面窗口的实时缩略图是否可见取决于 Windows/DWM 状态；激活逻辑不受影响。
- `h/j/k/l` 目前仍按一维顺序移动，不按网格方向移动。
- 卡片区域不带滚动条；窗口很多时会缩小预览，但极端数量仍可能超出屏幕。

## 参考与致谢

窗口缩略图卡片、Windows 11 圆角面板和强调色选中框的设计参考了 [1j01/window-switcher](https://github.com/1j01/window-switcher)；DWM 实时窗口预览与按应用组织窗口的思路参考了 [Osmagtor/AppSwitcher](https://github.com/Osmagtor/AppSwitcher)。感谢两个开源项目提供的实现参考。
