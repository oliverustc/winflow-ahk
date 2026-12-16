#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\features\global_switcher.ahk

ShowGlobalAppSwitcher(direction := 1, triggerHotkey := "") {
    global activeGlobalAppSwitcher, activeAppWindowSwitcher, activeVirtualDesktopPanel
    global GLOBAL_SWITCHER_FORWARD_HOTKEY, GLOBAL_SWITCHER_BACKWARD_HOTKEY
    if IsSet(activeAppWindowSwitcher)
        && IsObject(activeAppWindowSwitcher)
        && !activeAppWindowSwitcher.Closed
        activeAppWindowSwitcher.Close()
    if IsSet(activeVirtualDesktopPanel)
        && IsObject(activeVirtualDesktopPanel)
        && !activeVirtualDesktopPanel.Closed
        activeVirtualDesktopPanel.Close()
    if IsSet(CloseHotkeyCheatsheetIfOpen)
        CloseHotkeyCheatsheetIfOpen(false)

    if IsGlobalAppSwitcherOpen() {
        if !activeGlobalAppSwitcher.IsOwnedWindow(WinExist("A")) {
            targetGui := activeGlobalAppSwitcher.SearchMode && IsObject(activeGlobalAppSwitcher.SearchGui)
                ? activeGlobalAppSwitcher.SearchGui
                : activeGlobalAppSwitcher.Window
            if IsObject(targetGui)
                try WinActivate "ahk_id " targetGui.Hwnd
        }
        activeGlobalAppSwitcher.Move(direction)
        return
    }

    originHwnd := WinExist("A")
    apps := GetGlobalSwitcherApps()
    if apps.Length = 0 || (apps.Length = 1 && apps[1].Windows.Length < 2) {
        Send "!{Tab}"
        return
    }

    resolvedHotkey := triggerHotkey != ""
        ? triggerHotkey
        : (direction >= 0 ? GLOBAL_SWITCHER_FORWARD_HOTKEY : GLOBAL_SWITCHER_BACKWARD_HOTKEY)
    activeGlobalAppSwitcher := GlobalAppSwitcher(apps, originHwnd, direction, resolvedHotkey)
    activeGlobalAppSwitcher.Show()
}

MoveGlobalSwitcherPreview(direction := 1) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.MovePreview(direction)
}

MoveGlobalSwitcherHorizontal(direction) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.MoveHorizontal(direction)
}

MoveGlobalSwitcherVertical(direction) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.MoveVertical(direction)
}

MoveGlobalSwitcherPage(direction) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.MovePage(direction)
}

MoveGlobalSwitcherBoundary(toEnd := false) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.MoveToBoundary(toEnd)
}

SelectGlobalSwitcherNumber(number) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.SelectNumber(number)
}

ToggleGlobalSwitcherPinned() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.TogglePinned()
    ; 防止按住空格时由键盘自动重复在固定/瞬时模式之间来回切换。
    KeyWait "Space"
}

CommitGlobalAppSwitcher() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.Commit()
}

CancelGlobalAppSwitcher() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.Cancel()
}

CloseGlobalSwitcherWindow() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.CloseSelectedWindow()
    ; 防止按住 q 时由键盘自动重复连续关闭多个窗口。
    KeyWait "q"
}

EnterGlobalSwitcherSearch() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen()
        activeGlobalAppSwitcher.EnterSearchMode()
}

MoveGlobalSwitcherSearchApp(direction) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherSearchOpen()
        activeGlobalAppSwitcher.Move(direction)
}

MoveGlobalSwitcherSearchVertical(direction) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherSearchOpen()
        activeGlobalAppSwitcher.SearchMoveVertical(direction)
}

HandleGlobalSwitcherSearchEscape() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherSearchOpen()
        activeGlobalAppSwitcher.HandleSearchEscape()
}

SelectAllGlobalSwitcherSearch() {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherSearchOpen()
        activeGlobalAppSwitcher.SelectAllSearchText()
}

