[CmdletBinding()]
param(
    [ValidateSet('Static', 'Full')]
    [string]$Mode = 'Static',
    [string]$OutputPath,
    [string]$AutoHotkeyPath
)

$ErrorActionPreference = 'Stop'
$script:Results = [System.Collections.Generic.List[object]]::new()
$script:UnexpectedFailure = $false

function Add-CheckResult {
    param(
        [ValidateSet('PASS', 'WARN', 'FAIL', 'SKIP')]
        [string]$Status,
        [string]$Name,
        [string]$Message
    )

    $item = [pscustomobject]@{
        Status = $Status
        Name = $Name
        Message = $Message
    }
    $script:Results.Add($item)

    $color = switch ($Status) {
        'PASS' { 'Green' }
        'WARN' { 'Yellow' }
        'FAIL' { 'Red' }
        default { 'DarkYellow' }
    }
    Write-Host ('[{0}] {1}: {2}' -f $Status, $Name, $Message) -ForegroundColor $color
}

function Get-MapBlock {
    param([string]$Text, [string]$VariableName)

    $pattern = '(?ms)global\s+' + [regex]::Escape($VariableName) + '\s*:=\s*Map\((.*?)^\s*\)'
    $match = [regex]::Match($Text, $pattern)
    if (-not $match.Success) {
        throw "Cannot parse $VariableName. Keep the Map in the documented multiline format."
    }
    return $match.Groups[1].Value
}

function Get-LiteralMap {
    param([string]$Block, [string]$MapName)

    $map = [ordered]@{}
    $matches = [regex]::Matches($Block, '(?m)^\s*"([^"]+)"\s*,\s*"([^"]*)"\s*,?\s*$')
    foreach ($match in $matches) {
        $key = $match.Groups[1].Value
        if ($map.Contains($key)) {
            throw "Duplicate key '$key' in $MapName."
        }
        $map[$key] = $match.Groups[2].Value
    }
    if ($map.Count -eq 0) {
        throw "No literal entries found in $MapName."
    }
    return $map
}

function Get-ExpressionMap {
    param([string]$Block, [string]$MapName)

    $map = [ordered]@{}
    $matches = [regex]::Matches($Block, '(?m)^\s*"([^"]+)"\s*,\s*(.+?)\s*,?\s*$')
    foreach ($match in $matches) {
        $key = $match.Groups[1].Value
        if ($map.Contains($key)) {
            throw "Duplicate key '$key' in $MapName."
        }
        $map[$key] = $match.Groups[2].Value.Trim()
    }
    if ($map.Count -eq 0) {
        throw "No entries found in $MapName."
    }
    return $map
}

function Resolve-AhkPathExpression {
    param([string]$Expression)

    $known = @{
        'A_Programs' = [Environment]::GetFolderPath('Programs')
        'A_ProgramsCommon' = [Environment]::GetFolderPath('CommonPrograms')
    }

    $parts = [regex]::Matches($Expression, 'EnvGet\("([A-Za-z0-9_]+)"\)|\b(A_ProgramsCommon|A_Programs)\b|"([^"]*)"')
    if ($parts.Count -eq 0) {
        return $null
    }

    $resolved = ''
    foreach ($part in $parts) {
        if ($part.Groups[1].Success) {
            $resolved += [Environment]::GetEnvironmentVariable($part.Groups[1].Value)
        } elseif ($part.Groups[2].Success) {
            $resolved += $known[$part.Groups[2].Value]
        } else {
            $resolved += $part.Groups[3].Value
        }
    }
    return $resolved
}

function Merge-HotkeyModifierSide {
    param([string]$Existing, [string]$Incoming)
    $normalized = if ($Incoming -eq '') { 'ANY' } else { $Incoming }
    if ($Existing -eq '') { return $normalized }
    if ($Existing -eq 'ANY' -or $normalized -eq 'ANY') { return 'ANY' }
    if ($Existing -eq $normalized) { return $Existing }
    return 'ANY'
}

