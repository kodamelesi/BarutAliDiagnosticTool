<#
  Refreshes docs\screenshots\<lang>\*.png: overview, backend, sql, timeline,
  memory, creators, measurements, profile and report.

  What it does, for each language:
    1. builds the package (Win64, Debug) and the screenshot driver into a temp folder,
    2. copies your Delphi 13 registry profile to a temporary one (BDSShots) that
       loads only Delphi's own packages, this package and the driver,
    3. starts the IDE on that profile; the driver opens the panel, runs the
       OrderDesk demo under the debugger, takes measurements and heap counts
       and saves a picture of every tab and the HTML report,
    4. renders the report with headless Edge (dark theme, computer name
       replaced with DEV-PC),
    5. copies the pictures to docs\screenshots\<lang> and removes the profile.

  Your own IDE and its settings are not touched and may stay open. The run takes
  about four minutes per language. The demo listens on 127.0.0.1:8765.
  The report picture shows the hardware of the computer it runs on.

  Usage:  powershell -ExecutionPolicy Bypass -File tools\screenshots\update-screenshots.ps1 [-Lang en,tr] [-Quick]
    -Quick  skips the measurements and heap counts (about one minute); the
            memory and creators pictures are not taken and the others are less complete.
            For trying the script, not for publishing.
#>
param([string[]]$Lang = @('en', 'tr'), [switch]$Quick)
$ErrorActionPreference = 'Stop'
$Here = $PSScriptRoot
$Root = (Resolve-Path (Join-Path $Here '..\..')).Path
$IdeProfile = 'BDSShots'
$Work = Join-Path $env:TEMP 'barutali-screenshots'
$Pictures = 'overview', 'backend', 'sql', 'timeline', 'measurements', 'profile'
if (-not $Quick) { $Pictures += 'memory', 'creators' }

$Bds = (Get-ItemProperty 'HKCU:\Software\Embarcadero\BDS\37.0' -ErrorAction SilentlyContinue).RootDir
if (-not $Bds) { $Bds = 'C:\Program Files (x86)\Embarcadero\Studio\37.0' }
$Bds = $Bds.TrimEnd('\')
if (-not (Test-Path "$Bds\bin64\bds.exe")) { throw "The 64-bit IDE of RAD Studio 13 was not found in $Bds" }
$Edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe', 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Edge) { throw 'Microsoft Edge not found; it renders the report picture' }

function Remove-Profile {
    Remove-Item "HKCU:\Software\Embarcadero\$IdeProfile" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $env:APPDATA "Embarcadero\$IdeProfile") -Recurse -Force -ErrorAction SilentlyContinue
}

Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $Work | Out-Null

