#Requires AutoHotkey v2.0
#SingleInstance Force
#WinActivateForce
#Include %A_ScriptDir%\config\user_config.ahk

ListLines false
SendMode "Input"
SetWorkingDir A_ScriptDir
KeyHistory 0
ProcessSetPriority SCRIPT_PROCESS_PRIORITY
SetWinDelay -1
SetControlDelay -1

#Include %A_ScriptDir%\features\app_hotkeys.ahk
#Include %A_ScriptDir%\features\virtual_desktop_hotkeys.ahk
#Include %A_ScriptDir%\features\virtual_desktop_controller.ahk
#Include %A_ScriptDir%\features\global_switcher_controller.ahk
#Include %A_ScriptDir%\features\wallpaper_rotator.ahk
#Include %A_ScriptDir%\features\privacy_curtain.ahk
#Include %A_ScriptDir%\features\wezterm_quake.ahk
#Include %A_ScriptDir%\features\hotkey_cheatsheet.ahk
#Include *i %A_ScriptDir%\local\local_features.ahk
#Include %A_ScriptDir%\features\runtime_cleanup.ahk
#Include %A_ScriptDir%\features\tray_menu.ahk
