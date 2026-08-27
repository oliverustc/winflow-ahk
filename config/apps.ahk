#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk

CoordMode "Mouse", "Screen"

wt := USER_APP_PATHS["terminal"]
debian := USER_APP_PATHS["debian"]
firefox := USER_APP_PATHS["firefox"]
chrome := USER_APP_PATHS["chrome"]
chromium := USER_APP_PATHS["chromium"]
edge := USER_APP_PATHS["edge"]
zen := USER_APP_PATHS["zen"]
word := USER_APP_PATHS["word"]
ppt := USER_APP_PATHS["powerpoint"]
obsidian := USER_APP_PATHS["obsidian"]
vscode := USER_APP_PATHS["vscode"]
vscodium := USER_APP_PATHS["vscodium"]
thunderbird := USER_APP_PATHS["thunderbird"]
tortoisesvn := USER_APP_PATHS["tortoisesvn"]
zotero := USER_APP_PATHS["zotero"]

/* 通用功能 */
; 将快捷方式解析为真实程序路径，以便准确区分 Chrome 和 Chromium 等同名进程。

