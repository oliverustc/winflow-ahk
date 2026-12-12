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

        ; 细腻的 1px 玻璃感描边（COLORREF: 0x00BBGGRR），配合原生圆角与投影。
        borderColor := isDark ? 0x004A4A4A : 0x00D0D0D0
        DllCall(
            "dwmapi\DwmSetWindowAttribute",
            "Ptr", hwnd,
            "Int", 34, ; DWMWA_BORDER_COLOR
            "UInt*", &borderColor,
            "Int", 4
        )
    }
}

IsWindowsTransparencyEnabled() {
    try return RegRead(
        "HKEY_CURRENT_USER\Software\Microsoft\Windows"
            "\CurrentVersion\Themes\Personalize",
        "EnableTransparency",
        1
    ) = 1
    return true
}

GetWindowSwitcherBackColor(theme) {
    ; 系统开启透明效果时用纯黑作为 DWM 玻璃透明键；关闭时使用主题深/浅色底，避免系统回退成不透明灰底。
    return IsWindowsTransparencyEnabled() ? "000000" : theme.Window
}

ApplyAcrylicBlur(hwnd, isDark) {
    ; ACCENT_ENABLE_ACRYLICBLURBEHIND (4) 在无焦点窗口（如 PreviewGui）上也能保持真正实时毛玻璃，
    ; 不会像 DWMWA_SYSTEMBACKDROP_TYPE 那样在失焦时退化成不透明灰底。
    accent := Buffer(16, 0)
    NumPut("Int", 4, accent, 0) ; ACCENT_ENABLE_ACRYLICBLURBEHIND
    NumPut("Int", 2, accent, 4) ; AccentFlags
    ; GradientColor 为 0xAABBGGRR（alpha 不能为 0，否则部分版本会关闭模糊）：
    ; 深色约 9% 轻暗玻璃、浅色约 22% 轻亮玻璃，呈现通透的磨砂玻璃质感。
    gradientColor := isDark ? 0x18181818 : 0x38F3F3F3
    NumPut("UInt", gradientColor, accent, 8)
    NumPut("Int", 0, accent, 12)

    data := Buffer(A_PtrSize = 8 ? 24 : 12, 0)
    NumPut("Int", 19, data, 0) ; WCA_ACCENT_POLICY
    NumPut("Ptr", accent.Ptr, data, A_PtrSize = 8 ? 8 : 4)
    NumPut("UPtr", 16, data, A_PtrSize = 8 ? 16 : 8)

    try DllCall("user32\SetWindowCompositionAttribute", "Ptr", hwnd, "Ptr", data, "Int")
}

; 系统开启“透明效果”时使用真正的实时透明毛玻璃（Acrylic）；
; 若系统关闭了“透明效果”，自动回退为干净的半透明深/浅色面板，而不是不透明死灰。
ApplyWindowSwitcherBackdrop(hwnd, isDark) {
    ApplyWindowTheme(hwnd, isDark)

    if !IsWindowsTransparencyEnabled() {
        try WinSetTransparent(225, "ahk_id " hwnd)
        return
    }

    try {
        margins := Buffer(16, 0)
        NumPut("Int", -1, margins, 0)
        NumPut("Int", -1, margins, 4)
        NumPut("Int", -1, margins, 8)
        NumPut("Int", -1, margins, 12)
        DllCall("dwmapi\DwmExtendFrameIntoClientArea", "Ptr", hwnd, "Ptr", margins, "Int")
        ApplyAcrylicBlur(hwnd, isDark)
    }
}

