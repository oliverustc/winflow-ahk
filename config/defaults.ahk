#Requires AutoHotkey v2.0

/*
公开、安全且可直接编译的默认配置。

应用路径默认留空，避免模板假设使用者安装了特定软件。功能代码和热键仍然
保持完整；触发未配置的应用时会显示明确错误。个人值通过
user_config.local.ahk 覆盖，不要直接修改本文件。

快捷键符号：# Win，! Alt，^ Ctrl，+ Shift，>! 右 Alt，<! 左 Alt。
*/

global SCRIPT_PROCESS_PRIORITY := "AboveNormal"

global USER_APP_PATHS := Map(
    "terminal", "",
    "wezterm", "",
    "debian", "",
    "firefox", "",
    "chrome", "",
    "chromium", "",
    "edge", "",
    "zen", "",
    "word", "",
    "powerpoint", "",
    "obsidian", "",
    "vscode", "",
    "vscodium", "",
    "thunderbird", "",
    "tortoisesvn", "",
    "zotero", ""
)

global USER_HOTKEYS := Map(
    "zen", ">!b",
    "firefox", ">!f",
    "chrome", ">!c",
    "chromium", ">!+c",
    "edge", ">!e",
    "obsidian", ">!o",
    "word", ">!w",
    "powerpoint", ">!p",
    "thunderbird", ">!m",
    "tortoisesvn", ">!s",
    "zotero", ">!z",
    "vscode", ">!v",
    "vscodium", ">!+v",
    "debian", ">!d",
    "show_window_class", "^!+c",
    "toggle_terminal", "#Enter",
    "new_terminal", "#+Enter",
    "toggle_wezterm", "#\",
    "new_wezterm", "#+\",
    "wezterm_quake", "#SC029",
    ; 选中文本快捷搜索暂不需要，已默认停用；需要时同步取消 features/app_hotkeys.ahk 中的注释。
    ; "search_google", "<!g",
    ; "search_github", "<!<+g",
    ; "search_scholar", "<!s",
    ; "search_dblp", "<!d",
    "explorer_vscode", "^!v",
    "close_window", "#q",
    "hotkey_cheatsheet", "#/",
    "vd_go_1", "CapsLock & 1",
    "vd_go_2", "CapsLock & 2",
    "vd_go_3", "CapsLock & 3",
    "vd_go_4", "CapsLock & 4",
    "vd_move_follow_1", "CapsLock & q",
    "vd_move_follow_2", "CapsLock & w",
    "vd_move_follow_3", "CapsLock & e",
    "vd_move_follow_4", "CapsLock & r",
    "vd_move_1", "CapsLock & a",
    "vd_move_2", "CapsLock & s",
    "vd_move_3", "CapsLock & d",
    "vd_move_4", "CapsLock & f",
    "vd_go_prev", "CapsLock & Left",
    "vd_go_next", "CapsLock & Right",
    "vd_move_follow_prev", "#!Left",
    "vd_move_follow_next", "#!Right",
    "vd_toggle_pin_window", "CapsLock & p",
    "rotate_wallpaper", "#!w",
    "privacy_curtain", "<!+l"
)

global GLOBAL_APP_SWITCHER_ENABLED := true
global GLOBAL_SWITCHER_CURRENT_DESKTOP_ONLY := true
global GLOBAL_SWITCHER_VISIBLE_APP_COUNT := 9
global GLOBAL_SWITCHER_ANIMATION_DURATION_MS := 120
global GLOBAL_SWITCHER_FORWARD_HOTKEY := "!Tab"
global GLOBAL_SWITCHER_BACKWARD_HOTKEY := "!+Tab"

global DIAGNOSTIC_LOGGING_ENABLED := false
global DIAGNOSTIC_LOG_MAX_BYTES := 1048576

global VIRTUAL_DESKTOP_MIN_COUNT := 4

global VIRTUAL_DESKTOP_PANEL_ENABLED := true
global VIRTUAL_DESKTOP_PANEL_HOTKEY := "!``"
global VIRTUAL_DESKTOP_PANEL_MODE := "overview"
global VIRTUAL_DESKTOP_PANEL_VISIBLE_COUNT := 6
global VIRTUAL_DESKTOP_PANEL_SHOW_HINTS := true
global VIRTUAL_DESKTOP_OSD_ENABLED := true
global VIRTUAL_DESKTOP_OSD_DURATION_MS := 650

