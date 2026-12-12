#Requires AutoHotkey v2.0

/*
窗口切换器共享搜索模块：
- 支持英文前缀、连续子串、词首缩写与模糊子序列匹配。
- 支持中文汉字转拼音首字母（基于 Windows GBK/GB2312 区位码 + 常用二级字补丁），无需外部词典。
- 支持应用别名配置（SWITCHER_SEARCH_ALIASES）。
- 供全局 Alt+Tab 切换器与 Win+Tab 虚拟桌面面板复用。
*/

SwitcherCharToPinyinInitial(ch) {
    static cache := Map()
    static extra := Map(
        "哔", "b", "哩", "l", "喵", "m", "麒", "q", "麟", "l",
        "睿", "r", "鑫", "x", "炫", "x", "魅", "m", "遨", "a",
        "岚", "l", "茗", "m", "禅", "c", "喆", "z", "皓", "h",
        "琪", "q", "瑜", "y", "瑶", "y", "瑾", "j", "宸", "c",
        "昇", "s", "晟", "s", "昱", "y", "曦", "x", "聆", "l",
        "讯", "x", "腾", "t", "钉", "d", "夸", "k", "酷", "k"
    )
    static boundaries := [
        [0xD4D1, "z"], [0xD1B9, "y"], [0xCEF4, "x"], [0xCDDA, "w"],
        [0xCBFA, "t"], [0xC8F6, "s"], [0xC8BB, "r"], [0xC6DA, "q"],
        [0xC5BE, "p"], [0xC5B6, "o"], [0xC4C3, "n"], [0xC2E8, "m"],
        [0xC0AC, "l"], [0xBFA6, "k"], [0xBBF7, "j"], [0xB9FE, "h"],
        [0xB8C1, "g"], [0xB7A2, "f"], [0xB6EA, "e"], [0xB4EE, "d"],
        [0xB2C1, "c"], [0xB0C5, "b"], [0xB0A1, "a"]
    ]
    static buf := Buffer(4, 0)

    if cache.Has(ch)
        return cache[ch]

    if extra.Has(ch) {
        val := extra[ch]
        cache[ch] := val
        return val
    }

    ordVal := Ord(ch)
    if ordVal < 128 {
        val := (ordVal >= 65 && ordVal <= 90) ? Chr(ordVal + 32) : ch
        cache[ch] := val
        return val
    }

    ; 非中文常用字符直接返回空，避免把标点混入拼音串。
    if ordVal < 0x4E00 || ordVal > 0x9FFF {
        cache[ch] := " "
        return " "
    }

    bytes := DllCall(
        "kernel32\WideCharToMultiByte",
        "UInt", 936,
        "UInt", 0,
        "Str", ch,
        "Int", 1,
        "Ptr", buf.Ptr,
        "Int", 4,
        "Ptr", 0,
        "Ptr", 0,
        "Int"
    )
    val := ""
    if bytes = 2 {
        b1 := NumGet(buf, 0, "UChar")
        b2 := NumGet(buf, 1, "UChar")
        code := (b1 << 8) | b2
        if code >= 0xB0A1 && code <= 0xD7F9 {
            for pair in boundaries {
                if code >= pair[1] {
                    val := pair[2]
                    break
                }
            }
        }
    }
    cache[ch] := val
    return val
}

; 将文本转换为拼音首字母串（保留英文数字，汉字转为拼音首字母）。
SwitcherToPinyinInitials(text) {
    if text = ""
        return ""
    out := ""
    Loop Parse text {
        out .= SwitcherCharToPinyinInitial(A_LoopField)
    }
    return out
}