; 对面板执行极短的平滑淡入，结束后恢复对应材质（Acrylic 或半透明兜底）。
StartWindowFadeIn(hwnd, durationMs := 75, isDark := true) {
    durationMs := Max(0, Round(durationMs))
    transparencyEnabled := IsWindowsTransparencyEnabled()
    targetAlpha := transparencyEnabled ? 255 : 225
    if !hwnd || durationMs = 0 {
        if !transparencyEnabled
            TrySetWindowTransparent(targetAlpha, hwnd)
        return
    }

    try WinSetTransparent(40, "ahk_id " hwnd)
    catch
        return

    startTime := A_TickCount
    tickFn := 0
    tickFn := (*) => (
        !WinExist("ahk_id " hwnd)
            ? SetTimer(tickFn, 0)
            : (
                (elapsed := A_TickCount - startTime) >= durationMs
                    ? (
                        SetTimer(tickFn, 0),
                        FinishWindowFadeIn(hwnd, transparencyEnabled, targetAlpha, isDark)
                    )
                    : TrySetWindowTransparent(
                        Round(40 + (targetAlpha - 40) * (1 - (1 - Min(1, elapsed / durationMs)) ** 3)),
                        hwnd
                    )
            )
    )
    SetTimer(tickFn, 10)
}

FinishWindowFadeIn(hwnd, transparencyEnabled, targetAlpha, isDark) {
    if transparencyEnabled {
        TrySetWindowTransparent("Off", hwnd)
        ApplyAcrylicBlur(hwnd, isDark)
    } else {
        TrySetWindowTransparent(targetAlpha, hwnd)
    }
}

TrySetWindowTransparent(value, hwnd) {
    try WinSetTransparent(value, "ahk_id " hwnd)
}

global SWITCHER_GDIPLUS_TOKEN := 0
global SWITCHER_GDIPLUS_MODULE := 0

EnsureSwitcherGdiPlus() {
    global SWITCHER_GDIPLUS_TOKEN, SWITCHER_GDIPLUS_MODULE
    if SWITCHER_GDIPLUS_TOKEN
        return true

    if !SWITCHER_GDIPLUS_MODULE
        SWITCHER_GDIPLUS_MODULE := DllCall("kernel32\LoadLibraryW", "Str", "gdiplus", "Ptr")
    if !SWITCHER_GDIPLUS_MODULE
        return false

    startupInput := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
    NumPut("UInt", 1, startupInput, 0) ; GdiplusVersion = 1
    token := 0
    if DllCall("gdiplus\GdiplusStartup", "UPtr*", &token, "Ptr", startupInput, "Ptr", 0, "Int") != 0
        return false

    SWITCHER_GDIPLUS_TOKEN := token
    return true
}

ShutdownSwitcherGdiPlus() {
    global SWITCHER_GDIPLUS_TOKEN, SWITCHER_GDIPLUS_MODULE
    if SWITCHER_GDIPLUS_TOKEN {
        try DllCall("gdiplus\GdiplusShutdown", "UPtr", SWITCHER_GDIPLUS_TOKEN)
        SWITCHER_GDIPLUS_TOKEN := 0
    }
    if SWITCHER_GDIPLUS_MODULE {
        try DllCall("kernel32\FreeLibrary", "Ptr", SWITCHER_GDIPLUS_MODULE)
        SWITCHER_GDIPLUS_MODULE := 0
    }
}

CreateFluentOutlineWindow(ownerHwnd) {
    ; WS_EX_NOACTIVATE (0x08000000) | WS_EX_LAYERED (0x00080000) | WS_EX_TRANSPARENT (0x00000020)
    return Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08080020 +Owner" ownerHwnd)
}

PositionFluentOutline(hwnd, x, y, show := true) {
    ; SWP_NOSIZE (0x1) | SWP_NOZORDER (0x4) | SWP_NOACTIVATE (0x10) [| SWP_SHOWWINDOW (0x40)]
    flags := show ? 0x0055 : 0x0015
    try DllCall(
        "user32\SetWindowPos",
        "Ptr", hwnd,
        "Ptr", 0,
        "Int", Round(x),
        "Int", Round(y),
        "Int", 0,
        "Int", 0,
        "UInt", flags
    )
}

