#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\features\app_switcher.ahk

ToggleWindow(launchTarget, winTitle, applicationName := "应用", configKey := "") {
    if WinActive(winTitle) {
        WinMinimize winTitle
    } else if WinExist(winTitle) {
        WinActivate winTitle
    } else {
        RunApplication(launchTarget, applicationName, configKey)
    }
}
