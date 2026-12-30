#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\lib\switcher_appearance.ahk

global activeHotkeyCheatsheet := 0

; 尝试把前缀相同的多个热键合并为一行（例如 CapsLock + 1 / 2 / 3 / 4），自定义改键破坏前缀时自动逐条展开。
TryBuildGroupedCheatsheetRow(keys, label) {
    global USER_HOTKEYS
    activeHotkeys := []
    for key in keys {
        if USER_HOTKEYS.Has(key) && Trim(USER_HOTKEYS[key]) != ""
            activeHotkeys.Push(Trim(USER_HOTKEYS[key]))
    }
    if activeHotkeys.Length = 0
        return []

    commonPrefix := ""
    suffixes := []
    canMerge := activeHotkeys.Length > 1
    for hotkeyStr in activeHotkeys {
        formatted := FormatHotkeyLabel(hotkeyStr)
        sepPos := InStr(formatted, " + ", , -1)
        if !sepPos {
            canMerge := false
            break
        }
        prefix := SubStr(formatted, 1, sepPos - 1)
        suffix := SubStr(formatted, sepPos + 3)
        if commonPrefix = ""
            commonPrefix := prefix
        else if commonPrefix != prefix {
            canMerge := false
            break
        }
        suffixes.Push(suffix)
    }

    if canMerge {
        joined := ""
        for idx, suffix in suffixes
            joined .= (idx > 1 ? " / " : "") suffix
        return [{Key: commonPrefix " + " joined, Desc: label}]
    }

    rows := []
    for idx, hotkeyStr in activeHotkeys
        rows.Push({Key: FormatHotkeyLabel(hotkeyStr), Desc: label " (" idx ")"})
    return rows
}

PushConfiguredCheatsheetRow(rows, configKey, desc) {
    global USER_HOTKEYS
    if !USER_HOTKEYS.Has(configKey)
        return
    hotkeyStr := Trim(USER_HOTKEYS[configKey])
    if hotkeyStr != ""
        rows.Push({Key: FormatHotkeyLabel(hotkeyStr), Desc: desc})
}