; 使用 GDI+ 与每像素透明分层窗口绘制抗锯齿圆角选框，可选极淡半透明填充。
RenderFluentOutline(
    hwnd,
    logicalWidth,
    logicalHeight,
    colorHex,
    thickness := 2.0,
    radius := 12,
    fillAlpha := 0,
    borderAlpha := 0xE6,
    dpiScale := 0
) {
    if !hwnd || !EnsureSwitcherGdiPlus()
        return false

    if dpiScale <= 0 {
        dpi := DllCall("user32\GetDpiForWindow", "Ptr", hwnd, "UInt")
        dpiScale := dpi > 0 ? dpi / 96 : 1
    }

    physW := Max(4, Round(logicalWidth * dpiScale))
    physH := Max(4, Round(logicalHeight * dpiScale))
    rgb := Integer("0x" colorHex) & 0xFFFFFF

    screenDC := 0
    memDC := 0
    dib := 0
    oldBitmap := 0
    graphics := 0
    path := 0
    brush := 0
    pen := 0

    try {
        screenDC := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
        if !screenDC
            return false
        memDC := DllCall("gdi32\CreateCompatibleDC", "Ptr", screenDC, "Ptr")
        if !memDC
            return false

        bmi := Buffer(40, 0)
        NumPut("UInt", 40, bmi, 0)
        NumPut("Int", physW, bmi, 4)
        NumPut("Int", -physH, bmi, 8) ; top-down DIB
        NumPut("UShort", 1, bmi, 12)
        NumPut("UShort", 32, bmi, 14)
        pBits := 0
        dib := DllCall(
            "gdi32\CreateDIBSection",
            "Ptr", memDC,
            "Ptr", bmi,
            "UInt", 0,
            "Ptr*", &pBits,
            "Ptr", 0,
            "UInt", 0,
            "Ptr"
        )
        if !dib
            return false

        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", memDC, "Ptr", dib, "Ptr")
        if DllCall("gdiplus\GdipCreateFromHDC", "Ptr", memDC, "Ptr*", &graphics, "Int") != 0
            return false

        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4) ; SmoothingModeAntiAlias
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4) ; PixelOffsetModeHighQuality

        if DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path, "Int") != 0
            return false

        penWidth := Max(1.5, thickness * dpiScale)
        inset := penWidth / 2 + 0.5
        rectX := inset
        rectY := inset
        rectW := Max(2.0, physW - inset * 2)
        rectH := Max(2.0, physH - inset * 2)
        r := Min(radius * dpiScale, rectW / 2, rectH / 2)
        d := r * 2

        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", rectX, "Float", rectY, "Float", d, "Float", d, "Float", 180.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", rectX + rectW - d, "Float", rectY, "Float", d, "Float", d, "Float", 270.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", rectX + rectW - d, "Float", rectY + rectH - d, "Float", d, "Float", d, "Float", 0.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", rectX, "Float", rectY + rectH - d, "Float", d, "Float", d, "Float", 90.0, "Float", 90.0)
        DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)

        if fillAlpha > 0 {
            fillArgb := ((fillAlpha & 0xFF) << 24) | rgb
            if DllCall("gdiplus\GdipCreateSolidFill", "UInt", fillArgb, "Ptr*", &brush, "Int") = 0
                DllCall("gdiplus\GdipFillPath", "Ptr", graphics, "Ptr", brush, "Ptr", path)
        }

        if borderAlpha > 0 {
            borderArgb := ((borderAlpha & 0xFF) << 24) | rgb
            if DllCall("gdiplus\GdipCreatePen1", "UInt", borderArgb, "Float", penWidth, "Int", 2, "Ptr*", &pen, "Int") = 0
                DllCall("gdiplus\GdipDrawPath", "Ptr", graphics, "Ptr", pen, "Ptr", path)
        }

        sizeBuf := Buffer(8, 0)
        NumPut("Int", physW, sizeBuf, 0)
        NumPut("Int", physH, sizeBuf, 4)
        ptSrc := Buffer(8, 0)
        blend := 0x01FF0000 ; AC_SRC_OVER | SourceConstantAlpha=255 | AC_SRC_ALPHA

        return DllCall(
            "user32\UpdateLayeredWindow",
            "Ptr", hwnd,
            "Ptr", screenDC,
            "Ptr", 0,
            "Ptr", sizeBuf,
            "Ptr", memDC,
            "Ptr", ptSrc,
            "UInt", 0,
            "UInt*", &blend,
            "UInt", 2, ; ULW_ALPHA
            "Int"
        ) != 0
    } finally {
        if pen
            DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if brush
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        if path
            DllCall("gdiplus\GdipDeletePath", "Ptr", path)
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if oldBitmap && memDC
            DllCall("gdi32\SelectObject", "Ptr", memDC, "Ptr", oldBitmap)
        if dib
            DllCall("gdi32\DeleteObject", "Ptr", dib)
        if memDC
            DllCall("gdi32\DeleteDC", "Ptr", memDC)
        if screenDC
            DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screenDC)
    }
}

