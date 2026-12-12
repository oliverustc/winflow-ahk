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

CreateDesktopFromVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.CreateNewDesktop()
    KeyWait "n"
}

RemoveDesktopFromVirtualDesktopPanel() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.RemoveSelectedDesktop()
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

EnterVirtualDesktopPanelSearch() {
    global activeVirtualDesktopPanel
    if IsVirtualDesktopPanelOpen()
        activeVirtualDesktopPanel.EnterSearchMode()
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

RegisterVirtualDesktopPanelHotkeys() {
    global VIRTUAL_DESKTOP_PANEL_HOTKEY
    HotIf IsVirtualDesktopPanelEnabled
    if VIRTUAL_DESKTOP_PANEL_HOTKEY != ""
        Hotkey VIRTUAL_DESKTOP_PANEL_HOTKEY, (*) => ToggleVirtualDesktopPanel()
    HotIf
}

RegisterVirtualDesktopPanelHotkeys()

#HotIf IsVirtualDesktopPanelOpen() && !IsVirtualDesktopPanelModalOpen() && !IsVirtualDesktopPanelSearchOpen()
*Left::MoveVirtualDesktopPanelHorizontal(-1)
*Right::MoveVirtualDesktopPanelHorizontal(1)
*h::MoveVirtualDesktopPanelHorizontal(-1)
*l::MoveVirtualDesktopPanelHorizontal(1)
Tab::MoveVirtualDesktopPanelHorizontal(1)
+Tab::MoveVirtualDesktopPanelHorizontal(-1)
*Up::MoveVirtualDesktopPanelVertical(-1)
*Down::MoveVirtualDesktopPanelVertical(1)
*k::MoveVirtualDesktopPanelVertical(-1)
*j::MoveVirtualDesktopPanelVertical(1)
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
*Space::ToggleVirtualDesktopPanelAppLayer()
*/::EnterVirtualDesktopPanelSearch()
*^f::EnterVirtualDesktopPanelSearch()
m::MoveOriginWindowFromVirtualDesktopPanel(false)
+m::MoveOriginWindowFromVirtualDesktopPanel(true)
n::CreateDesktopFromVirtualDesktopPanel()
=::CreateDesktopFromVirtualDesktopPanel()
+::CreateDesktopFromVirtualDesktopPanel()
x::RemoveDesktopFromVirtualDesktopPanel()
Delete::RemoveDesktopFromVirtualDesktopPanel()
r::RenameDesktopFromVirtualDesktopPanel()
F2::RenameDesktopFromVirtualDesktopPanel()
p::TogglePinFromVirtualDesktopPanel()
q::ClosePreviewWindowFromVirtualDesktopPanel()
*Enter::CommitVirtualDesktopPanel()
*NumpadEnter::CommitVirtualDesktopPanel()
Esc::CancelVirtualDesktopPanel()
#HotIf

#HotIf IsVirtualDesktopPanelSearchOpen()
Down::MoveVirtualDesktopSearchSelection(1)
Up::MoveVirtualDesktopSearchSelection(-1)
Tab::MoveVirtualDesktopSearchSelection(1)
+Tab::MoveVirtualDesktopSearchSelection(-1)
^n::MoveVirtualDesktopSearchSelection(1)
^p::MoveVirtualDesktopSearchSelection(-1)
^f::SelectAllVirtualDesktopSearch()
Enter::CommitVirtualDesktopSearchSelection()
NumpadEnter::CommitVirtualDesktopSearchSelection()
Esc::HandleVirtualDesktopSearchEscape()
#HotIf
