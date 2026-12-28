<#
  Builds the release zips that are attached to a GitHub release:
    dist\BarutAliDiagnosticTool-<version>.zip   versioned name (archive, release notes)
    dist\BarutAliDiagnosticTool.zip             same content, stable name
  Attach BOTH to the release. The stable name keeps this URL valid for every
  new release:
    https://github.com/kodamelesi/BarutAliDiagnosticTool/releases/latest/download/BarutAliDiagnosticTool.zip
  The version is read from FileVersion in BarutAliDiagnosticTool.dproj.
  The zip contains the package sources, the agents and the embedded resources
  (no build output); the user compiles and installs BarutAliDiagnosticTool.dpk.

  Usage:  powershell -ExecutionPolicy Bypass -File build-release.ps1 [-Verify]
    -Verify  also compiles the extracted zip with MSBuild (Win32 and Win64) in a temp folder.
#>
param([switch]$Verify)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot

[xml]$proj = Get-Content (Join-Path $Root 'BarutAliDiagnosticTool.dproj') -Raw
$keys = ($proj.Project.PropertyGroup | Where-Object { $_.VerInfo_Keys } | Select-Object -First 1).VerInfo_Keys
if ($keys -notmatch 'FileVersion=(\d+)\.(\d+)\.(\d+)') { throw 'FileVersion not found in BarutAliDiagnosticTool.dproj' }
$Version = "$($Matches[1]).$($Matches[2]).$($Matches[3])"

$Files = @(
    'BarutAliDiagnosticTool.dpk', 'BarutAliDiagnosticTool.dproj', 'BarutAliDiagnosticTool.res',
    'DiagToolIcons.rc', 'DiagToolIcons.res',
    'README.md', 'README.tr.md', 'LICENSE'
)
$Files += Get-ChildItem $Root -Filter 'BarutAliDiag.*.pas' | ForEach-Object { $_.Name }
$BuildOutput = '*.dcu', '*.bpl', '*.dcp', '*.bpi', '*.lib', '*.map', '*.drc', '*.rsm', '*.identcache', '*.local', '*.~*'
$Files += Get-ChildItem $Root -Filter 'BarutAliDiag.*.dfm' | ForEach-Object { $_.Name }
foreach ($dir in 'agent', 'icons', 'icons\buttons', 'report', 'docs\screenshots\en', 'docs\screenshots\tr') {
    # Build output left in a folder (e.g. agent .dcu files from a test program) is not shipped
    $Files += Get-ChildItem (Join-Path $Root $dir) -File | Where-Object { $n = $_.Name; -not ($BuildOutput | Where-Object { $n -like $_ }) } | ForEach-Object { "$dir\$($_.Name)" }
}
foreach ($f in $Files) {
    if (-not (Test-Path (Join-Path $Root $f))) { throw "Missing file: $f" }
}

$Name = "BarutAliDiagnosticTool-$Version"
$Dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force $Dist | Out-Null
$Zip = Join-Path $Dist "$Name.zip"
if (Test-Path $Zip) { Remove-Item -Force $Zip }

# Compress-Archive (Windows PowerShell 5.1) writes '\' in entry names, which
# breaks the zip on other tools; entries are written with '/' instead.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($Zip, 'Create')
try {
    foreach ($f in $Files) {
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $archive, (Join-Path $Root $f), $f.Replace('\', '/'), 'Optimal') | Out-Null
    }
} finally {
    $archive.Dispose()
}
Write-Output "Created $Zip ($($Files.Count) files)"

# Same zip under a version-independent name for the releases/latest/download URL.
$StableZip = Join-Path $Dist 'BarutAliDiagnosticTool.zip'
Copy-Item $Zip $StableZip -Force
Write-Output "Created $StableZip"

if ($Verify) {
    $Bds = Join-Path ${env:ProgramFiles(x86)} 'Embarcadero\Studio\37.0'
    $Tmp = Join-Path $env:TEMP "$Name-verify"
    if (Test-Path $Tmp) { Remove-Item -Recurse -Force $Tmp }
    Expand-Archive $Zip $Tmp
    foreach ($Platform in 'Win32', 'Win64') {
        $Out = Join-Path $Tmp "out-$Platform"
        New-Item -ItemType Directory -Force $Out | Out-Null
        $cmd = "call `"$Bds\bin\rsvars.bat`" && msbuild `"$Tmp\BarutAliDiagnosticTool.dproj`" /t:Build /p:Config=Release /p:Platform=$Platform /p:DCC_BplOutput=`"$Out`" /p:DCC_DcpOutput=`"$Out`" /p:DCC_DcuOutput=`"$Out`" /v:minimal /nologo"
        cmd /c $cmd
        if ($LASTEXITCODE -ne 0) { throw "MSBuild $Platform failed ($LASTEXITCODE)" }
        if (-not (Test-Path (Join-Path $Out 'BarutAliDiagnosticTool.bpl'))) { throw "BarutAliDiagnosticTool.bpl ($Platform) was not produced" }
        Write-Output "Verified: zip compiles to $Out\BarutAliDiagnosticTool.bpl"
    }
    Remove-Item -Recurse -Force $Tmp
}
