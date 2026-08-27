#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\features\global_switcher.ahk

ShowGlobalAppSwitcher(direction := 1) {
    global activeGlobalAppSwitcher
    if IsGlobalAppSwitcherOpen() {
        activeGlobalAppSwitcher.Move(direction)
        return
    }

    originHwnd := WinExist("A")
    apps := GetGlobalSwitcherApps()
    if apps.Length < 2 {
        Send "!{Tab}"
        return
    }

    activeGlobalAppSwitcher := GlobalAppSwitcher(apps, originHwnd, direction)
    activeGlobalAppSwitcher.Show()
}

ShowGlobalAppSwitcherAtIndex(apps, originHwnd, index, state := 0) {
    global activeGlobalAppSwitcher
    switcher := GlobalAppSwitcher(apps, originHwnd, 1)
    switcher.SelectedAppIndex := index
    switcher.VisibleStart := Max(
        1,
        Min(index - Floor(switcher.VisibleCount / 2), apps.Length - switcher.VisibleCount + 1)
    )
    ; GUI 在构造时已创建控件，按新的分页起点重建一次即可。
    try switcher.Window.Destroy()
    switcher.IconControls := []
    switcher.BadgeControls := []
    switcher.LeftOverflowControl := 0
    switcher.RightOverflowControl := 0
    switcher.BuildMainGui()
    if IsObject(state) {
        switcher.Pinned := state.Pinned
        switcher.FocusLayer := state.FocusLayer
        switcher.ReleaseArmed := state.ReleaseArmed
    }
    activeGlobalAppSwitcher := switcher
    switcher.Show()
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

RegisterGlobalSwitcherHotkeys() {
    global GLOBAL_SWITCHER_FORWARD_HOTKEY, GLOBAL_SWITCHER_BACKWARD_HOTKEY
    HotIf IsGlobalAppSwitcherEnabled
    if GLOBAL_SWITCHER_FORWARD_HOTKEY != ""
        Hotkey GLOBAL_SWITCHER_FORWARD_HOTKEY, (*) => ShowGlobalAppSwitcher(1)
    if GLOBAL_SWITCHER_BACKWARD_HOTKEY != ""
        Hotkey GLOBAL_SWITCHER_BACKWARD_HOTKEY, (*) => ShowGlobalAppSwitcher(-1)
    HotIf
}

RegisterGlobalSwitcherHotkeys()

#HotIf IsGlobalAppSwitcherOpen()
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
*1::SelectGlobalSwitcherNumber(1)
*2::SelectGlobalSwitcherNumber(2)
*3::SelectGlobalSwitcherNumber(3)
*4::SelectGlobalSwitcherNumber(4)
*5::SelectGlobalSwitcherNumber(5)
*6::SelectGlobalSwitcherNumber(6)
*7::SelectGlobalSwitcherNumber(7)
*8::SelectGlobalSwitcherNumber(8)
*9::SelectGlobalSwitcherNumber(9)
*Space::ToggleGlobalSwitcherPinned()
*Enter::CommitGlobalAppSwitcher()
*NumpadEnter::CommitGlobalAppSwitcher()
Esc::CancelGlobalAppSwitcher()
#HotIf

