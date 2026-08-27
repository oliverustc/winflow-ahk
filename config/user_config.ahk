#Requires AutoHotkey v2.0

/*
配置加载入口。

公开默认值和配置 schema 位于 defaults.ahk。
个人路径、快捷键和选项写入 user_config.local.ahk；该文件已被 Git 忽略。
首次使用可运行 scripts/initialize.ps1，或复制 user_config.example.ahk。
*/

#Include %A_ScriptDir%\config\defaults.ahk
#Include *i %A_ScriptDir%\config\user_config.local.ahk