; 提取英文/拼音词首字母缩写，例如 "Visual Studio Code" -> "vsc"。
SwitcherExtractAcronym(text) {
    if text = ""
        return ""
    out := ""
    prevSep := true
    Loop Parse text {
        ch := A_LoopField
        ordVal := Ord(ch)
        isAlnum := (ordVal >= 48 && ordVal <= 57)
            || (ordVal >= 65 && ordVal <= 90)
            || (ordVal >= 97 && ordVal <= 122)
        if isAlnum {
            if prevSep
                out .= StrLower(ch)
            prevSep := false
        } else if ordVal >= 0x4E00 && ordVal <= 0x9FFF {
            out .= SwitcherCharToPinyinInitial(ch)
            prevSep := true
        } else {
            prevSep := true
        }
    }
    return out
}

SwitcherIsAsciiWord(text) {
    return RegExMatch(text, "^[a-z0-9._-]+$") > 0
}

SwitcherIsSeparatorChar(ch) {
    return ch = " " || ch = "-" || ch = "_" || ch = "/" || ch = "\" || ch = "." || ch = "(" || ch = "[" || ch = ":" || ch = "|"
}

SwitcherFuzzySubsequenceScore(token, haystack) {
    tLen := StrLen(token)
    hLen := StrLen(haystack)
    if tLen = 0 || hLen = 0 || tLen > hLen
        return 0

    ti := 1
    score := 0
    consecutive := 0
    firstPos := 0
    Loop hLen {
        hi := A_Index
        if SubStr(haystack, hi, 1) = SubStr(token, ti, 1) {
            if firstPos = 0
                firstPos := hi
            consecutive += 1
            score += 18 + Min(40, (consecutive - 1) * 14)
            if hi = 1 || SwitcherIsSeparatorChar(SubStr(haystack, hi - 1, 1))
                score += 24
            ti += 1
            if ti > tLen
                break
        } else {
            consecutive := 0
        }
    }
    if ti <= tLen
        return 0
    return 200 + score - Min(120, firstPos)
}

SwitcherScoreTokenAgainstText(token, text, weight := 1.0) {
    if token = "" || text = ""
        return 0

    lowerText := StrLower(text)
    best := 0

    if lowerText = token {
        best := 1200
    } else {
        pos := InStr(lowerText, token)
        if pos = 1 {
            best := 1000
        } else if pos > 1 {
            prevCh := SubStr(lowerText, pos - 1, 1)
            if SwitcherIsSeparatorChar(prevCh)
                best := 860 - Min(150, pos)
            else
                best := 660 - Min(200, pos * 2)
        } else {
            fuzzy := SwitcherFuzzySubsequenceScore(token, lowerText)
            if fuzzy > best
                best := fuzzy
        }
    }

    ; ASCII 关键词额外匹配汉字拼音首字母与英文词首缩写。
    if SwitcherIsAsciiWord(token) {
        pinyin := SwitcherToPinyinInitials(text)
        if pinyin != "" {
            compactPinyin := RegExReplace(pinyin, "[^a-z0-9]+")
            if compactPinyin != "" {
                pPos := InStr(compactPinyin, token)
                if pPos = 1
                    best := Max(best, 920)
                else if pPos > 1
                    best := Max(best, 620 - Min(180, pPos * 2))
                else
                    best := Max(best, SwitcherFuzzySubsequenceScore(token, compactPinyin) - 10)
            }
        }

        acronym := SwitcherExtractAcronym(text)
        if acronym != "" {
            aPos := InStr(acronym, token)
            if aPos = 1
                best := Max(best, 880)
            else if aPos > 1
                best := Max(best, 600 - Min(150, aPos * 2))
        }
    }

    return best > 0 ? Round(best * weight) : 0
}

SwitcherSplitQueryTokens(query) {
    cleaned := Trim(RegExReplace(StrLower(query), "\s+", " "))
    if cleaned = ""
        return []
    return StrSplit(cleaned, " ")
}

SwitcherGetAppAliases(appName, processName := "") {
    global SWITCHER_SEARCH_ALIASES
    if !IsSet(SWITCHER_SEARCH_ALIASES) || !(SWITCHER_SEARCH_ALIASES is Map)
        return ""

    keys := []
    normApp := StrLower(Trim(appName))
    if normApp != ""
        keys.Push(normApp)
    normProc := StrLower(RegExReplace(Trim(processName), "i)\.exe$"))
    if normProc != "" && normProc != normApp
        keys.Push(normProc)

    parts := []
    for key in keys {
        if SWITCHER_SEARCH_ALIASES.Has(key) {
            val := Trim(SWITCHER_SEARCH_ALIASES[key])
            if val != ""
                parts.Push(val)
        }
    }
    if parts.Length = 0
        return ""
    joined := ""
    for part in parts
        joined .= (joined = "" ? "" : " ") part
    return joined
}

SwitcherScoreTokensAgainstFields(tokens, fields) {
    total := 0
    for token in tokens {
        bestForToken := 0
        for field in fields {
            s := SwitcherScoreTokenAgainstText(token, field.Text, field.Weight)
            if s > bestForToken
                bestForToken := s
        }
        if bestForToken <= 0
            return 0
        total += bestForToken
    }
    return total
}

; 按得分降序稳定排序（同分保持原始顺序）。
SwitcherStableSortByScore(scoredItems) {
    n := scoredItems.Length
    if n <= 1
        return scoredItems
    ; 窗口数量通常在几十以内，插入排序天然稳定且常数开销极低。
    Loop n - 1 {
        i := A_Index + 1
        cur := scoredItems[i]
        j := i - 1
        while j >= 1 && scoredItems[j].Score < cur.Score {
            scoredItems[j + 1] := scoredItems[j]
            j -= 1
        }
        scoredItems[j + 1] := cur
    }
    return scoredItems
}

; 过滤 Alt+Tab 全局应用列表，不修改原数组及原 app 对象。
FilterGlobalSwitcherApps(allApps, query) {
    tokens := SwitcherSplitQueryTokens(query)
    if tokens.Length = 0 {
        copy := []
        for app in allApps
            copy.Push(app)
        return copy
    }

    scoredApps := []
    for app in allApps {
        aliases := SwitcherGetAppAliases(app.Name, app.ProcessName)
        appFields := [
            {Text: app.Name, Weight: 1.15},
            {Text: app.ProcessName, Weight: 1.0}
        ]
        if aliases != ""
            appFields.Push({Text: aliases, Weight: 1.12})

        appOnlyScore := SwitcherScoreTokensAgainstFields(tokens, appFields)
        scoredWindows := []
        bestWindowScore := 0

        for win in app.Windows {
            winFields := [
                {Text: app.Name, Weight: 1.15},
                {Text: app.ProcessName, Weight: 1.0},
                {Text: win.Title, Weight: 0.95}
            ]
            if aliases != ""
                winFields.Push({Text: aliases, Weight: 1.12})

            winScore := SwitcherScoreTokensAgainstFields(tokens, winFields)
            if winScore > 0 {
                scoredWindows.Push({Item: win, Score: winScore})
                if winScore > bestWindowScore
                    bestWindowScore := winScore
            }
        }

        if appOnlyScore <= 0 && scoredWindows.Length = 0
            continue

        matchedWindows := []
        if appOnlyScore > 0 && scoredWindows.Length < app.Windows.Length {
            ; 应用名本身已命中（如搜 chrome），保留全部窗口但把标题也高分命中的排前面。
            winScoreMap := Map()
            for entry in scoredWindows
                winScoreMap[entry.Item.Hwnd] := entry.Score
            allScored := []
            for win in app.Windows
                allScored.Push({Item: win, Score: winScoreMap.Has(win.Hwnd) ? winScoreMap[win.Hwnd] : appOnlyScore})
            SwitcherStableSortByScore(allScored)
            for entry in allScored
                matchedWindows.Push(entry.Item)
        } else {
            SwitcherStableSortByScore(scoredWindows)
            for entry in scoredWindows
                matchedWindows.Push(entry.Item)
        }

        appScore := Max(appOnlyScore, bestWindowScore)
        clonedApp := {
            Key: app.Key,
            Name: app.Name,
            ProcessPath: app.ProcessPath,
            ProcessName: app.ProcessName,
            Windows: matchedWindows
        }
        scoredApps.Push({Item: clonedApp, Score: appScore})
    }

    SwitcherStableSortByScore(scoredApps)
    result := []
    for entry in scoredApps
        result.Push(entry.Item)
    return result
}

; 跨所有虚拟桌面搜索窗口（供 Win+Tab 面板方案 A 使用）。
SearchVirtualDesktopItems(snapshot, query) {
    items := []
    if !IsObject(snapshot)
        return items

    ; 1. 先收集当前桌面的窗口，再收集其余桌面，最后收集固定在所有桌面的窗口。
    desktopOrder := []
    if snapshot.CurrentNum >= 1 && snapshot.CurrentNum <= snapshot.Desktops.Length
        desktopOrder.Push(snapshot.CurrentNum)
    for idx, _ in snapshot.Desktops {
        if idx != snapshot.CurrentNum
            desktopOrder.Push(idx)
    }

    for desktopIdx in desktopOrder {
        desktop := snapshot.Desktops[desktopIdx]
        defaultName := "桌面 " desktop.Num
        badge := desktop.Name != "" && desktop.Name != defaultName
            ? "VD " desktop.Num " · " desktop.Name
            : "VD " desktop.Num
        for win in desktop.Windows {
            appName := win.HasOwnProp("AppName") ? win.AppName : RegExReplace(win.ProcessName, "i)\.exe$")
            appKey := win.HasOwnProp("AppKey") ? win.AppKey : StrLower(win.ProcessPath)
            items.Push({
                Window: win,
                AppName: appName,
                AppKey: appKey,
                ProcessName: win.ProcessName,
                ProcessPath: win.ProcessPath,
                DesktopNum: desktop.Num,
                DesktopName: desktop.Name,
                DesktopBadge: badge,
                IsCurrentDesktop: desktop.IsCurrent,
                IsPinned: false
            })
        }
    }

    if snapshot.HasOwnProp("PinnedWindows") {
        for win in snapshot.PinnedWindows {
            appName := win.HasOwnProp("AppName") ? win.AppName : RegExReplace(win.ProcessName, "i)\.exe$")
            appKey := win.HasOwnProp("AppKey") ? win.AppKey : StrLower(win.ProcessPath)
            items.Push({
                Window: win,
                AppName: appName,
                AppKey: appKey,
                ProcessName: win.ProcessName,
                ProcessPath: win.ProcessPath,
                DesktopNum: 0,
                DesktopName: "全部桌面",
                DesktopBadge: "全部桌面",
                IsCurrentDesktop: true,
                IsPinned: true
            })
        }
    }

    tokens := SwitcherSplitQueryTokens(query)
    if tokens.Length = 0
        return items

    scored := []
    for item in items {
        aliases := SwitcherGetAppAliases(item.AppName, item.ProcessName)
        desktopQueryText := item.IsPinned
            ? "全部 固定 pinned"
            : "vd" item.DesktopNum " 桌面" item.DesktopNum " " item.DesktopName
        fields := [
            {Text: item.AppName, Weight: 1.15},
            {Text: item.ProcessName, Weight: 1.0},
            {Text: item.Window.Title, Weight: 1.0},
            {Text: desktopQueryText, Weight: 0.75}
        ]
        if aliases != ""
            fields.Push({Text: aliases, Weight: 1.12})

        score := SwitcherScoreTokensAgainstFields(tokens, fields)
        if score > 0 {
            ; 同等匹配度下略微优先当前桌面的窗口。
            if item.IsCurrentDesktop
                score += 15
            scored.Push({Item: item, Score: score})
        }
    }

    SwitcherStableSortByScore(scored)
    result := []
    for entry in scored
        result.Push(entry.Item)
    return result
}