function Parse-HotkeySignature {
    param([string]$HotkeyStr)
    $raw = $HotkeyStr.Trim()
    if ($raw -eq '') { return $null }

    if ($raw -match '^\s*([^&]+?)\s*&\s*(.+?)\s*$') {
        $prefix = ([regex]::Replace($Matches[1].Trim(), '^[~*$]+', '')).ToLowerInvariant()
        $mainKey = $Matches[2].Trim().ToLowerInvariant()
        return [pscustomobject]@{
            IsCombo = $true
            Prefix = $prefix
            MainKey = $mainKey
            Mods = @{}
        }
    }

    $mods = @{ Ctrl = ''; Alt = ''; Shift = ''; Win = '' }
    $idx = 0
    $len = $raw.Length
    while ($idx -lt $len) {
        $ch = $raw.Substring($idx, 1)
        if ($ch -eq '~' -or $ch -eq '*' -or $ch -eq '$') {
            $idx++
            continue
        }
        $side = ''
        if (($ch -eq '<' -or $ch -eq '>') -and ($idx + 1 -lt $len)) {
            $nextCh = $raw.Substring($idx + 1, 1)
            if ($nextCh -eq '^' -or $nextCh -eq '!' -or $nextCh -eq '+' -or $nextCh -eq '#') {
                $side = if ($ch -eq '<') { 'L' } else { 'R' }
                $ch = $nextCh
                $idx++
            }
        }
        if ($ch -eq '^') {
            $mods['Ctrl'] = Merge-HotkeyModifierSide $mods['Ctrl'] $side
            $idx++
        } elseif ($ch -eq '!') {
            $mods['Alt'] = Merge-HotkeyModifierSide $mods['Alt'] $side
            $idx++
        } elseif ($ch -eq '+') {
            $mods['Shift'] = Merge-HotkeyModifierSide $mods['Shift'] $side
            $idx++
        } elseif ($ch -eq '#') {
            $mods['Win'] = Merge-HotkeyModifierSide $mods['Win'] $side
            $idx++
        } else {
            break
        }
    }

    $mainKey = $raw.Substring($idx).Trim().ToLowerInvariant()
    return [pscustomobject]@{
        IsCombo = $false
        Prefix = ''
        MainKey = $mainKey
        Mods = $mods
    }
}

function Test-HotkeyConflict {
    param([string]$HotkeyA, [string]$HotkeyB)
    $sigA = Parse-HotkeySignature $HotkeyA
    $sigB = Parse-HotkeySignature $HotkeyB
    if ($null -eq $sigA -or $null -eq $sigB) { return $false }
    if ($sigA.IsCombo -ne $sigB.IsCombo) { return $false }
    if ($sigA.IsCombo) {
        return ($sigA.Prefix -eq $sigB.Prefix) -and ($sigA.MainKey -eq $sigB.MainKey)
    }
    if ($sigA.MainKey -ne $sigB.MainKey) { return $false }
    foreach ($modName in @('Ctrl', 'Alt', 'Shift', 'Win')) {
        $a = $sigA.Mods[$modName]
        $b = $sigB.Mods[$modName]
        if ($a -eq '' -and $b -eq '') { continue }
        if ($a -eq '' -or $b -eq '') { return $false }
        if ($a -ne $b -and $a -ne 'ANY' -and $b -ne 'ANY') { return $false }
    }
    return $true
}

function Invoke-Git {
    param([string[]]$Arguments, [string]$WorkingDirectory = $script:RepoRoot)

    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & git -C $WorkingDirectory @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Output = @($output) }
}

