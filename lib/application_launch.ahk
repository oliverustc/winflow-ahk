#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\diagnostics.ahk

RunApplication(command, applicationName, configKey := "") {
    try {
        Run command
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
