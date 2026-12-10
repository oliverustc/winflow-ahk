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
    "show_window_class", ">!t",
    "toggle_terminal", "#Enter",
    "new_terminal", "#+Enter",
    "search_google", "<!g",
    "search_github", "<!<+g",
    "search_scholar", "<!s",
    "search_dblp", "<!d",
    "explorer_terminal", "^!t",
    "explorer_vscode", "^!v",
    "close_window", "#q"
)

global GLOBAL_APP_SWITCHER_ENABLED := true
global GLOBAL_SWITCHER_VISIBLE_APP_COUNT := 12
global GLOBAL_SWITCHER_ANIMATION_DURATION_MS := 120
global GLOBAL_SWITCHER_FORWARD_HOTKEY := "!Tab"
global GLOBAL_SWITCHER_BACKWARD_HOTKEY := "!+Tab"

global DIAGNOSTIC_LOGGING_ENABLED := false
global DIAGNOSTIC_LOG_MAX_BYTES := 1048576

global VIRTUAL_DESKTOP_MIN_COUNT := 4
global VIRTUAL_DESKTOP_RECOVERY_DELETE_DESKTOP := 3
global VIRTUAL_DESKTOP_RECOVERY_FALLBACK_DESKTOP := 1

global VIRTUAL_DESKTOP_PANEL_ENABLED := true
global VIRTUAL_DESKTOP_PANEL_HOTKEY := "#Tab"
global VIRTUAL_DESKTOP_PANEL_MODE := "overview"
global VIRTUAL_DESKTOP_PANEL_VISIBLE_COUNT := 6
global VIRTUAL_DESKTOP_PANEL_SHOW_HINTS := true
global VIRTUAL_DESKTOP_OSD_ENABLED := true
global VIRTUAL_DESKTOP_OSD_DURATION_MS := 650

