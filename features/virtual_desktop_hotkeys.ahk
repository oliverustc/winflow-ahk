#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\vd\VD.ah2

; 保证四组桌面快捷键始终有对应的虚拟桌面。
VD.createUntil(VIRTUAL_DESKTOP_MIN_COUNT)

IsValidVirtualDesktopNum(desktopNum) {
    if desktopNum < 1
        return false
    count := 0
    try count := VD.getCount()
    return count > 0 && desktopNum <= count
}

GoToVirtualDesktopWithOsd(desktopNum) {
    if !IsValidVirtualDesktopNum(desktopNum)
        return
    try {
        VD.goToDesktopNum(desktopNum)
        ShowVirtualDesktopSwitchOsd(desktopNum)
    }
}

MoveActiveWindowToDesktopWithFollow(desktopNum) {
    if !IsValidVirtualDesktopNum(desktopNum)
        return
    try {
        VD.MoveWindowToDesktopNum("A", desktopNum).follow()
        ShowVirtualDesktopSwitchOsd(desktopNum)
    }
}

MoveActiveWindowToDesktop(desktopNum) {
    if !IsValidVirtualDesktopNum(desktopNum)
        return
    try VD.MoveWindowToDesktopNum("A", desktopNum)
}

GoToRelativeVirtualDesktopWithOsd(delta) {
    try {
        VD.goToRelativeDesktopNum(delta)
        ShowVirtualDesktopSwitchOsd()
    }
}

MoveActiveWindowToRelativeDesktopWithFollow(delta) {
    try {
        VD.MoveWindowToRelativeDesktopNum("A", delta).follow()
        ShowVirtualDesktopSwitchOsd()
    }
}

RegisterVirtualDesktopHotkeys() {
    RegisterConfiguredHotkey("vd_go_1", (*) => GoToVirtualDesktopWithOsd(1))
    RegisterConfiguredHotkey("vd_go_2", (*) => GoToVirtualDesktopWithOsd(2))
    RegisterConfiguredHotkey("vd_go_3", (*) => GoToVirtualDesktopWithOsd(3))
    RegisterConfiguredHotkey("vd_go_4", (*) => GoToVirtualDesktopWithOsd(4))

    RegisterConfiguredHotkey("vd_move_follow_1", (*) => MoveActiveWindowToDesktopWithFollow(1))
    RegisterConfiguredHotkey("vd_move_follow_2", (*) => MoveActiveWindowToDesktopWithFollow(2))
    RegisterConfiguredHotkey("vd_move_follow_3", (*) => MoveActiveWindowToDesktopWithFollow(3))
    RegisterConfiguredHotkey("vd_move_follow_4", (*) => MoveActiveWindowToDesktopWithFollow(4))

    RegisterConfiguredHotkey("vd_move_1", (*) => MoveActiveWindowToDesktop(1))
    RegisterConfiguredHotkey("vd_move_2", (*) => MoveActiveWindowToDesktop(2))
    RegisterConfiguredHotkey("vd_move_3", (*) => MoveActiveWindowToDesktop(3))
    RegisterConfiguredHotkey("vd_move_4", (*) => MoveActiveWindowToDesktop(4))

    RegisterConfiguredHotkey("vd_go_prev", (*) => GoToRelativeVirtualDesktopWithOsd(-1))
    RegisterConfiguredHotkey("vd_go_next", (*) => GoToRelativeVirtualDesktopWithOsd(1))
    RegisterConfiguredHotkey("vd_move_follow_prev", (*) => MoveActiveWindowToRelativeDesktopWithFollow(-1))
    RegisterConfiguredHotkey("vd_move_follow_next", (*) => MoveActiveWindowToRelativeDesktopWithFollow(1))
    RegisterConfiguredHotkey("vd_toggle_pin_window", (*) => VD.TogglePinWindow("A"))
}

RegisterVirtualDesktopHotkeys()
