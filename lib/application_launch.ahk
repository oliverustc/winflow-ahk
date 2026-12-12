#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\diagnostics.ahk

; 从命令中拆出 ShellExecute 所需的目标和参数，保留参数的原始引号。
ParseApplicationCommand(command) {
    command := Trim(command)
    operation := "open"
    if RegExMatch(command, "^\*(\w+)\s+(.+)$", &verb) {
        operation := verb[1]
        command := verb[2]
    }
    if command = ""
        throw ValueError("启动目标不能为空。")
    if SubStr(command, 1, 1) = Chr(34) {
        if !RegExMatch(command, '^"([^"]+)"(?:\s+(.*))?$', &quoted)
            throw ValueError("启动目标的引号不完整。")
        return {Target: quoted[1], Arguments: quoted[2], Operation: operation}
    }
    ; 配置中的裸文件路径可能包含空格，URL 也应作为完整目标传递。
    if FileExist(command) || RegExMatch(command, "i)^[a-z][a-z0-9+.-]*://")
        return {Target: command, Arguments: "", Operation: operation}
    if !RegExMatch(command, "^(\S+)(?:\s+(.*))?$", &parts)
        throw ValueError("无法解析启动命令。")
    return {Target: parts[1], Arguments: parts[2], Operation: operation}
}

; 管理员脚本仍能管理高权限窗口，但普通应用由桌面 Explorer 启动。
; 与 AutoHotkeyUX 的 ShellRun 使用同一个桌面 Shell 对象，不能用新建的
; Shell.Application 直接 ShellExecute，否则可能仍继承管理员权限。
RunAsDesktopUser(command, workingDirectory := A_WorkingDir) {
    if !A_IsAdmin {
        Run command, workingDirectory
        return
    }
    launch := ParseApplicationCommand(command)
    static desktopItem := ComValue(0x13, 0x8) ; VT_UI4 / SWC_DESKTOP
    desktopShell := ComObject("Shell.Application").Windows.Item(desktopItem).Document.Application
    desktopShell.ShellExecute(launch.Target, launch.Arguments, workingDirectory, launch.Operation, 1)
    ; Explorer 不可用时让异常交给调用者，不回退到管理员 Run。
}

RunApplication(command, applicationName, configKey := "") {
    try {
        RunAsDesktopUser command
        return true
    } catch as err {
        WriteDiagnosticLog(
            "application_launch",
            applicationName " | config=" configKey " | " Type(err) ": " err.Message
        )
        hint := configKey = ""
            ? "请检查应用是否仍然安装。"
            : "请检查 config/user_config.local.ahk 中的 `"" configKey "`" 配置。"
        MsgBox(
            applicationName " 启动失败。`n`n"
                . "命令：" command "`n"
                . "原因：" err.Message "`n`n"
                . hint,
            "应用启动失败",
            "Iconx"
        )
        return false
    }
}
