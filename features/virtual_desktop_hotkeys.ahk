#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\vd\VD.ah2

; 保证四组桌面快捷键始终有对应的虚拟桌面。
VD.createUntil(VIRTUAL_DESKTOP_MIN_COUNT)

GoToVirtualDesktopWithOsd(desktopNum) {
    VD.goToDesktopNum(desktopNum)
    ShowVirtualDesktopSwitchOsd(desktopNum)
}

MoveActiveWindowToDesktopWithFollow(desktopNum) {
    VD.MoveWindowToDesktopNum("A", desktopNum).follow()
    ShowVirtualDesktopSwitchOsd(desktopNum)
}

GoToRelativeVirtualDesktopWithOsd(delta) {
    VD.goToRelativeDesktopNum(delta)
    ShowVirtualDesktopSwitchOsd()
}

MoveActiveWindowToRelativeDesktopWithFollow(delta) {
    VD.MoveWindowToRelativeDesktopNum("A", delta).follow()
    ShowVirtualDesktopSwitchOsd()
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

    RegisterConfiguredHotkey("vd_move_1", (*) => VD.MoveWindowToDesktopNum("A", 1))
    RegisterConfiguredHotkey("vd_move_2", (*) => VD.MoveWindowToDesktopNum("A", 2))
    RegisterConfiguredHotkey("vd_move_3", (*) => VD.MoveWindowToDesktopNum("A", 3))
    RegisterConfiguredHotkey("vd_move_4", (*) => VD.MoveWindowToDesktopNum("A", 4))

    RegisterConfiguredHotkey("vd_go_prev", (*) => GoToRelativeVirtualDesktopWithOsd(-1))
    RegisterConfiguredHotkey("vd_go_next", (*) => GoToRelativeVirtualDesktopWithOsd(1))
    RegisterConfiguredHotkey("vd_move_follow_prev", (*) => MoveActiveWindowToRelativeDesktopWithFollow(-1))
    RegisterConfiguredHotkey("vd_move_follow_next", (*) => MoveActiveWindowToRelativeDesktopWithFollow(1))
    RegisterConfiguredHotkey("vd_toggle_pin_window", (*) => VD.TogglePinWindow("A"))
}

RegisterVirtualDesktopHotkeys()
