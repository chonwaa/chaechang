# Laptop setup. Run as admin:  irm https://server/setup.ps1|iex
# Host it where the server declares charset=utf-8 (GitHub raw does), or Cyrillic breaks. No secrets here.
& {
    # ---------------- edit this block ----------------
    $Apps = @(                          # ids from: winget search <name>
        'AutoHotkey.AutoHotkey'         # required for $Hotkeys
    )
    $Repo = 'https://raw.githubusercontent.com/chonwaa/chaechang/master'
    $Tools = @(                         # own .exe files: installed, started, added to startup
        @{ Name = 'winsnap'; Url = "$Repo/winsnap.exe"; Args = 'ctrl+f2 ctrl+f3' } # snapshot, show text
    )
    # winsnap shows these while ctrl+f3 is held, '' = none
    $Picture      = 'image.png'         # file in the repo: jpg, png, bmp, gif, tiff
    $Banner       = 'autosetuped штука' # text under the picture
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

    # Program Files: only admins can change what runs at every sign-in
    $dir = "$env:ProgramFiles\Provision"

    function Add-Startup($Name, $Target, $Arguments) {
        $link = [Environment]::GetFolderPath('CommonStartup') + "\$Name.lnk"
        $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
        $shortcut.TargetPath = $Target
        $shortcut.Arguments = $Arguments
        $shortcut.Save()
        explorer.exe $link              # start now, as the normal user rather than admin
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

    foreach ($tool in $Tools) {
        Step "Install $($tool.Name)" {
            [void](New-Item $dir -ItemType Directory -Force)
            $exe = "$dir\$($tool.Name).exe"
            Invoke-WebRequest $tool.Url -OutFile "$exe.new" -UseBasicParsing
            # a running copy would lock the file
            Get-Process $tool.Name -ErrorAction SilentlyContinue | Where-Object Path -eq $exe |
                ForEach-Object { $_ | Stop-Process -Force; $_.WaitForExit() }
            Move-Item "$exe.new" $exe -Force
            Add-Startup $tool.Name $exe $tool.Args
        }
    }

    if ($Picture) {
        Step "Download $Picture" {
            [void](New-Item $dir -ItemType Directory -Force)
            Invoke-WebRequest "$Repo/$Picture" -OutFile "$dir\$Picture.new" -UseBasicParsing
            Move-Item "$dir\$Picture.new" "$dir\$Picture" -Force
        }
    }

    Step 'Hotkeys, picture and text' {
        $ahk = "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe",
               "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe" |
            Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $ahk) { throw 'AutoHotkey v2 is not installed' }

        [void](New-Item $dir -ItemType Directory -Force)
        $commands = @()
        if ($Banner) {
            $text = $Banner.Replace('"', '').Replace('`', '``').Replace("'", "``'")
            $commands += "    RunWait('`"$dir\winsnap.exe`" say `"$text`"')"
        }
        if ($Picture -and (Test-Path "$dir\$Picture")) {
            $commands += "    RunWait('`"$dir\winsnap.exe`" show `"$dir\$Picture`"')"
        }
        # runs at every sign-in: winsnap forgets the picture and text when it restarts
        $script = @"
DetectHiddenWindows true
if WinWait('ahk_class winsnap',, 60) {
    Sleep 500
$($commands -join "`r`n")
}

$Hotkeys
"@
        Set-Content "$dir\hotkeys.ahk" $script -Encoding UTF8
        Add-Startup 'Provision hotkeys' $ahk "`"$dir\hotkeys.ahk`""
    }

    Write-Host ''
    if ($failed.Count) { Write-Host "Finished with errors: $($failed -join '; ')" -ForegroundColor Yellow }
    else { Write-Host 'All done.' -ForegroundColor Green }
}
