# Laptop setup. Run as admin:  irm https://server/setup.ps1|iex
# Keep this file ASCII only: PowerShell 5.1 "irm" garbles Cyrillic. No secrets here either.
& {
    # ---------------- edit this block ----------------
    $Apps = @(                          # ids from: winget search <name>
        'Google.Chrome'
        '7zip.7zip'
        'AutoHotkey.AutoHotkey'         # required for $Hotkeys
    )
    $ComputerName = ''                  # '' = leave as is
    $TimeZone     = 'FLE Standard Time' # Kyiv
    $SleepOnAC    = 0                   # minutes, 0 = never

    # AutoHotkey v2 syntax: # = Win, ^ = Ctrl, ! = Alt, + = Shift
    $Hotkeys = @'
#Requires AutoHotkey v2.0
#SingleInstance Force

; Win+U: list available app updates (replaces the Windows accessibility shortcut)
#u::Run('powershell.exe -NoProfile -NoExit -Command "winget upgrade"')
'@
    # -------------------------------------------------

    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $failed = New-Object System.Collections.ArrayList

    function Step($Name, [scriptblock]$Action) {
        Write-Host "==> $Name" -ForegroundColor Cyan
        try { & $Action; Write-Host '    OK' -ForegroundColor Green }
        catch {
            Write-Host "    FAILED: $_" -ForegroundColor Red
            [void]$failed.Add($Name)
        }
    }

    $me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host 'Run this from an administrator PowerShell.' -ForegroundColor Red
        return
    }

    Step "Time zone: $TimeZone" { Set-TimeZone -Id $TimeZone }

    Step "Sleep on AC: $SleepOnAC min" {
        powercfg /change standby-timeout-ac $SleepOnAC
        if ($LASTEXITCODE) { throw "powercfg exit code $LASTEXITCODE" }
    }

    Step 'Show file extensions (after next sign-in)' {
        Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' HideFileExt 0 -Type DWord
    }

    if ($ComputerName -and $ComputerName -ne $env:COMPUTERNAME) {
        Step "Computer name: $ComputerName (after reboot)" { Rename-Computer -NewName $ComputerName -Force }
    }

    Step 'Check winget' {
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            # On a fresh profile it is often present but not registered yet
            Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe
        }
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            throw 'winget not found: update "App Installer" in Microsoft Store and run again'
        }
    }

    if (Get-Command winget -ErrorAction SilentlyContinue) {
        foreach ($app in $Apps) {
            Step "Install $app" {
                winget install --id $app --exact --source winget --silent --disable-interactivity `
                    --accept-package-agreements --accept-source-agreements
                # the two negative codes mean: already installed / no newer version
                if ($LASTEXITCODE -notin 0, -1978335189, -1978335135) { throw "winget exit code $LASTEXITCODE" }
            }
        }
    }

    Step 'Hotkeys' {
        $ahk = "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe",
               "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe" |
            Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $ahk) { throw 'AutoHotkey v2 is not installed' }

        # Program Files: only admins can change what runs at every sign-in
        $dir = "$env:ProgramFiles\Provision"
        [void](New-Item $dir -ItemType Directory -Force)
        Set-Content "$dir\hotkeys.ahk" $Hotkeys -Encoding UTF8

        $link = [Environment]::GetFolderPath('CommonStartup') + '\Provision hotkeys.lnk'
        $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
        $shortcut.TargetPath = $ahk
        $shortcut.Arguments = "`"$dir\hotkeys.ahk`""
        $shortcut.Save()
        explorer.exe $link              # start now, as the normal user rather than admin
    }

    Write-Host ''
    if ($failed.Count) { Write-Host "Finished with errors: $($failed -join '; ')" -ForegroundColor Yellow }
    else { Write-Host 'All done.' -ForegroundColor Green }
}