BuildCheatsheetSections() {
    global GLOBAL_APP_SWITCHER_ENABLED, GLOBAL_SWITCHER_FORWARD_HOTKEY, GLOBAL_SWITCHER_BACKWARD_HOTKEY
    global VIRTUAL_DESKTOP_PANEL_ENABLED, VIRTUAL_DESKTOP_PANEL_HOTKEY
    global WALLPAPER_ROTATOR_ENABLED, PRIVACY_CURTAIN_ENABLED, WEZTERM_QUAKE_ENABLED

    coreRows := []
    if GLOBAL_APP_SWITCHER_ENABLED {
        fwd := FormatHotkeyLabel(GLOBAL_SWITCHER_FORWARD_HOTKEY)
        bwd := FormatHotkeyLabel(GLOBAL_SWITCHER_BACKWARD_HOTKEY)
        if fwd != "" && bwd != ""
            coreRows.Push({Key: fwd " / " bwd, Desc: "全局应用切换器（前进 / 后退）"})
        else if fwd != ""
            coreRows.Push({Key: fwd, Desc: "全局应用切换器"})
    }
    if VIRTUAL_DESKTOP_PANEL_ENABLED && Trim(VIRTUAL_DESKTOP_PANEL_HOTKEY) != ""
        coreRows.Push({Key: FormatHotkeyLabel(VIRTUAL_DESKTOP_PANEL_HOTKEY), Desc: "虚拟桌面总览面板 / 跨桌面搜索"})
    PushConfiguredCheatsheetRow(coreRows, "hotkey_cheatsheet", "打开或关闭本快捷键速查")

    vdRows := []
    for row in TryBuildGroupedCheatsheetRow(["vd_go_1", "vd_go_2", "vd_go_3", "vd_go_4"], "切换到桌面 1–4")
        vdRows.Push(row)
    for row in TryBuildGroupedCheatsheetRow(["vd_go_prev", "vd_go_next"], "切换到相邻桌面")
        vdRows.Push(row)
    for row in TryBuildGroupedCheatsheetRow(["vd_move_follow_1", "vd_move_follow_2", "vd_move_follow_3", "vd_move_follow_4"], "移窗到桌面 1–4 并跟随")
        vdRows.Push(row)
    for row in TryBuildGroupedCheatsheetRow(["vd_move_1", "vd_move_2", "vd_move_3", "vd_move_4"], "移窗到桌面 1–4（不跟随）")
        vdRows.Push(row)
    for row in TryBuildGroupedCheatsheetRow(["vd_move_follow_prev", "vd_move_follow_next"], "移窗到相邻桌面并跟随")
        vdRows.Push(row)
    PushConfiguredCheatsheetRow(vdRows, "vd_toggle_pin_window", "固定 / 取消固定窗口到所有桌面")

    windowRows := []
    PushConfiguredCheatsheetRow(windowRows, "toggle_terminal", "启动 / 激活 / 最小化终端")
    PushConfiguredCheatsheetRow(windowRows, "new_terminal", "新建 Windows Terminal（Arke 内按当前目录）")
    PushConfiguredCheatsheetRow(windowRows, "toggle_wezterm", "启动 / 激活 / 最小化 WezTerm")
    PushConfiguredCheatsheetRow(windowRows, "new_wezterm", "新建 WezTerm（Arke 内按当前目录）")
    if WEZTERM_QUAKE_ENABLED
        PushConfiguredCheatsheetRow(windowRows, "wezterm_quake", "WezTerm Quake 下拉终端（失焦自动隐藏）")
    PushConfiguredCheatsheetRow(windowRows, "close_window", "关闭当前活动窗口")
    PushConfiguredCheatsheetRow(windowRows, "explorer_vscode", "在资源管理器当前目录打开 VS Code")
    PushConfiguredCheatsheetRow(windowRows, "show_window_class", "查看当前活动窗口 Class")
    if WALLPAPER_ROTATOR_ENABLED
        PushConfiguredCheatsheetRow(windowRows, "rotate_wallpaper", "随机切换多屏壁纸")
    if PRIVACY_CURTAIN_ENABLED
        PushConfiguredCheatsheetRow(windowRows, "privacy_curtain", "一键模糊防窥时钟幕布")

    appRows := []
    appDefs := [
        ["zen", "Zen Browser（多窗口选择）"],
        ["firefox", "Firefox（多窗口选择）"],
        ["chrome", "Chrome（多窗口选择）"],
        ["chromium", "Chromium（多窗口选择）"],
        ["edge", "Microsoft Edge（多窗口选择）"],
        ["vscode", "VS Code（多窗口选择）"],
        ["vscodium", "VSCodium（多窗口选择）"],
        ["obsidian", "Obsidian（切换 / 最小化）"],
        ["word", "Word（切换 / 最小化）"],
        ["powerpoint", "PowerPoint（切换 / 最小化）"],
        ["thunderbird", "Thunderbird（切换 / 最小化）"],
        ["tortoisesvn", "TortoiseSVN（切换 / 最小化）"],
        ["zotero", "Zotero（切换 / 最小化）"],
        ["debian", "启动 Debian WSL"]
    ]
    for item in appDefs
        PushConfiguredCheatsheetRow(appRows, item[1], item[2])

    panelRows := [
        {Key: "← → ↑ ↓ / H J K L", Desc: "选择项（桌面面板用 Alt + H/J/K/L）"},
        {Key: "Home / End", Desc: "跳转到首项 / 末项"},
        {Key: "1–9（含小键盘）", Desc: "直达对应编号窗口或桌面"},
        {Key: "/  或  Ctrl+F / Alt+F", Desc: "进入搜索（桌面面板可直接打字）"},
        {Key: "Q  或  Alt + Q", Desc: "关闭当前高亮窗口并原地刷新"},
        {Key: "Space", Desc: "固定切换器 / 切换桌面与应用层"},
        {Key: "Enter", Desc: "激活当前选中项"},
        {Key: "Esc", Desc: "一键关闭当前面板并返回原窗口"}
    ]

    vdPanelRows := [
        {Key: "Alt + M / Shift + M", Desc: "移动原窗口到选中桌面（含跟随）"},
        {Key: "Alt + N  或  = / +", Desc: "新建虚拟桌面"},
        {Key: "Alt + X  或  Delete", Desc: "删除当前选中虚拟桌面"},
        {Key: "Alt + R  或  F2", Desc: "重命名当前选中虚拟桌面"},
        {Key: "Alt + P", Desc: "固定 / 取消固定原窗口到所有桌面"}
    ]

    col1 := []
    if coreRows.Length > 0
        col1.Push({Title: "核心切换与浮层", Rows: coreRows})
    if vdRows.Length > 0
        col1.Push({Title: "虚拟桌面直达", Rows: vdRows})
    if windowRows.Length > 0
        col1.Push({Title: "终端、窗口与资源管理器", Rows: windowRows})

    col2 := []
    if appRows.Length > 0
        col2.Push({Title: "应用直达与多窗口切换", Rows: appRows})

    col3 := [
        {Title: "浮层面板内通用操作", Rows: panelRows},
        {Title: "虚拟桌面面板内管理", Rows: vdPanelRows}
    ]

    return [col1, col2, col3]
}

