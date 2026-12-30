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

; 多屏静态壁纸随机轮换示例（默认关闭）：
; WALLPAPER_ROTATOR_ENABLED := true
; WALLPAPER_ROTATOR_INTERVAL_MINUTES := 10
; WALLPAPER_ROTATOR_MONITOR_COUNT := 0 ; 0 = 自动全部活动显示器
; WALLPAPER_ROTATOR_DEFAULT_FOLDER := "C:\Path\To\Wallpapers"
; WALLPAPER_ROTATOR_MONITOR_FOLDERS["landscape"] := "C:\Path\To\Wallpapers\Landscape"
; WALLPAPER_ROTATOR_MONITOR_FOLDERS["portrait"] := "C:\Path\To\Wallpapers\Portrait"
; WALLPAPER_ROTATOR_MONITOR_FOLDERS[1] := "C:\Path\To\Monitor1"
; WALLPAPER_ROTATOR_MONITOR_FOLDERS[2] := "C:\Path\To\Monitor2"

; 隐私模糊时钟幕布覆盖示例（默认开启，左 Alt+Shift+L 触发，Esc / 双击退出）：
; USER_HOTKEYS["privacy_curtain"] := "<!+l"
; PRIVACY_CURTAIN_ENABLED := true
; PRIVACY_CURTAIN_EXIT_HOTKEY := "Esc"
; PRIVACY_CURTAIN_BLUR_RADIUS := 20         ; 6~60，越大越柔和
; PRIVACY_CURTAIN_DIM_ALPHA := 96           ; 0~240，越大背景越暗
; PRIVACY_CURTAIN_CLOCK_MODE := "primary"   ; "primary" | "active" | "all"
; PRIVACY_CURTAIN_SHOW_SECONDS := false
; PRIVACY_CURTAIN_SHOW_HINT := true
; PRIVACY_CURTAIN_DOUBLE_CLICK_EXIT := true
; PRIVACY_CURTAIN_FADE_DURATION_MS := 120

; WezTerm Quake 下拉终端覆盖示例（默认开启，Win+` 呼出，活动屏居中贴顶，失焦自动隐藏）：
; USER_HOTKEYS["wezterm_quake"] := "#SC029"
; WEZTERM_QUAKE_ENABLED := true
; WEZTERM_QUAKE_WIDTH_PERCENT := 90          ; 30~100
; WEZTERM_QUAKE_HEIGHT_PERCENT := 45         ; 20~95
; WEZTERM_QUAKE_WINDOW_CLASS := "wezterm.quake"
; WEZTERM_QUAKE_FOCUS_GRACE_MS := 220        ; 50~1000
; WEZTERM_QUAKE_HIDE_ON_FOCUS_LOSS := true

