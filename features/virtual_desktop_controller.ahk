#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\features\virtual_desktop_panel.ahk

CloseVirtualDesktopPanelIfOpen() {
    global activeVirtualDesktopPanel
    if IsSet(activeVirtualDesktopPanel)
        && IsObject(activeVirtualDesktopPanel)
        && !activeVirtualDesktopPanel.Closed
        activeVirtualDesktopPanel.Close()
}

CloseVirtualDesktopOsdIfOpen() {
    global activeVirtualDesktopOsd
    if IsSet(activeVirtualDesktopOsd)
        && IsObject(activeVirtualDesktopOsd)
        && !activeVirtualDesktopOsd.Closed
        activeVirtualDesktopOsd.Close()
}

ShowVirtualDesktopSwitchOsd(desktopNum := 0) {
    global VIRTUAL_DESKTOP_OSD_ENABLED, activeVirtualDesktopOsd
    if !VIRTUAL_DESKTOP_OSD_ENABLED || IsVirtualDesktopPanelOpen()
        return

    count := 1
    try count := Max(1, VD.getCount())
    targetNum := desktopNum > 0 ? desktopNum : 1
    if desktopNum <= 0
        try targetNum := VD.getCurrentDesktopNum()
    targetNum := Min(Max(1, targetNum), count)
    name := GetVirtualDesktopDisplayName(targetNum)

    CloseVirtualDesktopOsdIfOpen()
    activeVirtualDesktopOsd := VirtualDesktopOsd(targetNum, count, name)
}

ToggleVirtualDesktopPanel(forcedMode := "") {
    global activeVirtualDesktopPanel, activeGlobalAppSwitcher, activeAppWindowSwitcher
    global VIRTUAL_DESKTOP_PANEL_MODE

    if IsVirtualDesktopPanelOpen() {
        activeVirtualDesktopPanel.Cancel()
        return
    }

    if IsSet(activeGlobalAppSwitcher)
        && IsObject(activeGlobalAppSwitcher)
        && !activeGlobalAppSwitcher.Closed
        activeGlobalAppSwitcher.Close()
    if IsSet(activeAppWindowSwitcher)
        && IsObject(activeAppWindowSwitcher)
        && !activeAppWindowSwitcher.Closed
        activeAppWindowSwitcher.Close()
    if IsSet(CloseHotkeyCheatsheetIfOpen)
        CloseHotkeyCheatsheetIfOpen(false)
    CloseVirtualDesktopOsdIfOpen()

    originHwnd := WinExist("A")
    snapshot := GetVirtualDesktopSnapshot(originHwnd)
    mode := forcedMode != "" ? forcedMode : VIRTUAL_DESKTOP_PANEL_MODE
    activeVirtualDesktopPanel := VirtualDesktopPanel(snapshot, mode)
    activeVirtualDesktopPanel.Show()
}

MoveVirtualDesktopPanelHorizontal(delta) {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.MoveHorizontal(delta)
}

MoveVirtualDesktopPanelVertical(delta) {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.MoveVertical(delta)
}

MoveVirtualDesktopPanelBoundary(toEnd := false) {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.MoveToBoundary(toEnd)
}

SelectVirtualDesktopPanelNumber(number) {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.SelectNumber(number)
}

ToggleVirtualDesktopPanelAppLayer() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.ToggleAppPreviewLayer()
    KeyWait "Space"
}

MoveOriginWindowFromVirtualDesktopPanel(follow := false) {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.MoveOriginWindow(follow)
    KeyWait "m"
}

CreateDesktopFromVirtualDesktopPanel(waitKey := "n") {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.CreateNewDesktop()
    if waitKey != ""
        KeyWait waitKey
}

RemoveDesktopFromVirtualDesktopPanel(waitKey := "") {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.RemoveSelectedDesktop()
    ; 防止长按 Delete 或 Alt+X 时由键盘自动重复连续删除多个虚拟桌面。
    if waitKey != ""
        KeyWait waitKey
}

RenameDesktopFromVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.RenameSelectedDesktop()
}

TogglePinFromVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.TogglePinOriginWindow()
    KeyWait "p"
}

ClosePreviewWindowFromVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.CloseSelectedPreviewWindow()
    KeyWait "q"
}

CommitVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.Commit()
}

CancelVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.Cancel()
}

EnterVirtualDesktopPanelSearch(initialText := "") {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.EnterSearchMode(initialText)
}

MoveVirtualDesktopSearchSelection(delta) {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelSearchOpen()
        activeVirtualDesktopPanel.MoveSearchSelection(delta)
}

CommitVirtualDesktopSearchSelection() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelSearchOpen()
        activeVirtualDesktopPanel.CommitSearchSelection()
}

CloseVirtualDesktopSearchWindow() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelSearchOpen()
        activeVirtualDesktopPanel.CloseSelectedSearchWindow()
    KeyWait "q"
}

HandleVirtualDesktopSearchEscape() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelSearchOpen()
        activeVirtualDesktopPanel.HandleSearchEscape()
}

SelectAllVirtualDesktopSearch() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelSearchOpen()
        activeVirtualDesktopPanel.SelectAllSearchText()
}

IsVirtualDesktopPanelReadyForDirectTyping(*) {
    return IsVirtualDesktopPanelFocused()
        && !IsVirtualDesktopPanelModalOpen()
        && !IsVirtualDesktopPanelSearchOpen()
}