# --- build. MSBuild regenerates the two .res files next to the sources; the
# committed ones are put back afterwards.
$Res = 'BarutAliDiagnosticTool.res', 'DiagToolIcons.res'
foreach ($f in $Res) { Copy-Item (Join-Path $Root $f) (Join-Path $Work "$f.keep") }
try {
    $bat = Join-Path $Work 'build.bat'
    @('@echo off',
      "call `"$Bds\bin\rsvars.bat`"",
      "msbuild `"$Root\BarutAliDiagnosticTool.dproj`" /t:Build /p:Config=Debug /p:Platform=Win64 /p:DCC_BplOutput=`"$Work`" /p:DCC_DcpOutput=`"$Work`" /p:DCC_DcuOutput=`"$Work`" /nologo /v:m",
      'if errorlevel 1 exit /b 1',
      "dcc64 -Q -B -NSSystem;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;Winapi;System.Win;Data.Win -U`"$Work`" -NU`"$Work`" -LE`"$Work`" -LN`"$Work`" `"$Here\ShotDriver.dpk`""
    ) | Set-Content $bat -Encoding Oem
    & cmd.exe /c "`"$bat`""
    if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
} finally {
    foreach ($f in $Res) { Copy-Item (Join-Path $Work "$f.keep") (Join-Path $Root $f) -Force }
}

$Wait = if ($Quick) { 30 } else { 70 }
try {
    foreach ($l in $Lang) {
        "--- $l"
        # --- temporary IDE profile
        Remove-Profile
        $dst = "HKCU:\Software\Embarcadero\$IdeProfile\37.0"
        & reg.exe copy 'HKCU\Software\Embarcadero\BDS\37.0' "HKCU\Software\Embarcadero\$IdeProfile\37.0" /s /f | Out-Null
        foreach ($key in 'Known Packages', 'Known Packages x64') {
            $k = Get-Item "$dst\$key" -ErrorAction SilentlyContinue
            if ($k) { foreach ($n in $k.GetValueNames()) { if ($n -notlike '$(BDS*') { Remove-ItemProperty -Path "$dst\$key" -Name $n } } }
        }
        foreach ($key in 'Experts', 'Experts x64') {
            $k = Get-Item "$dst\$key" -ErrorAction SilentlyContinue
            if ($k) { foreach ($n in $k.GetValueNames()) { Remove-ItemProperty -Path "$dst\$key" -Name $n } }
        }
        # the 64-bit IDE: class names in the profile are read on 64-bit programs only
        if (-not (Test-Path "$dst\Known Packages x64")) { New-Item -Path "$dst\Known Packages x64" -Force | Out-Null }
        New-ItemProperty -Path "$dst\Known Packages x64" -Name (Join-Path $Work 'BarutAliDiagnosticTool.bpl') -Value 'BarutAli Diagnostic Tool' -Force | Out-Null
        New-ItemProperty -Path "$dst\Known Packages x64" -Name (Join-Path $Work 'ShotDriver.bpl') -Value 'Screenshot driver' -Force | Out-Null
        # the demo raises exceptions on purpose (404, 500); the debugger must not stop on them
        New-Item -Path "$dst\Debugging\Embarcadero Debuggers" -Force | Out-Null
        Set-ItemProperty -Path "$dst\Debugging\Embarcadero Debuggers" -Name 'Break On Language Exceptions' -Value '0'
        New-Item -Path "$dst\BarutAliDiagTool" -Force | Out-Null
        Set-ItemProperty -Path "$dst\BarutAliDiagTool" -Name Language -Value $l
        Set-ItemProperty -Path "$dst\BarutAliDiagTool" -Name DetailTree -Value 1 -Type DWord
        foreach ($n in 'Open', 'FreezeMs', 'SlowRequestMs', 'SlowSqlMs') { Remove-ItemProperty -Path "$dst\BarutAliDiagTool" -Name $n -ErrorAction SilentlyContinue }

        $out = Join-Path $Work "out\$l"
        New-Item -ItemType Directory -Force $out | Out-Null
        @("Out=$out", "Exe=$(Join-Path $Here 'OrderDesk.dproj')", "Wait=$Wait") | Set-Content (Join-Path $Work 'driver.cfg') -Encoding Unicode

        # --- run
        $p = Start-Process -FilePath "$Bds\bin64\bds.exe" -ArgumentList '-pDelphi', "-r$IdeProfile", '-ns', '-np' -PassThru
        if (-not $p.WaitForExit(($Wait + 290) * 1000)) { throw "The IDE (pid $($p.Id)) did not finish; see $out\driver.log" }
        Remove-Item (Join-Path $Work 'driver.cfg') -Force
        foreach ($n in $Pictures) { if (-not (Test-Path "$out\$n.png")) { Get-Content "$out\driver.log" -ErrorAction SilentlyContinue; throw "$n.png was not taken" } }

        # --- report picture
        $html = Get-Content "$out\report.html" -Raw -Encoding UTF8
        $html = $html.Replace($env:COMPUTERNAME, 'DEV-PC').Replace("<html lang=`"$l`">", "<html lang=`"$l`" data-theme=`"dark`">")
        $shot = Join-Path $out 'report-shot.html'
        [IO.File]::WriteAllText($shot, $html, (New-Object Text.UTF8Encoding $false))
        $edgeArgs = '--headless=new', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=1',
            "--user-data-dir=`"$(Join-Path $Work 'edge-profile')`"", '--window-size=1100,1500',
            "--screenshot=`"$out\report.png`"", ('file:///' + $shot.Replace('\', '/'))
        Start-Process -FilePath $Edge -ArgumentList $edgeArgs -Wait
        if (-not (Test-Path "$out\report.png")) { throw 'report.png was not rendered' }

        $target = Join-Path $Root "docs\screenshots\$l"
        New-Item -ItemType Directory -Force $target | Out-Null
        foreach ($n in $Pictures + 'report') { Copy-Item "$out\$n.png" $target -Force; "  docs\screenshots\$l\$n.png" }
    }
} finally {
    Remove-Profile
    # build output the IDE leaves next to the demo
    foreach ($n in 'Win32', 'Win64', '__history', '__recovery') { Remove-Item (Join-Path $Here $n) -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item (Join-Path $Here '*') -Include '*.res', '*.local', '*.identcache', '*.dsk' -Force -ErrorAction SilentlyContinue
}
'Done. Check the pictures before committing them.'