; 使用 GDI+ 绘制抗锯齿圆头翻页箭头胶囊（返回由调用方负责 DestroyIcon 的 HICON）。
CreateFluentChevronIcon(direction, logicalWidth, logicalHeight, isDark, dpiScale := 1) {
    if !EnsureSwitcherGdiPlus()
        return 0

    physW := Max(8, Round(logicalWidth * dpiScale))
    physH := Max(8, Round(logicalHeight * dpiScale))
    bitmap := 0
    graphics := 0
    pillPath := 0
    pillBrush := 0
    pillBorderPen := 0
    chevronPen := 0
    hIcon := 0

    try {
        ; PixelFormat32bppARGB = 0x26200A
        if DllCall(
            "gdiplus\GdipCreateBitmapFromScan0",
            "Int", physW,
            "Int", physH,
            "Int", 0,
            "Int", 0x26200A,
            "Ptr", 0,
            "Ptr*", &bitmap,
            "Int"
        ) != 0
            return 0

        if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics, "Int") != 0
            return 0

        DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)

        ; 柔和圆角胶囊底块 + 极淡 1px 描边
        if DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &pillPath, "Int") = 0 {
            inset := Max(1.0, 1.0 * dpiScale)
            rx := inset
            ry := inset
            rw := Max(2.0, physW - inset * 2)
            rh := Max(2.0, physH - inset * 2)
            r := Min(8.0 * dpiScale, rw / 2, rh / 2)
            d := r * 2
            DllCall("gdiplus\GdipAddPathArc", "Ptr", pillPath, "Float", rx, "Float", ry, "Float", d, "Float", d, "Float", 180.0, "Float", 90.0)
            DllCall("gdiplus\GdipAddPathArc", "Ptr", pillPath, "Float", rx + rw - d, "Float", ry, "Float", d, "Float", d, "Float", 270.0, "Float", 90.0)
            DllCall("gdiplus\GdipAddPathArc", "Ptr", pillPath, "Float", rx + rw - d, "Float", ry + rh - d, "Float", d, "Float", d, "Float", 0.0, "Float", 90.0)
            DllCall("gdiplus\GdipAddPathArc", "Ptr", pillPath, "Float", rx, "Float", ry + rh - d, "Float", d, "Float", d, "Float", 90.0, "Float", 90.0)
            DllCall("gdiplus\GdipClosePathFigure", "Ptr", pillPath)

            fillArgb := isDark ? 0x1AFFFFFF : 0x14000000
            if DllCall("gdiplus\GdipCreateSolidFill", "UInt", fillArgb, "Ptr*", &pillBrush, "Int") = 0
                DllCall("gdiplus\GdipFillPath", "Ptr", graphics, "Ptr", pillBrush, "Ptr", pillPath)

            borderArgb := isDark ? 0x26FFFFFF : 0x22000000
            if DllCall("gdiplus\GdipCreatePen1", "UInt", borderArgb, "Float", Max(1.0, 1.0 * dpiScale), "Int", 2, "Ptr*", &pillBorderPen, "Int") = 0
                DllCall("gdiplus\GdipDrawPath", "Ptr", graphics, "Ptr", pillBorderPen, "Ptr", pillPath)
        }

        ; 圆头抗锯齿细折线箭头（‹ 或 ›）
        strokeArgb := isDark ? 0xDCEEEEEE : 0xCC222222
        strokeWidth := Max(1.6, 1.8 * dpiScale)
        if DllCall("gdiplus\GdipCreatePen1", "UInt", strokeArgb, "Float", strokeWidth, "Int", 2, "Ptr*", &chevronPen, "Int") = 0 {
            DllCall("gdiplus\GdipSetPenStartCap", "Ptr", chevronPen, "Int", 2) ; LineCapRound
            DllCall("gdiplus\GdipSetPenEndCap", "Ptr", chevronPen, "Int", 2)   ; LineCapRound
            DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", chevronPen, "Int", 2) ; LineJoinRound

            cx := physW / 2.0
            cy := physH / 2.0
            halfW := 3.0 * dpiScale
            halfH := 6.0 * dpiScale
            pts := Buffer(24, 0) ; 3 x PointF (8 bytes each)
            if direction < 0 {
                ; 左箭头 ‹
                NumPut("Float", cx + halfW, pts, 0)
                NumPut("Float", cy - halfH, pts, 4)
                NumPut("Float", cx - halfW, pts, 8)
                NumPut("Float", cy, pts, 12)
                NumPut("Float", cx + halfW, pts, 16)
                NumPut("Float", cy + halfH, pts, 20)
            } else {
                ; 右箭头 ›
                NumPut("Float", cx - halfW, pts, 0)
                NumPut("Float", cy - halfH, pts, 4)
                NumPut("Float", cx + halfW, pts, 8)
                NumPut("Float", cy, pts, 12)
                NumPut("Float", cx - halfW, pts, 16)
                NumPut("Float", cy + halfH, pts, 20)
            }
            DllCall("gdiplus\GdipDrawLines", "Ptr", graphics, "Ptr", chevronPen, "Ptr", pts, "Int", 3)
        }

        DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", bitmap, "Ptr*", &hIcon, "Int")
        return hIcon
    } finally {
        if chevronPen
            DllCall("gdiplus\GdipDeletePen", "Ptr", chevronPen)
        if pillBorderPen
            DllCall("gdiplus\GdipDeletePen", "Ptr", pillBorderPen)
        if pillBrush
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", pillBrush)
        if pillPath
            DllCall("gdiplus\GdipDeletePath", "Ptr", pillPath)
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if bitmap
            DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
    }
}

