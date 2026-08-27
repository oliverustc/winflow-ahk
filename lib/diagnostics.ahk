#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk

SanitizeDiagnosticText(text) {
    sanitized := StrReplace(text, "`r", " ")
    sanitized := StrReplace(sanitized, "`n", " ")
    sanitized := StrReplace(sanitized, A_ScriptDir, "%REPOSITORY%", false)
    userProfile := EnvGet("USERPROFILE")
    if userProfile != ""
        sanitized := StrReplace(sanitized, userProfile, "%USERPROFILE%", false)
    return sanitized
}

WriteDiagnosticLog(category, message) {
    global DIAGNOSTIC_LOGGING_ENABLED, DIAGNOSTIC_LOG_MAX_BYTES
    if !DIAGNOSTIC_LOGGING_ENABLED
        return

    logDirectory := A_ScriptDir "\logs"
    logPath := logDirectory "\diagnostic.log"
    try {
        DirCreate logDirectory
        if FileExist(logPath) && FileGetSize(logPath) >= DIAGNOSTIC_LOG_MAX_BYTES {
            file := FileOpen(logPath, "w", "UTF-8")
            file.Write("[log rotated]`n")
            file.Close()
        }
        line := FormatTime(, "yyyy-MM-dd HH:mm:ss")
            . " [" SanitizeDiagnosticText(category) "] "
            . SanitizeDiagnosticText(message) "`n"
        FileAppend line, logPath, "UTF-8"
    }
}

GetDiagnosticLogPath() {
    return A_ScriptDir "\logs\diagnostic.log"
}