CanToggleVirtualDesktopPanelHotkey(*) {
    global activeGlobalAppSwitcher
    if !IsVirtualDesktopPanelEnabled()
        return false
    ; Alt+Tab 已打开时把 Alt+` 留给全局切换器切换同应用窗口。
    if IsSet(activeGlobalAppSwitcher)
        && IsObject(activeGlobalAppSwitcher)
        && !activeGlobalAppSwitcher.Closed
        return false
    return true
}

RegisterVirtualDesktopPanelHotkeys() {
    global VIRTUAL_DESKTOP_PANEL_HOTKEY
    HotIf CanToggleVirtualDesktopPanelHotkey
    if VIRTUAL_DESKTOP_PANEL_HOTKEY != ""
        Hotkey VIRTUAL_DESKTOP_PANEL_HOTKEY, (*) => ToggleVirtualDesktopPanel()
    HotIf

    ; 虚拟桌面面板打开后直接输入任意字母即可自动进入跨桌面搜索并带入首字符。
    HotIf IsVirtualDesktopPanelReadyForDirectTyping
    Loop 26 {
        lowerCh := Chr(96 + A_Index)
        upperCh := Chr(64 + A_Index)
        Hotkey lowerCh, ((ch, *) => EnterVirtualDesktopPanelSearch(ch)).Bind(lowerCh)
        Hotkey "+" lowerCh, ((ch, *) => EnterVirtualDesktopPanelSearch(ch)).Bind(upperCh)
    }
    HotIf
}

RegisterVirtualDesktopPanelHotkeys()

#HotIf IsVirtualDesktopPanelFocused() && !IsVirtualDesktopPanelModalOpen() && !IsVirtualDesktopPanelSearchOpen()
*Left::MoveVirtualDesktopPanelHorizontal(-1)
*Right::MoveVirtualDesktopPanelHorizontal(1)
!h::MoveVirtualDesktopPanelHorizontal(-1)
!l::MoveVirtualDesktopPanelHorizontal(1)
Tab::MoveVirtualDesktopPanelHorizontal(1)
+Tab::MoveVirtualDesktopPanelHorizontal(-1)
*Up::MoveVirtualDesktopPanelVertical(-1)
*Down::MoveVirtualDesktopPanelVertical(1)
!k::MoveVirtualDesktopPanelVertical(-1)
!j::MoveVirtualDesktopPanelVertical(1)
*Home::MoveVirtualDesktopPanelBoundary(false)
*End::MoveVirtualDesktopPanelBoundary(true)
*1::SelectVirtualDesktopPanelNumber(1)
*2::SelectVirtualDesktopPanelNumber(2)
*3::SelectVirtualDesktopPanelNumber(3)
*4::SelectVirtualDesktopPanelNumber(4)
*5::SelectVirtualDesktopPanelNumber(5)
*6::SelectVirtualDesktopPanelNumber(6)
*7::SelectVirtualDesktopPanelNumber(7)
*8::SelectVirtualDesktopPanelNumber(8)
*9::SelectVirtualDesktopPanelNumber(9)
*Numpad1::SelectVirtualDesktopPanelNumber(1)
*Numpad2::SelectVirtualDesktopPanelNumber(2)
*Numpad3::SelectVirtualDesktopPanelNumber(3)
*Numpad4::SelectVirtualDesktopPanelNumber(4)
*Numpad5::SelectVirtualDesktopPanelNumber(5)
*Numpad6::SelectVirtualDesktopPanelNumber(6)
*Numpad7::SelectVirtualDesktopPanelNumber(7)
*Numpad8::SelectVirtualDesktopPanelNumber(8)
*Numpad9::SelectVirtualDesktopPanelNumber(9)
*Space::ToggleVirtualDesktopPanelAppLayer()
/::EnterVirtualDesktopPanelSearch()
!/::EnterVirtualDesktopPanelSearch()
^f::EnterVirtualDesktopPanelSearch()
!f::EnterVirtualDesktopPanelSearch()
!m::MoveOriginWindowFromVirtualDesktopPanel(false)
!+m::MoveOriginWindowFromVirtualDesktopPanel(true)
!n::CreateDesktopFromVirtualDesktopPanel("n")
=::CreateDesktopFromVirtualDesktopPanel("=")
+::CreateDesktopFromVirtualDesktopPanel("=")
!x::RemoveDesktopFromVirtualDesktopPanel("x")
Delete::RemoveDesktopFromVirtualDesktopPanel("Delete")
!r::RenameDesktopFromVirtualDesktopPanel()
F2::RenameDesktopFromVirtualDesktopPanel()
!p::TogglePinFromVirtualDesktopPanel()
!q::ClosePreviewWindowFromVirtualDesktopPanel()
*Enter::CommitVirtualDesktopPanel()
*NumpadEnter::CommitVirtualDesktopPanel()
*Esc::CancelVirtualDesktopPanel()
#HotIf

#HotIf IsVirtualDesktopPanelFocused() && IsVirtualDesktopPanelSearchOpen()
*Down::MoveVirtualDesktopSearchSelection(1)
*Up::MoveVirtualDesktopSearchSelection(-1)
!j::MoveVirtualDesktopSearchSelection(1)
!k::MoveVirtualDesktopSearchSelection(-1)
!q::CloseVirtualDesktopSearchWindow()
Tab::MoveVirtualDesktopSearchSelection(1)
+Tab::MoveVirtualDesktopSearchSelection(-1)
^n::MoveVirtualDesktopSearchSelection(1)
^p::MoveVirtualDesktopSearchSelection(-1)
^f::SelectAllVirtualDesktopSearch()
!f::SelectAllVirtualDesktopSearch()
*Enter::CommitVirtualDesktopSearchSelection()
*NumpadEnter::CommitVirtualDesktopSearchSelection()
*Esc::CancelVirtualDesktopPanel()
#HotIf
