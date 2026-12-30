#Requires AutoHotkey v2.0

RegisterConfiguredHotkey(name, callback) {
    global USER_HOTKEYS
    if !USER_HOTKEYS.Has(name)
        return
    hotkeyName := Trim(USER_HOTKEYS[name])
    if hotkeyName != ""
        Hotkey hotkeyName, callback
}

; 将 AHK 热键字符串解析为可比较的归一化签名，支持修饰键乱序与左右侧包含检测。
ParseHotkeySignature(hotkeyStr) {
    raw := Trim(hotkeyStr)
    if raw = ""
        return 0

    if RegExMatch(raw, "^\s*([^&]+?)\s*&\s*(.+?)\s*$", &comboMatch) {
        prefix := StrLower(RegExReplace(Trim(comboMatch[1]), "^[~*$]+"))
        mainKey := StrLower(Trim(comboMatch[2]))
        return {
            IsCombo: true,
            Prefix: prefix,
            MainKey: mainKey,
            Mods: Map()
        }
    }

    mods := Map("Ctrl", "", "Alt", "", "Shift", "", "Win", "")
    idx := 1
    len := StrLen(raw)
    while idx <= len {
        ch := SubStr(raw, idx, 1)
        if ch = "~" || ch = "*" || ch = "$" || ch = "UP" {
            idx += 1
            continue
        }
        side := ""
        if (ch = "<" || ch = ">") && idx < len {
            nextCh := SubStr(raw, idx + 1, 1)
            if nextCh = "^" || nextCh = "!" || nextCh = "+" || nextCh = "#" {
                side := ch = "<" ? "L" : "R"
                ch := nextCh
                idx += 1
            }
        }
        if ch = "^" {
            mods["Ctrl"] := MergeModifierSide(mods["Ctrl"], side)
            idx += 1
        } else if ch = "!" {
            mods["Alt"] := MergeModifierSide(mods["Alt"], side)
            idx += 1
        } else if ch = "+" {
            mods["Shift"] := MergeModifierSide(mods["Shift"], side)
            idx += 1
        } else if ch = "#" {
            mods["Win"] := MergeModifierSide(mods["Win"], side)
            idx += 1
        } else {
            break
        }
    }

    mainKey := StrLower(Trim(SubStr(raw, idx)))
    return {
        IsCombo: false,
        Prefix: "",
        MainKey: mainKey,
        Mods: mods
    }
}

MergeModifierSide(existing, incoming) {
    normalized := incoming = "" ? "ANY" : incoming
    if existing = ""
        return normalized
    if existing = "ANY" || normalized = "ANY"
        return "ANY"
    return existing = normalized ? existing : "ANY"
}

ModifierSidesConflict(sideA, sideB) {
    if sideA = "" && sideB = ""
        return true
    if sideA = "" || sideB = ""
        return false
    return sideA = sideB || sideA = "ANY" || sideB = "ANY"
}

AreHotkeysConflicting(hotkeyA, hotkeyB) {
    sigA := ParseHotkeySignature(hotkeyA)
    sigB := ParseHotkeySignature(hotkeyB)
    if !sigA || !sigB
        return false
    if sigA.IsCombo != sigB.IsCombo
        return false
    if sigA.IsCombo
        return sigA.Prefix = sigB.Prefix && sigA.MainKey = sigB.MainKey
    if sigA.MainKey != sigB.MainKey
        return false

    for modName in ["Ctrl", "Alt", "Shift", "Win"] {
        if !ModifierSidesConflict(sigA.Mods[modName], sigB.Mods[modName])
            return false
    }
    return true
}