try {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    Set-Location $script:RepoRoot
    Write-Host "Repository: $script:RepoRoot"
    Write-Host "Mode: $Mode"

    $requiredFiles = @(
        'main.ahk',
        'config/user_config.ahk',
        'config/defaults.ahk',
        'config/user_config.example.ahk',
        'features/app_hotkeys.ahk',
        'features/virtual_desktop_hotkeys.ahk',
        'features/virtual_desktop_panel.ahk',
        'features/virtual_desktop_controller.ahk',
        'features/global_switcher.ahk',
        'features/global_switcher_controller.ahk',
        'features/wallpaper_rotator.ahk',
        'features/privacy_curtain.ahk',
        'features/wezterm_quake.ahk',
        'features/hotkey_cheatsheet.ahk',
        'features/self_check.ahk',
        'features/tray_menu.ahk',
        'features/runtime_cleanup.ahk',
        'lib/curtain_gpu.ahk',
        'lib/hotkey_registry.ahk',
        'lib/global_switcher_model.ahk',
        'lib/global_switcher_resources.ahk',
        'lib/virtual_desktop_model.ahk',
        'docs/SMOKE_TEST.md',
        'docs/CONFIGURATION.md',
        'local/local_features.example.ahk',
        'scripts/initialize.ps1',
        'vd/VD.ah2'
    )
    $missing = @($requiredFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $script:RepoRoot $_)) })
    if ($missing.Count -eq 0) {
        Add-CheckResult PASS 'Required files' 'All required entry, configuration, feature, and VD files exist.'
    } else {
        Add-CheckResult FAIL 'Required files' ('Missing: ' + ($missing -join ', '))
    }

    $includeFailures = [System.Collections.Generic.List[string]]::new()
    $sourceFiles = Get-ChildItem -Path $script:RepoRoot -Recurse -File -Include '*.ahk' |
        Where-Object { $_.FullName -notlike (Join-Path $script:RepoRoot 'vd\*') }
    foreach ($source in $sourceFiles) {
        $lineNumber = 0
        foreach ($line in Get-Content -LiteralPath $source.FullName) {
            $lineNumber++
            if ($line -match '^\s*#Include(?<Optional>\s+\*i)?\s+%A_ScriptDir%\\(?<Path>.+?)\s*$') {
                $isOptional = -not [string]::IsNullOrWhiteSpace($Matches.Optional)
                $relative = $Matches.Path -replace '\\', [IO.Path]::DirectorySeparatorChar
                $target = [IO.Path]::GetFullPath((Join-Path $script:RepoRoot $relative))
                if (-not $target.StartsWith($script:RepoRoot, [StringComparison]::OrdinalIgnoreCase)) {
                    $includeFailures.Add("$($source.Name):$lineNumber escapes repository: $relative")
                } elseif (-not $isOptional -and -not (Test-Path -LiteralPath $target)) {
                    $includeFailures.Add("$($source.Name):$lineNumber missing: $relative")
                }
            }
        }
    }
    if ($includeFailures.Count -eq 0) {
        Add-CheckResult PASS 'Include graph' 'All repository-relative #Include targets exist and stay inside the repository.'
    } else {
        Add-CheckResult FAIL 'Include graph' ($includeFailures -join '; ')
    }

    $diffCheck = Invoke-Git @('diff', '--check')
    if ($diffCheck.ExitCode -eq 0) {
        Add-CheckResult PASS 'Git whitespace' 'git diff --check passed.'
    } else {
        Add-CheckResult FAIL 'Git whitespace' (($diffCheck.Output | Out-String).Trim())
    }

    $configPath = Join-Path $script:RepoRoot 'config/defaults.ahk'
    $configText = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
    $localConfigPath = Join-Path $script:RepoRoot 'config/user_config.local.ahk'
    if (Test-Path -LiteralPath $localConfigPath) {
        $localConfigText = Get-Content -LiteralPath $localConfigPath -Raw -Encoding UTF8
    } else {
        $localConfigText = ''
    }
    $normalizedLocalConfigText = $localConfigText.Replace([string][char]13, '')
    # Merge AHK v2 leading-dot continuation lines so multiline expressions are parsed as one line.
    $normalizedLocalConfigText = [regex]::Replace($normalizedLocalConfigText, '\n[ \t]*\.[ \t]+', ' . ')
    $scalarAssignments = @{}
    $scalarMatches = [regex]::Matches(
        $configText,
        'global\s+([A-Za-z0-9_]+)\s*:=\s*(true|false|[0-9]+|"[^"]*")'
    )
    foreach ($scalarMatch in $scalarMatches) {
        $scalarName = $scalarMatch.Groups[1].Value
        $scalarValue = $scalarMatch.Groups[2].Value.Trim()
        $scalarAssignments[$scalarName] = $scalarValue
    }
    $unknownScalarOverrides = [System.Collections.Generic.List[string]]::new()
    foreach ($override in [regex]::Matches(
        $normalizedLocalConfigText,
        '(?m)^[ \t]*([A-Z][A-Z0-9_]*)[ \t]*:=[ \t]*(true|false|[0-9]+|"[^"]*")[ \t]*$'
    )) {
        $overrideName = [string]$override.Groups.Item(1).Value
        if ($scalarAssignments.ContainsKey($overrideName)) {
            $scalarAssignments[$overrideName] = [string]$override.Groups.Item(2).Value
        } else {
            $unknownScalarOverrides.Add($overrideName)
        }
    }
    if ($unknownScalarOverrides.Count -eq 0) {
        Add-CheckResult PASS 'Scalar overrides' 'All local scalar overrides are known configuration keys.'
    } else {
        Add-CheckResult FAIL 'Scalar overrides' ('Unknown keys: ' + ($unknownScalarOverrides -join ', '))
    }
    try {
        $hotkeys = Get-LiteralMap (Get-MapBlock $configText 'USER_HOTKEYS') 'USER_HOTKEYS'
        foreach ($override in [regex]::Matches(
            $normalizedLocalConfigText,
            '(?m)^[ \t]*USER_HOTKEYS\["([^"]+)"\][ \t]*:=[ \t]*"([^"]*)"'
        )) {
            $overrideKey = [string]$override.Groups.Item(1).Value
            if (-not (@($hotkeys.Keys) -ccontains $overrideKey)) {
                throw "Unknown USER_HOTKEYS override '$overrideKey' (AHK Map keys are case-sensitive)."
            }
            $hotkeys[$overrideKey] = [string]$override.Groups.Item(2).Value
        }
        Add-CheckResult PASS 'Hotkey configuration' "Parsed $($hotkeys.Count) hotkey entries."
    } catch {
        $hotkeys = [ordered]@{}
        Add-CheckResult FAIL 'Hotkey configuration' $_.Exception.Message
    }

    try {
        $appExpressions = Get-ExpressionMap (Get-MapBlock $configText 'USER_APP_PATHS') 'USER_APP_PATHS'
        $nonEmptyTemplatePaths = @($appExpressions.GetEnumerator() | Where-Object { $_.Value -ne '""' })
        if ($nonEmptyTemplatePaths.Count -eq 0) {
            Add-CheckResult PASS 'Template application defaults' 'Tracked application paths contain no machine-specific values.'
        } else {
            Add-CheckResult FAIL 'Template application defaults' ('Non-empty tracked keys: ' + ($nonEmptyTemplatePaths.Name -join ', '))
        }
        foreach ($override in [regex]::Matches(
            $normalizedLocalConfigText,
            '(?m)^[ \t]*USER_APP_PATHS\["([^"]+)"\][ \t]*:=[ \t]*([^\r\n]+)'
        )) {
            $overrideKey = [string]$override.Groups.Item(1).Value
            if (-not (@($appExpressions.Keys) -ccontains $overrideKey)) {
                throw "Unknown USER_APP_PATHS override '$overrideKey' (AHK Map keys are case-sensitive)."
            }
            $appExpressions[$overrideKey] = ([string]$override.Groups.Item(2).Value).Trim()
        }
        Add-CheckResult PASS 'Application configuration' "Parsed $($appExpressions.Count) application path entries."
    } catch {
        $appExpressions = [ordered]@{}
        Add-CheckResult FAIL 'Application configuration' $_.Exception.Message
    }

    if ($hotkeys.Count -gt 0) {
        function ConvertFrom-AhkStringLiteral {
            param([string]$Value)
            if ($null -eq $Value) {
                return ''
            }
            return $Value.Replace('``', '`').Replace('`"', '"').Replace('`t', "`t")
        }

        $allGlobalHotkeys = [System.Collections.Generic.List[object]]::new()
        foreach ($entry in $hotkeys.GetEnumerator()) {
            $decodedHotkey = ConvertFrom-AhkStringLiteral $entry.Value
            if ($decodedHotkey -ne '') {
                $allGlobalHotkeys.Add([pscustomobject]@{ Name = $entry.Key; Hotkey = $decodedHotkey })
            }
        }
        foreach ($scalarHotkey in @(
            @{ Name = 'GLOBAL_SWITCHER_FORWARD_HOTKEY'; EnabledKey = 'GLOBAL_APP_SWITCHER_ENABLED' },
            @{ Name = 'GLOBAL_SWITCHER_BACKWARD_HOTKEY'; EnabledKey = 'GLOBAL_APP_SWITCHER_ENABLED' },
            @{ Name = 'VIRTUAL_DESKTOP_PANEL_HOTKEY'; EnabledKey = 'VIRTUAL_DESKTOP_PANEL_ENABLED' }
        )) {
            $enabled = $scalarAssignments[$scalarHotkey.EnabledKey] -eq 'true'
            if ($enabled -and $scalarAssignments.ContainsKey($scalarHotkey.Name)) {
                $val = ConvertFrom-AhkStringLiteral ($scalarAssignments[$scalarHotkey.Name].Trim('"'))
                if ($val -ne '') {
                    $allGlobalHotkeys.Add([pscustomobject]@{ Name = $scalarHotkey.Name; Hotkey = $val })
                }
            }
        }

        $virtualDesktopSource = Get-Content -LiteralPath (
            Join-Path $script:RepoRoot 'features/virtual_desktop_hotkeys.ahk'
        )
        foreach ($line in $virtualDesktopSource) {
            if ($line -match '^\s*([^;\s].*?)::') {
                $allGlobalHotkeys.Add([pscustomobject]@{ Name = 'virtual_desktop_static'; Hotkey = $Matches[1].Trim() })
            }
        }

        $conflicts = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $allGlobalHotkeys.Count; $i++) {
            for ($j = $i + 1; $j -lt $allGlobalHotkeys.Count; $j++) {
                $a = $allGlobalHotkeys[$i]
                $b = $allGlobalHotkeys[$j]
                if (Test-HotkeyConflict $a.Hotkey $b.Hotkey) {
                    $conflicts.Add("$($a.Name) ($($a.Hotkey)) <-> $($b.Name) ($($b.Hotkey))")
                }
            }
        }
        if ($conflicts.Count -eq 0) {
            Add-CheckResult PASS 'Global hotkey conflicts' "Verified $($allGlobalHotkeys.Count) global hotkeys with modifier normalization and side-overlap checks; no conflicts."
        } else {
            Add-CheckResult FAIL 'Global hotkey conflicts' ($conflicts -join '; ')
        }

        $consumerSet = [System.Collections.Generic.List[string]]::new()
        $featureFiles = Get-ChildItem -Path (Join-Path $script:RepoRoot 'features') -File -Filter '*.ahk'
        foreach ($featureFile in $featureFiles) {
            $rawContent = Get-Content -LiteralPath $featureFile.FullName -Raw
            $activeContent = [regex]::Replace($rawContent, '(?ms)/\*.*?\*/', '')
            $activeContent = [regex]::Replace($activeContent, '(?m)^\s*;.*$', '')
            foreach ($m in [regex]::Matches($activeContent, 'RegisterConfiguredHotkey\(\s*"([^"]+)"')) {
                $consumerSet.Add($m.Groups[1].Value)
            }
        }
        $consumers = @($consumerSet | Sort-Object -Unique)
        $missingKeys = @($consumers | Where-Object { -not $hotkeys.Contains($_) })
        if ($missingKeys.Count -eq 0) {
            Add-CheckResult PASS 'Required hotkey keys' 'Every RegisterConfiguredHotkey consumer has a configuration key.'
        } else {
            Add-CheckResult FAIL 'Required hotkey keys' ('Missing: ' + ($missingKeys -join ', '))
        }

        $unusedKeys = @($hotkeys.Keys | Where-Object { $_ -notin $consumers })
        if ($unusedKeys.Count -eq 0) {
            Add-CheckResult PASS 'Unused hotkey keys' 'Every USER_HOTKEYS key has a consumer.'
        } else {
            Add-CheckResult WARN 'Unused hotkey keys' ('No consumer found for: ' + ($unusedKeys -join ', '))
        }
    }

    if ($appExpressions.Count -gt 0) {
        $adapterSource = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'config/apps.ahk') -Raw
        $requiredAppKeys = [regex]::Matches(
            $adapterSource,
            'USER_APP_PATHS\["([^"]+)"\]'
        ) | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
        $missingAppKeys = @($requiredAppKeys | Where-Object { -not $appExpressions.Contains($_) })
        if ($missingAppKeys.Count -eq 0) {
            Add-CheckResult PASS 'Required application keys' 'Every USER_APP_PATHS consumer has a configuration key.'
        } else {
            Add-CheckResult FAIL 'Required application keys' ('Missing: ' + ($missingAppKeys -join ', '))
        }
    }

    $scalarRules = @(
        @{ Name = 'SCRIPT_PROCESS_PRIORITY'; Pattern = '^"(Normal|AboveNormal|High)"$'; Description = '"Normal", "AboveNormal", or "High"' },
        @{ Name = 'GLOBAL_APP_SWITCHER_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'GLOBAL_SWITCHER_CURRENT_DESKTOP_ONLY'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'GLOBAL_SWITCHER_VISIBLE_APP_COUNT'; Min = 1; Max = 32 },
        @{ Name = 'GLOBAL_SWITCHER_ANIMATION_DURATION_MS'; Min = 0; Max = 1000 },
        @{ Name = 'VIRTUAL_DESKTOP_MIN_COUNT'; Min = 4; Max = 20 },
        @{ Name = 'VIRTUAL_DESKTOP_PANEL_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'VIRTUAL_DESKTOP_PANEL_HOTKEY'; Pattern = '^".*"$'; Description = 'a quoted string' },
        @{ Name = 'VIRTUAL_DESKTOP_PANEL_MODE'; Pattern = '^"(strip|overview)"$'; Description = '"strip" or "overview"' },
        @{ Name = 'VIRTUAL_DESKTOP_PANEL_VISIBLE_COUNT'; Min = 2; Max = 12 },
        @{ Name = 'VIRTUAL_DESKTOP_PANEL_SHOW_HINTS'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'VIRTUAL_DESKTOP_OSD_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'VIRTUAL_DESKTOP_OSD_DURATION_MS'; Min = 250; Max = 5000 },
        @{ Name = 'WALLPAPER_ROTATOR_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'WALLPAPER_ROTATOR_INTERVAL_MINUTES'; Min = 1; Max = 1440 },
        @{ Name = 'WALLPAPER_ROTATOR_MONITOR_COUNT'; Min = 0; Max = 16 },
        @{ Name = 'WALLPAPER_ROTATOR_ROTATE_ON_STARTUP'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'WALLPAPER_ROTATOR_OSD_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'WALLPAPER_ROTATOR_OSD_DURATION_MS'; Min = 250; Max = 10000 },
        @{ Name = 'WALLPAPER_ROTATOR_DEFAULT_FOLDER'; Pattern = '^".*"$'; Description = 'a quoted string' },
        @{ Name = 'PRIVACY_CURTAIN_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'PRIVACY_CURTAIN_EXIT_HOTKEY'; Pattern = '^".*"$'; Description = 'a quoted string' },
        @{ Name = 'PRIVACY_CURTAIN_BLUR_RADIUS'; Min = 6; Max = 60 },
        @{ Name = 'PRIVACY_CURTAIN_DIM_ALPHA'; Min = 0; Max = 240 },
        @{ Name = 'PRIVACY_CURTAIN_CLOCK_MODE'; Pattern = '^"(primary|active|all)"$'; Description = '"primary", "active", or "all"' },
        @{ Name = 'PRIVACY_CURTAIN_SHOW_SECONDS'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'PRIVACY_CURTAIN_SHOW_HINT'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'PRIVACY_CURTAIN_DOUBLE_CLICK_EXIT'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'PRIVACY_CURTAIN_FADE_DURATION_MS'; Min = 0; Max = 500 },
        @{ Name = 'WEZTERM_QUAKE_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'WEZTERM_QUAKE_WIDTH_PERCENT'; Min = 30; Max = 100 },
        @{ Name = 'WEZTERM_QUAKE_HEIGHT_PERCENT'; Min = 20; Max = 95 },
        @{ Name = 'WEZTERM_QUAKE_WINDOW_CLASS'; Pattern = '^".*"$'; Description = 'a quoted string' },
        @{ Name = 'WEZTERM_QUAKE_FOCUS_GRACE_MS'; Min = 50; Max = 1000 },
        @{ Name = 'WEZTERM_QUAKE_HIDE_ON_FOCUS_LOSS'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'GLOBAL_SWITCHER_FORWARD_HOTKEY'; Pattern = '^".*"$'; Description = 'a quoted string' },
        @{ Name = 'GLOBAL_SWITCHER_BACKWARD_HOTKEY'; Pattern = '^".*"$'; Description = 'a quoted string' },
        @{ Name = 'DIAGNOSTIC_LOGGING_ENABLED'; Pattern = '^(true|false)$'; Description = 'true or false' },
        @{ Name = 'DIAGNOSTIC_LOG_MAX_BYTES'; Min = 65536; Max = 10485760 }
    )
    Write-Verbose ('Scalar keys: ' + (($scalarAssignments.Keys | Sort-Object) -join ', '))
    foreach ($rule in $scalarRules) {
        $ruleName = $rule['Name']
        try {
            if (-not $scalarAssignments.ContainsKey($ruleName)) {
                throw "Missing scalar configuration '$ruleName'."
            }
            $value = $scalarAssignments[$ruleName]
            if ($rule.ContainsKey('Pattern')) {
                if ($value -match $rule.Pattern) {
                    Add-CheckResult PASS "Config $ruleName" "Value $value is valid."
                } else {
                    Add-CheckResult FAIL "Config $ruleName" "Expected $($rule.Description), found $value."
                }
            } else {
                $number = 0
                if ([int]::TryParse($value, [ref]$number) -and $number -ge $rule.Min -and $number -le $rule.Max) {
                    Add-CheckResult PASS "Config $ruleName" "Value $number is within $($rule.Min)-$($rule.Max)."
                } else {
                    Add-CheckResult FAIL "Config $ruleName" "Expected integer $($rule.Min)-$($rule.Max), found $value."
                }
            }
        } catch {
            Add-CheckResult FAIL "Config $ruleName" $_.Exception.Message
        }
    }

    try {
        $forward = $scalarAssignments['GLOBAL_SWITCHER_FORWARD_HOTKEY'].Trim('"')
        $backward = $scalarAssignments['GLOBAL_SWITCHER_BACKWARD_HOTKEY'].Trim('"')
        if ($forward -ne '' -and $forward -eq $backward) {
            Add-CheckResult FAIL 'Global switcher hotkeys' 'Forward and backward hotkeys are identical.'
        } else {
            Add-CheckResult PASS 'Global switcher hotkeys' 'Forward and backward hotkeys do not conflict.'
        }
    } catch {
        Add-CheckResult FAIL 'Global switcher hotkeys' $_.Exception.Message
    }

    if ($appExpressions.Count -gt 0) {
        $missingApps = [System.Collections.Generic.List[string]]::new()
        $unresolvedApps = [System.Collections.Generic.List[string]]::new()
        foreach ($entry in $appExpressions.GetEnumerator()) {
            if ($entry.Value -eq '""') {
                $missingApps.Add("$($entry.Key) => not configured")
                continue
            }
            $path = Resolve-AhkPathExpression $entry.Value
            if ([string]::IsNullOrWhiteSpace($path)) {
                $unresolvedApps.Add($entry.Key)
                continue
            }
            if (-not (Test-Path -LiteralPath $path)) {
                $missingApps.Add("$($entry.Key) => $path")
                continue
            }
            if ([IO.Path]::GetExtension($path) -ieq '.lnk') {
                try {
                    $shell = New-Object -ComObject WScript.Shell
                    $target = $shell.CreateShortcut($path).TargetPath
                    if ([string]::IsNullOrWhiteSpace($target)) {
                        $unresolvedApps.Add("$($entry.Key) (empty shortcut target)")
                    }
                } catch {
                    $unresolvedApps.Add("$($entry.Key) ($($_.Exception.Message))")
                }
            }
        }
        if ($missingApps.Count -eq 0) {
            Add-CheckResult PASS 'Application paths' 'All configured application paths exist on this machine.'
        } else {
            Add-CheckResult WARN 'Application paths' ('Missing optional applications: ' + ($missingApps -join '; '))
        }
        if ($unresolvedApps.Count -eq 0) {
            Add-CheckResult PASS 'Shortcut resolution' 'All configured path expressions and shortcuts were resolved.'
        } else {
            Add-CheckResult WARN 'Shortcut resolution' ('Could not resolve: ' + ($unresolvedApps -join '; '))
        }

        $adapterText = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'config/apps.ahk') -Raw
        $hotkeySource = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'features/app_hotkeys.ahk') -Raw
        $unusedApps = @()
        foreach ($key in $appExpressions.Keys) {
            if ($adapterText -match '(?m)^\s*([A-Za-z_][A-Za-z0-9_]*)\s*:=\s*USER_APP_PATHS\["' + [regex]::Escape($key) + '"\]') {
                $symbol = $Matches[1]
                $count = ([regex]::Matches($hotkeySource, '\b' + [regex]::Escape($symbol) + '\b')).Count
                if ($count -eq 0) { $unusedApps += $key }
            }
        }
        if ($unusedApps.Count -eq 0) {
            Add-CheckResult PASS 'Unused application paths' 'Every application adapter is used by application hotkey registration.'
        } else {
            Add-CheckResult WARN 'Unused application paths' ('No hotkey consumer found for: ' + ($unusedApps -join ', '))
        }
    }

    foreach ($localFile in @('config/user_config.local.ahk', 'local/local_features.ahk')) {
        $absoluteLocalFile = Join-Path $script:RepoRoot $localFile
        $ignoreCheck = Invoke-Git @('check-ignore', '--quiet', '--', $localFile)
        $trackedCheck = Invoke-Git @('ls-files', '--error-unmatch', '--', $localFile)
        if ($ignoreCheck.ExitCode -eq 0 -and $trackedCheck.ExitCode -ne 0) {
            Add-CheckResult PASS "Local file isolation: $localFile" 'The personal file is ignored and not tracked.'
        } else {
            Add-CheckResult FAIL "Local file isolation: $localFile" 'The personal file must be ignored and untracked.'
        }
        if (-not (Test-Path -LiteralPath $absoluteLocalFile)) {
            Add-CheckResult SKIP "Local file presence: $localFile" 'Optional local file does not exist.'
        } else {
            Add-CheckResult PASS "Local file presence: $localFile" 'Optional local file exists.'
        }
    }

    $gitmodules = Join-Path $script:RepoRoot '.gitmodules'
    if ((Test-Path -LiteralPath $gitmodules) -and
        (Get-Content -LiteralPath $gitmodules -Raw) -match '(?m)^\s*path\s*=\s*vd\s*$') {
        Add-CheckResult PASS 'VD submodule declaration' '.gitmodules declares vd.'
    } else {
        Add-CheckResult FAIL 'VD submodule declaration' '.gitmodules does not declare path vd.'
    }

    $tree = Invoke-Git @('ls-tree', 'HEAD', 'vd')
    $localHead = Invoke-Git @('rev-parse', 'HEAD') (Join-Path $script:RepoRoot 'vd')
    if ($tree.ExitCode -eq 0 -and $localHead.ExitCode -eq 0 -and
        (($tree.Output -join '') -match 'commit\s+([0-9a-f]{40})\s+vd')) {
        $recorded = $Matches[1]
        $local = ($localHead.Output | Select-Object -First 1).Trim()
        if ($recorded -eq $local) {
            Add-CheckResult PASS 'VD submodule revision' "Local vd matches recorded commit $($recorded.Substring(0, 7))."
        } else {
            Add-CheckResult FAIL 'VD submodule revision' "Recorded $($recorded.Substring(0, 7)), local $($local.Substring(0, 7))."
        }
    } else {
        Add-CheckResult FAIL 'VD submodule revision' 'Unable to compare recorded and local vd revisions. Run git submodule update --init --recursive.'
    }

    $subStatus = Invoke-Git @('status', '--short') (Join-Path $script:RepoRoot 'vd')
    if ($subStatus.ExitCode -eq 0 -and $subStatus.Output.Count -eq 0) {
        Add-CheckResult PASS 'VD submodule worktree' 'vd has no local modifications.'
    } elseif ($subStatus.ExitCode -eq 0) {
        Add-CheckResult WARN 'VD submodule worktree' (($subStatus.Output | Out-String).Trim())
    } else {
        Add-CheckResult FAIL 'VD submodule worktree' 'Unable to inspect vd worktree.'
    }

    if ($Mode -eq 'Full') {
        $compilerCandidates = [System.Collections.Generic.List[string]]::new()
        $baseCandidates = [System.Collections.Generic.List[string]]::new()
        if ($AutoHotkeyPath) {
            if ((Split-Path -Leaf $AutoHotkeyPath) -ieq 'Ahk2Exe.exe') {
                $compilerCandidates.Add($AutoHotkeyPath)
            } else {
                $compilerCandidates.Add((Join-Path (Split-Path $AutoHotkeyPath -Parent) '..\Compiler\Ahk2Exe.exe'))
                $baseCandidates.Add($AutoHotkeyPath)
            }
        }
        $command = Get-Command Ahk2Exe.exe -ErrorAction SilentlyContinue
        if ($command) { $compilerCandidates.Add($command.Source) }
        $ahk64Command = Get-Command AutoHotkey64.exe -ErrorAction SilentlyContinue
        if ($ahk64Command) { $baseCandidates.Add($ahk64Command.Source) }

        $userInstallDir = $null
        try {
            $userInstallDir = (Get-ItemProperty 'HKCU:\Software\AutoHotkey' -ErrorAction Stop).InstallDir
        } catch {}
        if ($userInstallDir) {
            $compilerCandidates.Add((Join-Path $userInstallDir 'Compiler\Ahk2Exe.exe'))
            $baseCandidates.Add((Join-Path $userInstallDir 'v2\AutoHotkey64.exe'))
        }
        $compilerCandidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey\Compiler\Ahk2Exe.exe'))
        $baseCandidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey\v2\AutoHotkey64.exe'))
        $compilerCandidates.Add('C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe')
        $baseCandidates.Add('C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe')
        $compiler = $compilerCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        $baseFile = $baseCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

        if ($compiler -and $baseFile) {
            $tempOutput = Join-Path ([IO.Path]::GetTempPath()) ('autohotkey-check-' + [guid]::NewGuid() + '.exe')
            try {
                $inputFile = Join-Path $script:RepoRoot 'main.ahk'
                $compileArguments = @(
                    '/in', ('"' + $inputFile + '"'),
                    '/out', ('"' + $tempOutput + '"'),
                    '/base', ('"' + $baseFile + '"'),
                    '/silent', 'verbose'
                )
                $compileProcess = Start-Process -FilePath $compiler -ArgumentList $compileArguments -Wait -PassThru -WindowStyle Hidden
                if ($compileProcess.ExitCode -eq 0 -and (Test-Path -LiteralPath $tempOutput)) {
                    $baseVersion = (Get-Item -LiteralPath $baseFile).VersionInfo.ProductVersion
                    Add-CheckResult PASS 'AutoHotkey compilation' "Ahk2Exe compiled main.ahk with AutoHotkey v2 base $baseVersion."
                } else {
                    Add-CheckResult FAIL 'AutoHotkey compilation' "Ahk2Exe exit code $($compileProcess.ExitCode); output was not created."
                }
            } finally {
                if (Test-Path -LiteralPath $tempOutput) {
                    Remove-Item -LiteralPath $tempOutput -Force
                }
            }
        } elseif (-not $compiler) {
            Add-CheckResult SKIP 'AutoHotkey compilation' 'Ahk2Exe was not found; main.ahk was not launched as a substitute.'
        } else {
            Add-CheckResult SKIP 'AutoHotkey compilation' 'An AutoHotkey v2 64-bit base executable was not found.'
        }
    } else {
        Add-CheckResult SKIP 'AutoHotkey compilation' 'Static mode does not invoke external compilation. Use -Mode Full.'
    }
} catch {
    $script:UnexpectedFailure = $true
    Add-CheckResult FAIL 'Check runner' $_.Exception.ToString()
}

if ($OutputPath) {
    try {
        $parent = Split-Path -Parent $OutputPath
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent | Out-Null
        }
        $script:Results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
        Write-Host "Machine-readable results: $OutputPath"
    } catch {
        $script:UnexpectedFailure = $true
        Write-Host "[FAIL] Result output: $($_.Exception.Message)" -ForegroundColor Red
    }
}

$counts = @{}
foreach ($status in @('PASS', 'WARN', 'SKIP', 'FAIL')) {
    $counts[$status] = @($script:Results | Where-Object Status -eq $status).Count
}
Write-Host ''
Write-Host ('Summary: {0} PASS, {1} WARN, {2} SKIP, {3} FAIL' -f
    $counts.PASS, $counts.WARN, $counts.SKIP, $counts.FAIL)

if ($script:UnexpectedFailure) { exit 2 }
if ($counts.FAIL -gt 0) { exit 1 }
exit 0
