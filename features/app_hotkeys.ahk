#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\apps.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\features\app_switcher.ahk
#Include %A_ScriptDir%\features\app_toggle.ahk
#Include %A_ScriptDir%\features\explorer.ahk
; 选中文本快捷搜索暂不需要，已默认停用；需要时同步取消下方注册与 config/defaults.ahk 中的注释。
; #Include %A_ScriptDir%\features\selected_text_search.ahk

multiWindowApps := Map(
    "zen", CreateMultiWindowApp("Zen Browser", zen, "-new-window about:blank", "zen"),
    "firefox", CreateMultiWindowApp("Firefox", firefox, "-new-window about:blank", "firefox"),
    "chrome", CreateMultiWindowApp("Chrome", chrome, "--new-window", "chrome"),
    "chromium", CreateMultiWindowApp("Chromium", chromium, "--new-window", "chromium"),
    "edge", CreateMultiWindowApp("Microsoft Edge", edge, "--new-window", "edge"),
    "vscode", CreateMultiWindowApp("Visual Studio Code", vscode, "--new-window", "vscode"),
    "vscodium", CreateMultiWindowApp("VSCodium", vscodium, "--new-window", "vscodium")
)

ShowActiveWindowClass() {
    try {
        MsgBox WinGetClass("A")
    } catch {
        MsgBox "当前没有活动窗口。", "窗口类名", "Iconi"
    }
}

RegisterApplicationHotkeys() {
    global multiWindowApps
    global obsidian, word, ppt, thunderbird, tortoisesvn, zotero, debian, wt, wezterm
    ; global firefox

    RegisterConfiguredHotkey("zen", (*) => ShowAppWindowSwitcher(multiWindowApps["zen"]))
    RegisterConfiguredHotkey("firefox", (*) => ShowAppWindowSwitcher(multiWindowApps["firefox"]))
    RegisterConfiguredHotkey("chrome", (*) => ShowAppWindowSwitcher(multiWindowApps["chrome"]))
    RegisterConfiguredHotkey("chromium", (*) => ShowAppWindowSwitcher(multiWindowApps["chromium"]))
    RegisterConfiguredHotkey("edge", (*) => ShowAppWindowSwitcher(multiWindowApps["edge"]))
    RegisterConfiguredHotkey("vscode", (*) => ShowAppWindowSwitcher(multiWindowApps["vscode"]))
    RegisterConfiguredHotkey("vscodium", (*) => ShowAppWindowSwitcher(multiWindowApps["vscodium"]))
    RegisterConfiguredHotkey("obsidian", (*) => ToggleApp(obsidian, "Obsidian", "obsidian"))
    RegisterConfiguredHotkey("word", (*) => ToggleApp(word, "Word", "word"))
    RegisterConfiguredHotkey("powerpoint", (*) => ToggleApp(ppt, "PowerPoint", "powerpoint"))
    RegisterConfiguredHotkey("thunderbird", (*) => ToggleApp(thunderbird, "Thunderbird", "thunderbird"))
    RegisterConfiguredHotkey("tortoisesvn", (*) => ToggleApp(tortoisesvn, "TortoiseSVN", "tortoisesvn"))
    RegisterConfiguredHotkey("zotero", (*) => ToggleApp(zotero, "Zotero", "zotero"))
    RegisterConfiguredHotkey("debian", (*) => RunApplication(debian, "Debian", "debian"))
    RegisterConfiguredHotkey("show_window_class", (*) => ShowActiveWindowClass())
    RegisterConfiguredHotkey(
        "toggle_terminal",
        (*) => ToggleWindow(
            wt,
            "ahk_class CASCADIA_HOSTING_WINDOW_CLASS",
            "Windows Terminal",
            "terminal"
        )
    )
    RegisterConfiguredHotkey(
        "new_terminal",
        (*) => OpenNewTerminal()
    )
    RegisterConfiguredHotkey(
        "toggle_wezterm",
        (*) => ToggleWindow(
            wezterm,
            "ahk_class org.wezfurlong.wezterm",
            "WezTerm",
            "wezterm"
        )
    )
    RegisterConfiguredHotkey(
        "new_wezterm",
        (*) => OpenNewWezTerm()
    )
    RegisterConfiguredHotkey("close_window", (*) => Send("!{F4}"))

    ; 选中文本快捷搜索暂不需要，已默认停用。
    /*
    HotIf IsSelectedTextSearchAllowed
    RegisterConfiguredHotkey(
        "search_google",
        (*) => OpenSelectedTextSearch(
            "https://www.google.com",
            "https://www.google.com/search?q="
        )
    )
    RegisterConfiguredHotkey(
        "search_github",
        (*) => OpenSelectedTextSearch(
            "https://github.com",
            "https://github.com/search?q=",
            firefox
        )
    )
    RegisterConfiguredHotkey(
        "search_scholar",
        (*) => OpenSelectedTextSearch(
            "https://scholar.google.com.hk",
            "https://scholar.google.com.hk/scholar?q="
        )
    )
    RegisterConfiguredHotkey(
        "search_dblp",
        (*) => OpenSelectedTextSearch(
            "https://dblp.org",
            "https://dblp.org/search?q="
        )
    )
    HotIf
    */

    HotIf IsExplorerOrDesktopActive
    RegisterConfiguredHotkey("explorer_vscode", (*) => OpenVSCodeHere())
    HotIf
}

RegisterApplicationHotkeys()

; 应用窗口选择器的临时键盘层。
#HotIf IsAppWindowSwitcherFocused()
*Left::MoveAppWindowSwitcher(-1)
*Right::MoveAppWindowSwitcher(1)
*h::MoveAppWindowSwitcher(-1)
*l::MoveAppWindowSwitcher(1)
*Up::MoveAppWindowSwitcherVertical(-1)
*Down::MoveAppWindowSwitcherVertical(1)
*k::MoveAppWindowSwitcherVertical(-1)
*j::MoveAppWindowSwitcherVertical(1)
*Home::MoveAppWindowSwitcherBoundary(false)
*End::MoveAppWindowSwitcherBoundary(true)
Tab::MoveAppWindowSwitcher(1)
+Tab::MoveAppWindowSwitcher(-1)
*Enter::ActivateAppWindowSwitcher()
*NumpadEnter::ActivateAppWindowSwitcher()
*q::CloseAppWindowSwitcherWindow()
*n::CreateNewFromAppWindowSwitcher()
*Esc::CloseAppWindowSwitcher()
*1::SelectAppWindowSwitcherNumber(1)
*2::SelectAppWindowSwitcherNumber(2)
*3::SelectAppWindowSwitcherNumber(3)
*4::SelectAppWindowSwitcherNumber(4)
*5::SelectAppWindowSwitcherNumber(5)
*6::SelectAppWindowSwitcherNumber(6)
*7::SelectAppWindowSwitcherNumber(7)
*8::SelectAppWindowSwitcherNumber(8)
*9::SelectAppWindowSwitcherNumber(9)
*Numpad1::SelectAppWindowSwitcherNumber(1)
*Numpad2::SelectAppWindowSwitcherNumber(2)
*Numpad3::SelectAppWindowSwitcherNumber(3)
*Numpad4::SelectAppWindowSwitcherNumber(4)
*Numpad5::SelectAppWindowSwitcherNumber(5)
*Numpad6::SelectAppWindowSwitcherNumber(6)
*Numpad7::SelectAppWindowSwitcherNumber(7)
*Numpad8::SelectAppWindowSwitcherNumber(8)
*Numpad9::SelectAppWindowSwitcherNumber(9)
#HotIf
