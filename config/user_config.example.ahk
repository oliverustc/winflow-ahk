#Requires AutoHotkey v2.0

/*
复制为 user_config.local.ahk 后按需修改。

只写与 defaults.ahk 不同的值，不要复制整份默认配置。这样仓库以后增加配置项时，
本地文件会自动继承新默认值。
*/

; 应用路径示例：
USER_APP_PATHS["terminal"] := EnvGet("LOCALAPPDATA")
    . "\Microsoft\WindowsApps\wt.exe"
; USER_APP_PATHS["firefox"] := A_ProgramsCommon "\Firefox.lnk"
; USER_APP_PATHS["vscode"] := A_Programs
;     . "\Visual Studio Code\Visual Studio Code.lnk"

; 快捷键覆盖或禁用示例：
; USER_HOTKEYS["firefox"] := ">!f"
; USER_HOTKEYS["debian"] := ""

; 标量配置覆盖示例：
; SCRIPT_PROCESS_PRIORITY := "Normal"
; GLOBAL_SWITCHER_VISIBLE_APP_COUNT := 10
; DIAGNOSTIC_LOGGING_ENABLED := true
; VIRTUAL_DESKTOP_MIN_COUNT := 4