; 使用 GDI+ 绘制抗锯齿 Fluent 放大镜搜索图标（返回由调用方负责 DestroyIcon 的 HICON）。
CreateFluentSearchIcon(logicalSize, colorHex := "60CDFF", dpiScale := 1) {
    if !EnsureSwitcherGdiPlus()
        return 0

    physSize := Max(12, Round(logicalSize * dpiScale))
    bitmap := 0
    graphics := 0
    pen := 0
    hIcon := 0

    try {
        if DllCall(
            "gdiplus\GdipCreateBitmapFromScan0",
            "Int", physSize,
            "Int", physSize,
            "Int", 0,
            "Int", 0x26200A,
            "Ptr", 0,
            "Ptr*", &bitmap,
            "Int"
        ) != 0
            return 0

        if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics, "Int") != 0
            return 0

        DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)

        rgb := Integer("0x" RegExReplace(colorHex, "^#"))
        argb := (0xEB << 24) | (rgb & 0xFFFFFF)
        strokeWidth := Max(1.6, 1.85 * dpiScale)
        if DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", strokeWidth, "Int", 2, "Ptr*", &pen, "Int") = 0 {
            DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pen, "Int", 2) ; LineCapRound
            DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pen, "Int", 2)   ; LineCapRound

            pad := physSize * 0.14
            diameter := physSize * 0.54
            DllCall("gdiplus\GdipDrawEllipse", "Ptr", graphics, "Ptr", pen, "Float", pad, "Float", pad, "Float", diameter, "Float", diameter)

            cx := pad + diameter / 2.0
            cy := pad + diameter / 2.0
            r := diameter / 2.0
            startX := cx + r * 0.72
            startY := cy + r * 0.72
            endX := physSize - pad * 0.9
            endY := physSize - pad * 0.9
            DllCall("gdiplus\GdipDrawLine", "Ptr", graphics, "Ptr", pen, "Float", startX, "Float", startY, "Float", endX, "Float", endY)
        }

        DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", bitmap, "Ptr*", &hIcon, "Int")
        return hIcon
    } finally {
        if pen
            DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if bitmap
            DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
    }
}

