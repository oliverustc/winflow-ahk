#Requires AutoHotkey v2.0

GetWindowSwitcherTheme() {
    isLight := false
    try isLight := RegRead(
        "HKEY_CURRENT_USER\Software\Microsoft\Windows"
            "\CurrentVersion\Themes\Personalize",
        "SystemUsesLightTheme",
        0
    ) = 1

    accentColor := isLight ? "0067C0" : "60CDFF"
    try {
        colorizationColor := 0
        opaqueBlend := 0
        if DllCall(
            "dwmapi\DwmGetColorizationColor",
            "UInt*", &colorizationColor,
            "Int*", &opaqueBlend,
            "Int"
        ) = 0
            accentColor := Format("{:06X}", colorizationColor & 0xFFFFFF)
    }

    if isLight {
        return {
            IsDark: false,
            Window: "F3F3F3",
            Header: "1F1F1F",
            Secondary: "606060",
            Hint: "707070",
            Preview: "E8E8E8",
            PlaceholderText: "707070",
            Footer: "FFFFFF",
            SelectedFooter: "F7F7F7",
            Border: "C8C8C8",
            Accent: accentColor,
            Index: "F0F0F0",
            IndexText: "404040",
            Title: "202020",
            Meta: "666666"
        }
    }

    return {
        IsDark: true,
        Window: "161616",
        Header: "F5F5F5",
        Secondary: "A0A0A0",
        Hint: "909090",
        Preview: "181818",
        PlaceholderText: "808080",
        Footer: "202020",
        SelectedFooter: "262626",
        Border: "484848",
        Accent: accentColor,
        Index: "2C2C2C",
        IndexText: "E5E5E5",
        Title: "F5F5F5",
        Meta: "A0A0A0"
    }
}

SetRoundedControl(controlHwnd, radius := 10) {
    rect := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", controlHwnd, "Ptr", rect)
        return

    width := NumGet(rect, 8, "Int")
    height := NumGet(rect, 12, "Int")
    dpi := DllCall("user32\GetDpiForWindow", "Ptr", controlHwnd, "UInt")
    scaledRadius := Max(2, Round(radius * (dpi > 0 ? dpi / 96 : 1)))
    region := DllCall(
        "gdi32\CreateRoundRectRgn",
        "Int", 0,
        "Int", 0,
        "Int", width + 1,
        "Int", height + 1,
        "Int", scaledRadius * 2,
        "Int", scaledRadius * 2,
        "Ptr"
    )
    if !region
        return

    ; SetWindowRgn 成功后由系统接管 region；失败时由这里释放。
    if !DllCall(
        "user32\SetWindowRgn",
        "Ptr", controlHwnd,
        "Ptr", region,
        "Int", true
    )
        DllCall("gdi32\DeleteObject", "Ptr", region)
}

SetRoundedWindowBorder(hwnd, thickness := 4, radius := 10) {
    rect := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", hwnd, "Ptr", rect)
        return false

    width := NumGet(rect, 8, "Int")
    height := NumGet(rect, 12, "Int")
    dpi := DllCall("user32\GetDpiForWindow", "Ptr", hwnd, "UInt")
    scale := dpi > 0 ? dpi / 96 : 1
    edge := Max(1, Round(thickness * scale))
    curve := Max(edge + 2, Round(radius * scale))

    outer := DllCall(
        "gdi32\CreateRoundRectRgn",
        "Int", 0, "Int", 0,
        "Int", width + 1, "Int", height + 1,
        "Int", curve * 2, "Int", curve * 2,
        "Ptr"
    )
    innerCurve := Max(2, curve - edge)
    inner := DllCall(
        "gdi32\CreateRoundRectRgn",
        "Int", edge, "Int", edge,
        "Int", width - edge + 1, "Int", height - edge + 1,
        "Int", innerCurve * 2, "Int", innerCurve * 2,
        "Ptr"
    )
    frame := DllCall(
        "gdi32\CreateRectRgn",
        "Int", 0, "Int", 0, "Int", 0, "Int", 0,
        "Ptr"
    )
    if !outer || !inner || !frame {
        if outer
            DllCall("gdi32\DeleteObject", "Ptr", outer)
        if inner
            DllCall("gdi32\DeleteObject", "Ptr", inner)
        if frame
            DllCall("gdi32\DeleteObject", "Ptr", frame)
        return false
    }

    result := DllCall(
        "gdi32\CombineRgn",
        "Ptr", frame,
        "Ptr", outer,
        "Ptr", inner,
        "Int", 4 ; RGN_DIFF
    )
    DllCall("gdi32\DeleteObject", "Ptr", outer)
    DllCall("gdi32\DeleteObject", "Ptr", inner)
    if result = 0 {
        DllCall("gdi32\DeleteObject", "Ptr", frame)
        return false
    }

    if !DllCall("user32\SetWindowRgn", "Ptr", hwnd, "Ptr", frame, "Int", true) {
        DllCall("gdi32\DeleteObject", "Ptr", frame)
        return false
    }
    return true
}

ApplyWindowTheme(hwnd, isDark) {
    try {
        useDarkMode := isDark ? 1 : 0
        DllCall(
            "dwmapi\DwmSetWindowAttribute",
            "Ptr", hwnd,
            "Int", 20, ; DWMWA_USE_IMMERSIVE_DARK_MODE
            "Int*", &useDarkMode,
            "Int", 4
        )

        cornerPreference := 2
        DllCall(
            "dwmapi\DwmSetWindowAttribute",
            "Ptr", hwnd,
            "Int", 33, ; DWMWA_WINDOW_CORNER_PREFERENCE
            "Int*", &cornerPreference,
            "Int", 4
        )

    }
}

; 使用 Windows 11 的 transient backdrop，得到接近原生 Alt+Tab 的背景材质。
ApplyWindowSwitcherBackdrop(hwnd, isDark) {
    ApplyWindowTheme(hwnd, isDark)

    try {
        useHostBackdrop := 1
        DllCall(
            "dwmapi\DwmSetWindowAttribute",
            "Ptr", hwnd,
            "Int", 16, ; DWMWA_USE_HOSTBACKDROPBRUSH
            "Int*", &useHostBackdrop,
            "Int", 4
        )

        backdropType := 3 ; DWMSBT_TRANSIENTWINDOW
        DllCall(
            "dwmapi\DwmSetWindowAttribute",
            "Ptr", hwnd,
            "Int", 38, ; DWMWA_SYSTEMBACKDROP_TYPE
            "Int*", &backdropType,
            "Int", 4
        )
    }
}

ApplyDarkControlTheme(controlHwnd) {
    try DllCall(
        "uxtheme\SetWindowTheme",
        "Ptr", controlHwnd,
        "Str", "DarkMode_Explorer",
        "Ptr", 0
    )
}