global WALLPAPER_ROTATOR_ENABLED := false
global WALLPAPER_ROTATOR_INTERVAL_MINUTES := 10
global WALLPAPER_ROTATOR_MONITOR_COUNT := 0
global WALLPAPER_ROTATOR_ROTATE_ON_STARTUP := true
global WALLPAPER_ROTATOR_OSD_ENABLED := true
global WALLPAPER_ROTATOR_OSD_DURATION_MS := 1500
global WALLPAPER_ROTATOR_DEFAULT_FOLDER := ""
global WALLPAPER_ROTATOR_MONITOR_FOLDERS := Map()

global PRIVACY_CURTAIN_ENABLED := true
global PRIVACY_CURTAIN_EXIT_HOTKEY := "Esc"
global PRIVACY_CURTAIN_BLUR_RADIUS := 20
global PRIVACY_CURTAIN_DIM_ALPHA := 96
global PRIVACY_CURTAIN_CLOCK_MODE := "primary"
global PRIVACY_CURTAIN_SHOW_SECONDS := false
global PRIVACY_CURTAIN_SHOW_HINT := true
global PRIVACY_CURTAIN_DOUBLE_CLICK_EXIT := true
global PRIVACY_CURTAIN_FADE_DURATION_MS := 120

global WEZTERM_QUAKE_ENABLED := true
global WEZTERM_QUAKE_WIDTH_PERCENT := 90
global WEZTERM_QUAKE_HEIGHT_PERCENT := 45
global WEZTERM_QUAKE_WINDOW_CLASS := "wezterm.quake"
global WEZTERM_QUAKE_FOCUS_GRACE_MS := 220
global WEZTERM_QUAKE_HIDE_ON_FOCUS_LOSS := true

; 窗口切换器搜索别名表（键为小写应用名/进程名去 .exe，值为空格分隔的中文或缩写别名）。
; 可在 user_config.local.ahk 中追加或覆盖，例如：SWITCHER_SEARCH_ALIASES["myapp"] := "我的应用 wdyy"
global SWITCHER_SEARCH_ALIASES := Map(
    "wechat", "微信 wx wechat weixin",
    "weixin", "微信 wx wechat weixin",
    "wxwork", "企业微信 qywx wecom",
    "qq", "qq 腾讯 tim",
    "code", "vscode vsc visual studio code 代码编辑器",
    "vscodium", "vscodium codium 编辑器",
    "chrome", "chrome 谷歌浏览器 google",
    "chromium", "chromium 浏览器",
    "msedge", "edge 微软浏览器 microsoft edge",
    "firefox", "firefox 火狐浏览器",
    "zen", "zen 浏览器",
    "windowsterminal", "terminal wt 终端 命令行 powershell",
    "wt", "terminal wt 终端 命令行 powershell",
    "wezterm-gui", "wezterm terminal 终端 命令行 powershell",
    "explorer", "explorer 资源管理器 文件夹 文件管理器",
    "winword", "word 文档 doc docx",
    "powerpnt", "powerpoint ppt 演示文稿 幻灯片",
    "excel", "excel 表格 xls xlsx",
    "obsidian", "obsidian ob 笔记",
    "zotero", "zotero 文献 论文",
    "thunderbird", "thunderbird 邮件 邮箱 mail",
    "notepad", "notepad 记事本 文本",
    "notepad++", "notepad++ npp 记事本",
    "wps", "wps 办公 文档 表格 ppt",
    "dingtalk", "钉钉 dd dingtalk",
    "feishu", "飞书 fs feishu lark",
    "lark", "飞书 fs feishu lark",
    "cloudmusic", "网易云音乐 wyy wyyyy music 音乐",
    "qqmusic", "qq音乐 music 音乐",
    "bilibili", "哔哩哔哩 b站 blbl bilibili",
    "clash-verge", "clash 代理 proxy 梯子",
    "taskmgr", "任务管理器 rwglq taskmgr",
    "mstsc", "远程桌面 yczm rdp mstsc",
    "snippingtool", "截图 jt snipping"
)

