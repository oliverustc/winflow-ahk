#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\vd\VD.ah2

AddRuntimeCheckResult(results, status, name, message) {
    results.Push({Status: status, Name: name, Message: message})
}

ResolveSelfCheckLaunchTarget(launchTarget) {
    if !RegExMatch(launchTarget, "i)\.lnk$")
        return launchTarget

    try {
        FileGetShortcut launchTarget, &executablePath
        return executablePath
    }
    return ""
}

CollectRuntimeSelfCheckResults() {
    global USER_APP_PATHS, USER_HOTKEYS, VIRTUAL_DESKTOP_MIN_COUNT

    results := []
    if VerCompare(A_AhkVersion, "2.0") >= 0
        AddRuntimeCheckResult(results, "PASS", "AutoHotkey", "v" A_AhkVersion)
    else
        AddRuntimeCheckResult(results, "FAIL", "AutoHotkey", "需要 v2.0 或更高版本。")

    if SubStr(A_OSVersion, 1, 2) = "10"
        AddRuntimeCheckResult(results, "PASS", "Windows", A_OSVersion)
    else
        AddRuntimeCheckResult(
            results,
            "WARN",
            "Windows",
            A_OSVersion "；本仓库主要面向 Windows 11。"
        )

    vdPath := A_ScriptDir "\vd\VD.ah2"
    if FileExist(vdPath)
        AddRuntimeCheckResult(results, "PASS", "VD 子模块", "VD.ah2 已就绪。")
    else
        AddRuntimeCheckResult(results, "FAIL", "VD 子模块", "缺少 " vdPath)

    if Type(USER_APP_PATHS) = "Map"
        AddRuntimeCheckResult(
            results,
            "PASS",
            "应用配置",
            USER_APP_PATHS.Count " 个路径配置。"
        )
    else
        AddRuntimeCheckResult(results, "FAIL", "应用配置", "USER_APP_PATHS 不是 Map。")

    if Type(USER_HOTKEYS) = "Map"
        AddRuntimeCheckResult(
            results,
            "PASS",
            "热键配置",
            USER_HOTKEYS.Count " 个热键配置。"
        )
    else
        AddRuntimeCheckResult(results, "FAIL", "热键配置", "USER_HOTKEYS 不是 Map。")

    missingApps := []
    shortcutFailures := []
    if Type(USER_APP_PATHS) = "Map" {
        for name, launchTarget in USER_APP_PATHS {
            if !FileExist(launchTarget) {
                missingApps.Push(name)
                continue
            }
            if RegExMatch(launchTarget, "i)\.lnk$") {
                executablePath := ResolveSelfCheckLaunchTarget(launchTarget)
                if executablePath = ""
                    shortcutFailures.Push(name)
            }
        }
    }
    if missingApps.Length = 0
        AddRuntimeCheckResult(results, "PASS", "应用路径", "所有配置路径均存在。")
    else
        AddRuntimeCheckResult(
            results,
            "WARN",
            "应用路径",
            "缺少可选应用：" JoinRuntimeCheckItems(missingApps)
        )

    if shortcutFailures.Length = 0
        AddRuntimeCheckResult(results, "PASS", "快捷方式", "所有 .lnk 均可解析。")
    else
        AddRuntimeCheckResult(
            results,
            "WARN",
            "快捷方式",
            "无法解析：" JoinRuntimeCheckItems(shortcutFailures)
        )

    conflictHotkeys := []
    allGlobalHotkeys := CollectAllGlobalHotkeys()
    Loop allGlobalHotkeys.Length {
        i := A_Index
        j := i + 1
        while j <= allGlobalHotkeys.Length {
            entryA := allGlobalHotkeys[i]
            entryB := allGlobalHotkeys[j]
            if AreHotkeysConflicting(entryA.Hotkey, entryB.Hotkey)
                conflictHotkeys.Push(entryA.Name " (" entryA.Hotkey ") / " entryB.Name " (" entryB.Hotkey ")")
            j += 1
        }
    }
    if conflictHotkeys.Length = 0
        AddRuntimeCheckResult(
            results,
            "PASS",
            "热键冲突",
            "已校验 " allGlobalHotkeys.Length " 条全局热键（含修饰键归一化与左右侧包含检测），无冲突。"
        )
    else
        AddRuntimeCheckResult(
            results,
            "FAIL",
            "热键冲突",
            JoinRuntimeCheckItems(conflictHotkeys)
        )

    try {
        desktopCount := VD.getCount()
        if desktopCount >= VIRTUAL_DESKTOP_MIN_COUNT
            AddRuntimeCheckResult(
                results,
                "PASS",
                "虚拟桌面",
                desktopCount " 个，满足最小数量 " VIRTUAL_DESKTOP_MIN_COUNT "。"
            )
        else
            AddRuntimeCheckResult(
                results,
                "WARN",
                "虚拟桌面",
                desktopCount " 个，少于配置值 " VIRTUAL_DESKTOP_MIN_COUNT "。"
            )
    } catch as err {
        AddRuntimeCheckResult(results, "FAIL", "虚拟桌面", err.Message)
    }

    compositionEnabled := 0
    try {
        result := DllCall(
            "dwmapi\DwmIsCompositionEnabled",
            "Int*", &compositionEnabled,
            "Int"
        )
        if result = 0 && compositionEnabled
            AddRuntimeCheckResult(results, "PASS", "DWM", "桌面合成已启用。")
        else
            AddRuntimeCheckResult(results, "FAIL", "DWM", "桌面合成不可用。")
    } catch as err {
        AddRuntimeCheckResult(results, "FAIL", "DWM", err.Message)
    }

    return results
}

JoinRuntimeCheckItems(items) {
    output := ""
    for index, item in items
        output .= (index > 1 ? "、" : "") item
    return output
}

FormatRuntimeSelfCheckReport(results) {
    counts := Map("PASS", 0, "WARN", 0, "FAIL", 0)
    lines := []
    for result in results {
        counts[result.Status] += 1
        lines.Push("[" result.Status "] " result.Name "：" result.Message)
    }

    report := "运行环境自检`n"
        . "PASS " counts["PASS"] " / WARN " counts["WARN"]
        . " / FAIL " counts["FAIL"] "`n`n"
    for line in lines
        report .= line "`n"
    return RTrim(report, "`n")
}

ShowRuntimeSelfCheck(*) {
    results := CollectRuntimeSelfCheckResults()
    report := FormatRuntimeSelfCheckReport(results)
    hasFailure := false
    for result in results {
        if result.Status = "FAIL" {
            hasFailure := true
            break
        }
    }
    MsgBox report, "AutoHotkey 环境自检", hasFailure ? "Iconx" : "Iconi"
}

NotifyCriticalRuntimeSelfCheckFailures() {
    results := CollectRuntimeSelfCheckResults()
    failures := []
    for result in results {
        if result.Status = "FAIL"
            failures.Push(result.Name)
    }
    if failures.Length > 0
        TrayTip "关键检查失败：" JoinRuntimeCheckItems(failures), "AutoHotkey 环境自检", 3
}

; 延后到脚本完成初始化后执行，只在关键失败时通知一次。
SetTimer NotifyCriticalRuntimeSelfCheckFailures, -800