class HotkeyCheatsheet {
    __New(originHwnd := 0) {
        this.OriginHwnd := originHwnd
        this.Closed := false
        this.Theme := GetWindowSwitcherTheme()
        this.FocusWatcher := ObjBindMethod(this, "CloseWhenFocusLost")
        this.FocusCheckReadyAt := 0

        columns := BuildCheatsheetSections()
        totalGlobal := CollectAllGlobalHotkeys().Length

        this.MarginX := 32
        this.MarginY := 24
        this.ColumnGap := 20
        this.CardPadX := 18
        this.SectionPadY := 14
        this.SectionHeaderHeight := 32
        this.SectionGap := 14
        this.RowHeight := 30
        this.KeyHeight := 23
        this.KeyGap := 14

        colCount := columns.Length
        dpi := 96
        try dpi := DllCall("user32\GetDpiForSystem", "UInt")
        scale := dpi > 0 ? dpi / 96 : 1
        maxLogicalWidth := Floor((A_ScreenWidth / scale) - 64)
        desiredColWidth := 428
        availablePerCol := Floor((maxLogicalWidth - this.MarginX * 2 - this.ColumnGap * (colCount - 1)) / colCount)
        this.ColumnWidth := Max(340, Min(desiredColWidth, availablePerCol))
        this.KeyWidth := Min(190, Max(156, Floor(this.ColumnWidth * 0.45)))
        this.WindowWidth := this.MarginX * 2 + this.ColumnWidth * colCount + this.ColumnGap * (colCount - 1)

        bodyHeight := 0
        for colSections in columns
            bodyHeight := Max(bodyHeight, this.MeasureColumnHeight(colSections))

        headerY := this.MarginY
        bodyY := headerY + 64
        footerY := bodyY + bodyHeight + 16
        this.WindowHeight := footerY + 38

        this.Window := Gui(
            "+AlwaysOnTop -Caption +ToolWindow",
            "AutoHotkey · 快捷键速查"
        )
        this.Window.BackColor := GetWindowSwitcherBackColor(this.Theme)
        this.Window.MarginX := 0
        this.Window.MarginY := 0
        this.Window.OnEvent("Close", ObjBindMethod(this, "Close", true))
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Close", true))

        this.Window.SetFont("s18 Bold c" this.Theme.Header, "Segoe UI Variable Display")
        this.Window.AddText("x" this.MarginX " y" headerY " w460 h34 0x200 BackgroundTrans", "快捷键速查")

        this.Window.SetFont("s10 Norm c" this.Theme.Secondary, "Segoe UI Variable Text")
        this.Window.AddText(
            "x" this.MarginX " y" (headerY + 36) " w760 h22 0x200 BackgroundTrans",
            "当前已启用 " totalGlobal " 条全局热键  ·  实时读取 config/defaults.ahk 与 user_config.local.ahk"
        )

        closeBtnWidth := 92
        closeBtnX := this.WindowWidth - this.MarginX - closeBtnWidth
        this.Window.SetFont("s9.5 Bold c" this.Theme.IndexText, "Segoe UI Variable Text")
        closeBtn := this.Window.AddText(
            "x" closeBtnX " y" (headerY + 10) " w" closeBtnWidth " h32 Center 0x200 Background" this.Theme.Index,
            "Esc 关闭"
        )
        SetRoundedControl(closeBtn.Hwnd, 8)
        closeBtn.OnEvent("Click", ObjBindMethod(this, "Close", true))

        for colIdx, colSections in columns {
            colX := this.MarginX + (colIdx - 1) * (this.ColumnWidth + this.ColumnGap)
            this.RenderColumn(colSections, colX, bodyY)
        }

        this.Window.SetFont("s9 Norm c" this.Theme.Hint, "Segoe UI Variable Text")
        this.Window.AddText(
            "x" this.MarginX " y" footerY " w" (this.WindowWidth - this.MarginX * 2) " h24 Center 0x200 BackgroundTrans",
            "按 Esc / Q / 再次按速查热键或点击空白处关闭   ·   自定义键位请编辑 config/user_config.local.ahk"
        )
    }

    MeasureSectionHeight(section) {
        return this.SectionPadY * 2 + this.SectionHeaderHeight + section.Rows.Length * this.RowHeight
    }

    MeasureColumnHeight(sections) {
        total := 0
        for idx, section in sections {
            if idx > 1
                total += this.SectionGap
            total += this.MeasureSectionHeight(section)
        }
        return total
    }