RegisterGlobalSwitcherHotkeys() {
    global GLOBAL_SWITCHER_FORWARD_HOTKEY, GLOBAL_SWITCHER_BACKWARD_HOTKEY
    HotIf IsGlobalAppSwitcherEnabled
    if GLOBAL_SWITCHER_FORWARD_HOTKEY != ""
        Hotkey GLOBAL_SWITCHER_FORWARD_HOTKEY, (*) => ShowGlobalAppSwitcher(1, GLOBAL_SWITCHER_FORWARD_HOTKEY)
    if GLOBAL_SWITCHER_BACKWARD_HOTKEY != ""
        Hotkey GLOBAL_SWITCHER_BACKWARD_HOTKEY, (*) => ShowGlobalAppSwitcher(-1, GLOBAL_SWITCHER_BACKWARD_HOTKEY)
    HotIf
}

RegisterGlobalSwitcherHotkeys()

#HotIf IsGlobalAppSwitcherFocused() && !IsGlobalAppSwitcherSearchOpen()
!`::MoveGlobalSwitcherPreview(1)
!+`::MoveGlobalSwitcherPreview(-1)
Tab::ShowGlobalAppSwitcher(1)
+Tab::ShowGlobalAppSwitcher(-1)
*Left::MoveGlobalSwitcherHorizontal(-1)
*Right::MoveGlobalSwitcherHorizontal(1)
*h::MoveGlobalSwitcherHorizontal(-1)
*l::MoveGlobalSwitcherHorizontal(1)
*Up::MoveGlobalSwitcherVertical(-1)
*Down::MoveGlobalSwitcherVertical(1)
*k::MoveGlobalSwitcherVertical(-1)
*j::MoveGlobalSwitcherVertical(1)
*Home::MoveGlobalSwitcherBoundary(false)
*End::MoveGlobalSwitcherBoundary(true)
*[::MoveGlobalSwitcherPage(-1)
*]::MoveGlobalSwitcherPage(1)
*PgUp::MoveGlobalSwitcherPage(-1)
*PgDn::MoveGlobalSwitcherPage(1)
*1::SelectGlobalSwitcherNumber(1)
*2::SelectGlobalSwitcherNumber(2)
*3::SelectGlobalSwitcherNumber(3)
*4::SelectGlobalSwitcherNumber(4)
*5::SelectGlobalSwitcherNumber(5)
*6::SelectGlobalSwitcherNumber(6)
*7::SelectGlobalSwitcherNumber(7)
*8::SelectGlobalSwitcherNumber(8)
*9::SelectGlobalSwitcherNumber(9)
*Numpad1::SelectGlobalSwitcherNumber(1)
*Numpad2::SelectGlobalSwitcherNumber(2)
*Numpad3::SelectGlobalSwitcherNumber(3)
*Numpad4::SelectGlobalSwitcherNumber(4)
*Numpad5::SelectGlobalSwitcherNumber(5)
*Numpad6::SelectGlobalSwitcherNumber(6)
*Numpad7::SelectGlobalSwitcherNumber(7)
*Numpad8::SelectGlobalSwitcherNumber(8)
*Numpad9::SelectGlobalSwitcherNumber(9)
*Space::ToggleGlobalSwitcherPinned()
*q::CloseGlobalSwitcherWindow()
/::EnterGlobalSwitcherSearch()
!f::EnterGlobalSwitcherSearch()
!/::EnterGlobalSwitcherSearch()
^f::EnterGlobalSwitcherSearch()
*Enter::CommitGlobalAppSwitcher()
*NumpadEnter::CommitGlobalAppSwitcher()
*Esc::CancelGlobalAppSwitcher()
#HotIf

#HotIf IsGlobalAppSwitcherFocused() && IsGlobalAppSwitcherSearchOpen()
Tab::MoveGlobalSwitcherSearchApp(1)
+Tab::MoveGlobalSwitcherSearchApp(-1)
!h::MoveGlobalSwitcherSearchApp(-1)
!l::MoveGlobalSwitcherSearchApp(1)
!j::MoveGlobalSwitcherSearchVertical(1)
!k::MoveGlobalSwitcherSearchVertical(-1)
!q::CloseGlobalSwitcherWindow()
*Down::MoveGlobalSwitcherSearchVertical(1)
*Up::MoveGlobalSwitcherSearchVertical(-1)
^n::MoveGlobalSwitcherSearchVertical(1)
^p::MoveGlobalSwitcherSearchVertical(-1)
^f::SelectAllGlobalSwitcherSearch()
!f::SelectAllGlobalSwitcherSearch()
*Enter::CommitGlobalAppSwitcher()
*NumpadEnter::CommitGlobalAppSwitcher()
*Esc::CancelGlobalAppSwitcher()
#HotIf

