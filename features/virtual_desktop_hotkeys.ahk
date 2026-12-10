#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\vd\VD.ah2

; 保证四组桌面快捷键始终有对应的虚拟桌面。
VD.createUntil(VIRTUAL_DESKTOP_MIN_COUNT)

; 切换到指定桌面。
CapsLock & 1::{
    VD.goToDesktopNum(1)
    ShowVirtualDesktopSwitchOsd(1)
}
CapsLock & 2::{
    VD.goToDesktopNum(2)
    ShowVirtualDesktopSwitchOsd(2)
}
CapsLock & 3::{
    VD.goToDesktopNum(3)
    ShowVirtualDesktopSwitchOsd(3)
}
CapsLock & 4::{
    VD.goToDesktopNum(4)
    ShowVirtualDesktopSwitchOsd(4)
}

; 将活动窗口移动到指定桌面并跟随。
CapsLock & q::{
    VD.MoveWindowToDesktopNum("A", 1).follow()
    ShowVirtualDesktopSwitchOsd(1)
}
CapsLock & w::{
    VD.MoveWindowToDesktopNum("A", 2).follow()
    ShowVirtualDesktopSwitchOsd(2)
}
CapsLock & e::{
    VD.MoveWindowToDesktopNum("A", 3).follow()
    ShowVirtualDesktopSwitchOsd(3)
}
CapsLock & r::{
    VD.MoveWindowToDesktopNum("A", 4).follow()
    ShowVirtualDesktopSwitchOsd(4)
}

; 将活动窗口移动到指定桌面但不跟随。
CapsLock & a::VD.MoveWindowToDesktopNum("A", 1)
CapsLock & s::VD.MoveWindowToDesktopNum("A", 2)
CapsLock & d::VD.MoveWindowToDesktopNum("A", 3)
CapsLock & f::VD.MoveWindowToDesktopNum("A", 4)

; 将活动窗口移动到相邻桌面并跟随。
#!Left::{
    VD.MoveWindowToRelativeDesktopNum("A", -1).follow()
    ShowVirtualDesktopSwitchOsd()
}
#!Right::{
    VD.MoveWindowToRelativeDesktopNum("A", 1).follow()
    ShowVirtualDesktopSwitchOsd()
}

; 创建或删除桌面。
!NumpadAdd::VD.createDesktop(true)
#NumpadAdd::VD.createDesktop(false)
!NumpadSub::VD.removeDesktop(VD.getCurrentDesktopNum())
#!NumpadSub::VD.removeDesktop(VD.getCount())

; 恢复到至少四个桌面。
^+NumpadAdd::VD.createUntil(VIRTUAL_DESKTOP_MIN_COUNT)

; 删除桌面 3，必要时将桌面 1 作为回退桌面。
^+NumpadSub::{
    VD.createUntil(Max(
        VIRTUAL_DESKTOP_MIN_COUNT,
        VIRTUAL_DESKTOP_RECOVERY_DELETE_DESKTOP
    ))
    Sleep 1000
    VD.removeDesktop(
        VIRTUAL_DESKTOP_RECOVERY_DELETE_DESKTOP,
        VIRTUAL_DESKTOP_RECOVERY_FALLBACK_DESKTOP
    )
}

; 在所有桌面固定或取消固定活动窗口。
Numpad0::VD.TogglePinWindow("A")
^Numpad0::VD.PinWindow("A")
!Numpad0::VD.UnPinWindow("A")
#Numpad0::MsgBox VD.IsWindowPinned("A")

; 在所有桌面固定或取消固定活动应用。
NumpadDot::VD.TogglePinApp("A")
^NumpadDot::VD.PinApp("A")
!NumpadDot::VD.UnPinApp("A")
#NumpadDot::MsgBox VD.IsAppPinned("A")