    RenderColumn(sections, colX, startY) {
        y := startY
        for section in sections {
            cardHeight := this.MeasureSectionHeight(section)
            cardBg := this.Window.AddText(
                "x" colX " y" y " w" this.ColumnWidth " h" cardHeight " Background" this.Theme.Footer
            )
            SetRoundedControl(cardBg.Hwnd, 12)

            this.Window.SetFont("s11 Bold c" this.Theme.Accent, "Segoe UI Variable Text")
            this.Window.AddText(
                "x" (colX + this.CardPadX) " y" (y + this.SectionPadY) " w" (this.ColumnWidth - this.CardPadX * 2) " h24 0x200 Background" this.Theme.Footer,
                section.Title
            )

            rowY := y + this.SectionPadY + this.SectionHeaderHeight
            keyX := colX + this.CardPadX
            descX := keyX + this.KeyWidth + this.KeyGap
            descW := this.ColumnWidth - this.CardPadX * 2 - this.KeyWidth - this.KeyGap
            keyOffsetY := Floor((this.RowHeight - this.KeyHeight) / 2)
            for row in section.Rows {
                this.Window.SetFont("s9 Bold c" this.Theme.IndexText, "Segoe UI Variable Text")
                keyPill := this.Window.AddText(
                    "x" keyX " y" (rowY + keyOffsetY) " w" this.KeyWidth " h" this.KeyHeight " Center 0x200 Background" this.Theme.Index,
                    row.Key
                )
                SetRoundedControl(keyPill.Hwnd, 6)

                this.Window.SetFont("s9.5 Norm c" this.Theme.Title, "Segoe UI Variable Text")
                this.Window.AddText(
                    "x" descX " y" rowY " w" descW " h" this.RowHeight " 0x200 0x4000 Background" this.Theme.Footer,
                    row.Desc
                )
                rowY += this.RowHeight
            }
            y += cardHeight + this.SectionGap
        }
    }

    Show() {
        global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
        this.Window.Show("w" this.WindowWidth " h" this.WindowHeight " Center")
        ApplyWindowSwitcherBackdrop(this.Window.Hwnd, this.Theme.IsDark)
        StartWindowFadeIn(this.Window.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
        WinRedraw "ahk_id " this.Window.Hwnd
        this.FocusCheckReadyAt := A_TickCount + 250
        SetTimer this.FocusWatcher, 100
    }

    CloseWhenFocusLost() {
        if this.Closed {
            if this.FocusWatcher
                SetTimer this.FocusWatcher, 0
            return
        }
        if A_TickCount < this.FocusCheckReadyAt
            return
        if IsObject(this.Window) && WinExist("A") != this.Window.Hwnd
            this.Close(false)
    }

    Close(restoreFocus := true, *) {
        global activeHotkeyCheatsheet
        if this.Closed
            return
        this.Closed := true
        if this.FocusWatcher {
            SetTimer this.FocusWatcher, 0
            this.FocusWatcher := 0
        }
        origin := this.OriginHwnd
        if IsObject(activeHotkeyCheatsheet) && activeHotkeyCheatsheet = this
            activeHotkeyCheatsheet := 0
        if IsObject(this.Window)
            try this.Window.Destroy()
        this.Window := 0
        if restoreFocus && origin && WinExist("ahk_id " origin)
            try WinActivate "ahk_id " origin
    }
}

IsHotkeyCheatsheetOpen() {
    global activeHotkeyCheatsheet
    return IsObject(activeHotkeyCheatsheet) && !activeHotkeyCheatsheet.Closed
}

CloseHotkeyCheatsheetIfOpen(restoreFocus := true) {
    global activeHotkeyCheatsheet
    if IsHotkeyCheatsheetOpen()
        activeHotkeyCheatsheet.Close(restoreFocus)
}

ToggleHotkeyCheatsheet(*) {
    global activeHotkeyCheatsheet
    global activeGlobalAppSwitcher, activeAppWindowSwitcher, activeVirtualDesktopPanel

    if IsHotkeyCheatsheetOpen() {
        activeHotkeyCheatsheet.Close()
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
    if IsSet(activeVirtualDesktopPanel)
        && IsObject(activeVirtualDesktopPanel)
        && !activeVirtualDesktopPanel.Closed
        activeVirtualDesktopPanel.Close()

    originHwnd := WinExist("A")
    activeHotkeyCheatsheet := HotkeyCheatsheet(originHwnd)
    activeHotkeyCheatsheet.Show()
}

RegisterConfiguredHotkey("hotkey_cheatsheet", (*) => ToggleHotkeyCheatsheet())

#HotIf IsHotkeyCheatsheetOpen()
*Esc::CloseHotkeyCheatsheetIfOpen()
*q::CloseHotkeyCheatsheetIfOpen()
#HotIf