; 收集所有参与全局分发的配置热键，供环境自检与速查浮层共享。
CollectAllGlobalHotkeys() {
    global USER_HOTKEYS
    global GLOBAL_APP_SWITCHER_ENABLED, GLOBAL_SWITCHER_FORWARD_HOTKEY, GLOBAL_SWITCHER_BACKWARD_HOTKEY
    global VIRTUAL_DESKTOP_PANEL_ENABLED, VIRTUAL_DESKTOP_PANEL_HOTKEY

    entries := []
    if Type(USER_HOTKEYS) = "Map" {
        for name, hotkeyName in USER_HOTKEYS {
            trimmed := Trim(hotkeyName)
            if trimmed != ""
                entries.Push({Name: name, Hotkey: trimmed})
        }
    }
    if IsSet(GLOBAL_APP_SWITCHER_ENABLED) && GLOBAL_APP_SWITCHER_ENABLED {
        if IsSet(GLOBAL_SWITCHER_FORWARD_HOTKEY) && Trim(GLOBAL_SWITCHER_FORWARD_HOTKEY) != ""
            entries.Push({Name: "global_switcher_forward", Hotkey: Trim(GLOBAL_SWITCHER_FORWARD_HOTKEY)})
        if IsSet(GLOBAL_SWITCHER_BACKWARD_HOTKEY) && Trim(GLOBAL_SWITCHER_BACKWARD_HOTKEY) != ""
            entries.Push({Name: "global_switcher_backward", Hotkey: Trim(GLOBAL_SWITCHER_BACKWARD_HOTKEY)})
    }
    if IsSet(VIRTUAL_DESKTOP_PANEL_ENABLED) && VIRTUAL_DESKTOP_PANEL_ENABLED {
        if IsSet(VIRTUAL_DESKTOP_PANEL_HOTKEY) && Trim(VIRTUAL_DESKTOP_PANEL_HOTKEY) != ""
            entries.Push({Name: "virtual_desktop_panel", Hotkey: Trim(VIRTUAL_DESKTOP_PANEL_HOTKEY)})
    }
    return entries
}

FormatHotkeyKeyName(keyName) {
    static prettyMap := Map(
        "left", "←",
        "right", "→",
        "up", "↑",
        "down", "↓",
        "enter", "Enter",
        "numpadenter", "Enter",
        "tab", "Tab",
        "esc", "Esc",
        "escape", "Esc",
        "space", "Space",
        "capslock", "CapsLock",
        "home", "Home",
        "end", "End",
        "delete", "Delete",
        "sc029", "``",
        "``", "``"
    )
    lower := StrLower(Trim(keyName))
    if prettyMap.Has(lower)
        return prettyMap[lower]
    if StrLen(lower) = 1
        return StrUpper(lower)
    return Trim(keyName)
}

; 将 AHK 热键语法格式化为适合速查浮层展示的可读键帽文本。
FormatHotkeyLabel(hotkeyStr) {
    sig := ParseHotkeySignature(hotkeyStr)
    if !sig
        return ""
    if sig.IsCombo
        return FormatHotkeyKeyName(sig.Prefix) " + " FormatHotkeyKeyName(sig.MainKey)

    parts := []
    if sig.Mods["Win"] != ""
        parts.Push(sig.Mods["Win"] = "L" ? "左 Win" : sig.Mods["Win"] = "R" ? "右 Win" : "Win")
    if sig.Mods["Ctrl"] != ""
        parts.Push(sig.Mods["Ctrl"] = "L" ? "左 Ctrl" : sig.Mods["Ctrl"] = "R" ? "右 Ctrl" : "Ctrl")
    if sig.Mods["Alt"] != ""
        parts.Push(sig.Mods["Alt"] = "L" ? "左 Alt" : sig.Mods["Alt"] = "R" ? "右 Alt" : "Alt")
    if sig.Mods["Shift"] != ""
        parts.Push(sig.Mods["Shift"] = "L" ? "左 Shift" : sig.Mods["Shift"] = "R" ? "右 Shift" : "Shift")
    parts.Push(FormatHotkeyKeyName(sig.MainKey))

    output := ""
    for index, part in parts
        output .= (index > 1 ? " + " : "") part
    return output
}
