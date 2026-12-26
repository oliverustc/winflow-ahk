# 架构说明

## 设计目标

项目保持单一运行入口、明确的模块边界和可选的本地覆盖。通用功能只维护一份；机器路径与私人扩展不进入公共 Git 历史。

## 运行装配

```text
main.ahk
├─ config/user_config.ahk
│  ├─ config/defaults.ahk
│  └─ config/user_config.local.ahk（可选）
├─ features/app_hotkeys.ahk
├─ features/virtual_desktop_hotkeys.ahk
├─ features/virtual_desktop_controller.ahk
├─ features/global_switcher_controller.ahk
├─ features/wallpaper_rotator.ahk
├─ features/hotkey_cheatsheet.ahk
├─ local/local_features.ahk（可选）
├─ features/runtime_cleanup.ahk
└─ features/tray_menu.ahk
```

`main.ahk` 是唯一入口，并使用 `#SingleInstance Force`。配置必须先于功能加载；清理和托盘模块最后装配。`#Include *i` 让本地文件在不存在时被安全跳过，因此没有私人文件的干净模板也能编译。

关闭以更高权限运行的窗口（任务管理器等）要求脚本自身也是管理员进程，因此运行入口通常改为登录触发的计划任务；启动方式和权限影响见 `USER_GUIDE.md`。

## 目录职责

| 目录 | 职责 |
| --- | --- |
| `config/` | 默认 schema、可选本地覆盖入口和应用适配 |
| `features/` | 用户可见功能、热键注册、控制器和生命周期入口 |
| `lib/` | 不主动注册热键的共享窗口、主题、DWM、诊断与模型能力 |
| `local/` | Git 忽略的私人功能层及其公开示例 |
| `scripts/` | 初始化与无交互仓库检查 |
| `vd/` | VD.ahk 上游 submodule，不在主仓库直接修改 |
| `docs/` | 使用、架构、专项设计与验证文档 |

## 配置边界

`config/defaults.ahk` 定义完整 Map 和标量配置。所有应用路径默认为空；`config/user_config.local.ahk` 只覆盖差异。`config/apps.ahk` 把外部配置转换为功能模块使用的应用描述，不保存个人值。

检查器会合并默认值与本地覆盖，并验证未知键、重复热键、缺失消费者、路径有效性和个人文件隔离。详细约定见 `CONFIGURATION.md`。

## 应用启动与专属窗口选择器

`features/app_hotkeys.ahk` 负责注册配置驱动的热键。单窗口应用使用启动、激活、最小化三态行为；多窗口应用进入 `features/app_switcher.ahk`。

选择器通过共享窗口记录获得 HWND、标题、最小化状态和虚拟桌面编号。窗口激活由 `lib/window_activation.ahk` 统一处理，跨桌面目标先通过 VD 切换桌面，再恢复并激活。应用启动错误统一由 `lib/application_launch.ahk` 输出。

专项交互和代码说明见 `MULTI_WINDOW_SWITCHER.md`。

## 全局应用切换器

`features/global_switcher_controller.ahk` 是装配和热键入口；`features/global_switcher.ahk` 保存 GUI、动画及状态机；`lib/global_switcher_model.ahk` 负责窗口过滤、按进程路径分组和记录构造；`lib/global_switcher_resources.ahk` 负责图标缓存与显示器 DPI 查询。

这种拆分将输入分发、数据模型、系统资源和界面状态分离，避免核心 GUI 类继续承担所有职责。专项说明见 `GLOBAL_APP_SWITCHER.md`。

## 共享视觉与窗口能力

- `lib/switcher_appearance.ahk`：主题、强调色、圆角和面板材质。
- `lib/switcher_window.ahk`：两个选择器共享的窗口筛选和窗口记录。
- `lib/window_desktop.ahk`：窗口所属虚拟桌面的查询与显示信息。
- `lib/window_activation.ahk`：恢复、跨桌面切换和激活。
- `lib/dwm_thumbnail.ahk`：DWM 实时缩略图注册、更新和注销。

两个选择器共享底层能力，但保留各自的布局和交互状态机，避免形成难以维护的万能组件。

## 资源生命周期

GUI 关闭时注销对应 DWM 缩略图；全局图标缓存和其他进程级资源由 `features/runtime_cleanup.ahk` 通过 `OnExit` 统一释放。GDI 对象创建失败时也会沿失败路径清理已分配资源。

## 虚拟桌面边界

`features/virtual_desktop_hotkeys.ahk` 保存项目自己的桌面策略、恢复参数和快捷键。实际 Windows 虚拟桌面 API 由 `vd/VD.ah2` 提供。主仓库只记录 submodule 版本，不直接改写上游文件。

## 多屏壁纸轮换

`features/wallpaper_rotator.ahk` 以单文件自包含方式封装 `IDesktopWallpaper` COM 调用、物理显示器排序、按目录维护的洗牌队列、Windows 11 虚拟桌面切换保活与主屏底部居中轻提示。模块延迟至自动执行段末尾初始化，因此 `config/user_config.local.ahk` 与 `local/local_features.ahk` 中的覆盖配置均可生效；退出清理统一挂载在 `features/runtime_cleanup.ahk`。

## 自检、诊断与 CI

- `scripts/check.ps1`：静态、配置、路径、submodule 与 Ahk2Exe 编译检查。
- `features/self_check.ahk`：运行环境只读自检。
- `lib/diagnostics.ahk`：默认关闭、路径脱敏、限制大小的诊断记录。
- `.github/workflows/check.yml`：Windows 环境的无交互静态检查。
- `docs/SMOKE_TEST.md`：全局热键、GUI、DWM 和桌面行为的人工回归。

## 扩展原则

- 通用用户功能放入 `features/`。
- 可复用且无主动副作用的能力放入 `lib/`。
- 通用功能的个人参数放入本地配置。
- 只适合某台机器或私人系统的功能放入 `local/local_features.ahk`。
- 新功能必须接入统一检查，并为无法自动验证的交互补充 smoke test。
