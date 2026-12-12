#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\features\self_check.ahk
#Include %A_ScriptDir%\lib\diagnostics.ahk
#Include %A_ScriptDir%\lib\application_launch.ahk

OpenAutoHotkeyConfig(*) {
    localConfig := A_ScriptDir "\config\user_config.local.ahk"
    configToOpen := FileExist(localConfig)
        ? localConfig
        : A_ScriptDir "\config\user_config.example.ahk"
    RunApplication('*edit "' configToOpen '"', "配置编辑器")
}

OpenAutoHotkeyReadme(*) {
    RunApplication(A_ScriptDir "\README.md", "README")
}

OpenAutoHotkeyUserGuide(*) {
    RunApplication(A_ScriptDir "\docs\USER_GUIDE.md", "使用指南")
}

OpenAutoHotkeyDiagnosticLog(*) {
    logPath := GetDiagnosticLogPath()
    if FileExist(logPath)
        RunApplication(logPath, "诊断日志")
    else
        MsgBox(
            "诊断日志尚未创建。`n`n"
                . "需要时在 config/user_config.local.ahk 中覆盖 "
                . "DIAGNOSTIC_LOGGING_ENABLED 改为 true 并重载脚本。",
            "诊断日志",
            "Iconi"
        )
}

ConfigureAutoHotkeyTrayMenu() {
    A_TrayMenu.Add()
    A_TrayMenu.Add("快捷键速查", ToggleHotkeyCheatsheet)
    A_TrayMenu.Add("运行环境自检", ShowRuntimeSelfCheck)
    A_TrayMenu.Add("打开用户配置", OpenAutoHotkeyConfig)
    A_TrayMenu.Add("打开 README", OpenAutoHotkeyReadme)
    A_TrayMenu.Add("打开使用指南", OpenAutoHotkeyUserGuide)
    A_TrayMenu.Add("打开诊断日志", OpenAutoHotkeyDiagnosticLog)
    A_TrayMenu.Default := "运行环境自检"
}

ConfigureAutoHotkeyTrayMenu()
