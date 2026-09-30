# 全局应用切换器

`features/global_switcher.ahk` 是独立于单应用窗口选择器的全局任务切换模块，用 AHK v2 接管 `Alt+Tab`，实现接近 Osmagtor/AppSwitcher 的两级交互。

窗口过滤、按进程路径分组和应用记录构造位于 `lib/global_switcher_model.ahk`，图标缓存与主显示器 DPI 查询位于 `lib/global_switcher_resources.ahk`，入口、热键及全局分发位于 `features/global_switcher_controller.ahk`。`features/global_switcher.ahk` 只保留核心 GUI class、动画和窗口资源生命周期。

## 交互流程

1. 第一次按 `Alt+Tab` 时枚举符合条件的顶层窗口，并按可执行文件路径分组。
2. 应用按照 `WinGetList()` 返回的 Z 序排列；当前应用位于第一项，默认选择第二项。
3. 继续按 `Tab` 或 `Shift+Tab` 在应用之间正向或反向循环。
4. 选中应用后自动打开该应用的全部实时窗口预览；按 Alt +反引号循环选择具体窗口。
5. 松开任意 Alt 键后激活当前应用或窗口；按 Esc 或失去焦点则取消。

## 界面和窗口激活

- 主面板显示应用图标和多窗口数量徽标。
- 从可执行文件提取的图标在当前脚本进程内缓存；提取失败时显示应用名称首字母。
- 主题、强调色、Windows 11 背景材质和圆角复用 `lib/switcher_appearance.ahk`。
- 窗口记录、跨桌面激活和 DWM 缩略图生命周期由 `lib/` 下的共享模块提供。
- 二级预览通过 `DwmRegisterThumbnail` 注册实时缩略图；卡片重排时用 `UpdateDwmThumbnail` 更新目标矩形，窗口关闭时逐一注销。
- 主面板和二级预览固定显示在主显示器，并统一使用主显示器的工作区与 DPI 配置定位。
- 激活其他虚拟桌面的窗口前，通过 `VD.goToDesktopNum()` 切换到目标桌面。
- 最小化窗口会在激活前恢复。

## 键盘导航与固定模式

切换器同时维护当前应用和当前窗口两个选择。切换应用后自动选择并高亮其第一个窗口，因此不需要额外执行“进入预览层”；`Pinned` 状态表示松开 Alt 后是否继续保留界面。

### 快捷键设计

| 快捷键 | 功能 |
| --- | --- |
| `Tab` / `Shift+Tab` | 下一个/上一个应用，并自动高亮其第一个窗口 |
| `Left` / `Right`、`h` / `l` | 上一个/下一个应用 |
| `Down` / `Up`、`j` / `k` | 当前应用的下一个/上一个窗口 |
| `Home` / `End` | 当前应用的第一个/最后一个窗口 |
| `1`–`9` | 选择当前应用的对应编号窗口 |
| `Enter` | 激活当前高亮窗口 |
| `Alt + Q` | 关闭当前高亮窗口，面板原地更新后继续浏览 |
| `Space` | 固定界面；已固定时取消切换并退出 |
| `Esc` | 取消并返回原窗口 |

### 状态规则

1. 默认保持传统瞬时模式：按住 Alt 操作，松开 Alt 后提交选择。
2. 打开后按 `Space` 进入固定模式；此后松开 Alt 不提交，可以直接使用无修饰键导航。
3. 固定模式通过 `Enter` 提交、`Esc` 取消；再次按 `Space`（包括 `Alt+Space`）也会立即取消并返回原窗口，不激活当前选择。
4. `Tab`、左右键和 `h/l` 始终切换应用；上下键和 `j/k` 始终在当前应用的窗口中循环。
5. 应用图标框与窗口预览框同时显示：前者标识当前应用，后者标识松开 Alt 后真正激活的窗口。

### 关闭高亮窗口

1. `Alt + Q` 对当前高亮窗口发送 `WM_CLOSE`。只有目标窗口真正消失后，记录才从模型和面板中移除；出现保存确认框或应用拒绝关闭时卡片保留，在面板打开期间持续跟踪，因此延迟超过 5 秒才关闭的窗口也会自动移除。不自动重复发送关闭请求；间隔至少 1 秒后可再次按 Q 重试。
2. 关闭后主面板和预览就地更新：复用已有控件、移动卡片位置、用 `UpdateDwmThumbnail` 更新仍然存在的缩略图矩形，不销毁再重建窗口，因此不会整块闪烁。
3. 目标窗口运行在更高权限级别时（例如任务管理器），脚本自身也必须是管理员进程，否则系统会拒绝这条关闭请求，并通过不抢焦点的系统通知提示；启动方式见 `USER_GUIDE.md`。

## 窗口过滤和分组

以下窗口不会出现在切换器中：不可见窗口、无标题窗口、工具窗口、DWM cloaked 后台窗口、桌面与任务栏窗口，以及 Windows 搜索、开始菜单和文本输入宿主。

普通桌面应用以小写可执行文件路径作为分组主键。传统 UWP 窗口由同一个 `ApplicationFrameHost.exe` 承载，因此额外加入窗口标题，避免把不同 UWP 应用合并为一项。

## 配置与回退

公开默认配置和本地覆盖共同提供总开关；个人修改写入 `config/user_config.local.ahk`：

```ahk
global GLOBAL_APP_SWITCHER_ENABLED := true
```

主面板一次显示的应用数量也集中放在文件顶部：

```ahk
global GLOBAL_SWITCHER_VISIBLE_APP_COUNT := 12
```

应用总数超过该值时，可见区间后方仍有应用则在右侧显示半个图标槽宽的 `〉`，前方有隐藏应用则在左侧显示 `〈`；前后都有隐藏项目时两侧同时显示。提示不参与选择，只表示仍可继续使用 `Tab`、方向键或 `h/l` 浏览其他应用。

选中框滑动时长也位于文件顶部：

```ahk
global GLOBAL_SWITCHER_ANIMATION_DURATION_MS := 120
```

应用框与窗口预览框使用 120ms 三次缓出动画；连续移动时会从当前动画位置重新计算目标，不会排队。设为 `0` 可以恢复即时移动。

改为 `false` 并重新加载脚本后，AHK 不再注册 `Alt+Tab` 热键，Windows 原生切换器会立即恢复。该实现不修改注册表或 Windows Shell。

## 参考与致谢

本模块的应用分组、数量徽标和 DWM 实时预览交互参考了 [Osmagtor/AppSwitcher](https://github.com/Osmagtor/AppSwitcher)，Windows 11 风格面板、圆角和选中框设计参考了 [1j01/window-switcher](https://github.com/1j01/window-switcher)，选中框的 120ms 三次缓出滑动思路参考了 [cwilliams5/Alt-Tabby](https://github.com/cwilliams5/Alt-Tabby)。感谢这些项目及其作者公开实现与设计思路；本项目仅按自身模块结构和虚拟桌面需求重新实现所需功能。
