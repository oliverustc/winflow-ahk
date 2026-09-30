#Requires AutoHotkey v2.0

RegisterDwmThumbnail(targetHwnd, sourceHwnd, x, y, width, height) {
    thumbnail := 0
    if DllCall(
        "dwmapi\DwmRegisterThumbnail",
        "Ptr", targetHwnd,
        "Ptr", sourceHwnd,
        "Ptr*", &thumbnail,
        "Int"
    ) != 0 || !thumbnail
        return 0

    if !UpdateDwmThumbnail(thumbnail, targetHwnd, x, y, width, height) {
        UnregisterDwmThumbnail(thumbnail)
        return 0
    }
    return thumbnail
}

; 保留注册关系，只修改目标矩形；坐标仍使用 GUI 逻辑单位。
UpdateDwmThumbnail(thumbnail, targetHwnd, x, y, width, height) {
    dpi := DllCall("user32\GetDpiForWindow", "Ptr", targetHwnd, "UInt")
    dpiScale := dpi > 0 ? dpi / 96 : 1
    destinationX := Round(x * dpiScale)
    destinationY := Round(y * dpiScale)
    destinationWidth := Round(width * dpiScale)
    destinationHeight := Round(height * dpiScale)

    sourceSize := Buffer(8, 0)
    if DllCall(
        "dwmapi\DwmQueryThumbnailSourceSize",
        "Ptr", thumbnail,
        "Ptr", sourceSize,
        "Int"
    ) = 0 {
        sourceWidth := NumGet(sourceSize, 0, "Int")
        sourceHeight := NumGet(sourceSize, 4, "Int")
        if sourceWidth > 0 && sourceHeight > 0 {
            scale := Min(
                destinationWidth / sourceWidth,
                destinationHeight / sourceHeight
            )
            fittedWidth := Max(1, Floor(sourceWidth * scale))
            fittedHeight := Max(1, Floor(sourceHeight * scale))
            destinationX += Floor((destinationWidth - fittedWidth) / 2)
            destinationY += Floor((destinationHeight - fittedHeight) / 2)
            destinationWidth := fittedWidth
            destinationHeight := fittedHeight
        }
    }

    properties := Buffer(48, 0)
    NumPut("UInt", 0x1 | 0x4 | 0x8, properties, 0)
    NumPut("Int", destinationX, properties, 4)
    NumPut("Int", destinationY, properties, 8)
    NumPut("Int", destinationX + destinationWidth, properties, 12)
    NumPut("Int", destinationY + destinationHeight, properties, 16)
    NumPut("UChar", 255, properties, 36)
    NumPut("Int", 1, properties, 40)

    if DllCall(
        "dwmapi\DwmUpdateThumbnailProperties",
        "Ptr", thumbnail,
        "Ptr", properties,
        "Int"
    ) != 0 {
        return false
    }

    return true
}

UnregisterDwmThumbnail(thumbnail) {
    if thumbnail
        try DllCall("dwmapi\DwmUnregisterThumbnail", "Ptr", thumbnail)
}

UnregisterDwmThumbnails(thumbnails) {
    for thumbnail in thumbnails
        UnregisterDwmThumbnail(thumbnail)
}
