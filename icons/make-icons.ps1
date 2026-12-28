# Draws the BarutAli Diagnostic Tool icon (a pulse line in a rounded frame) and
# writes the files embedded by DiagToolIcons.rc:
#   AppDark.ico / AppLight.ico  menu icon (16/24/32) for dark / light IDE themes
#   AppSplash24.bmp / AppAbout48.bmp  splash screen and About box tiles
#   app-icon.svg  report header logo (uses currentColor)
# After running it, rebuild the resources: brcc32 -foDiagToolIcons.res DiagToolIcons.rc
Add-Type -AssemblyName System.Drawing
$Pulse = '#2FA860'
# Pulse polyline on a 24x24 grid
$PulsePts = 3,12.5, 7.5,12.5, 10,7, 14,18, 16.5,12.5, 21,12.5

function Draw([int]$N, [string]$Ink, [bool]$Tile) {
  $b = New-Object Drawing.Bitmap $N, $N, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
  if ($Tile) { $g.Clear([Drawing.ColorTranslator]::FromHtml('#171B22')) }
  $k = $N / 24.0
  $g.ScaleTransform([single]$k, [single]$k)
  $w = [Math]::Max(1.6, 1.3 * 16 / $N * 1.25)
  $frame = New-Object Drawing.Pen ([Drawing.ColorTranslator]::FromHtml($Ink)), ([single]$w)
  $path = New-Object Drawing.Drawing2D.GraphicsPath
  $r = 4.0; $x = 1.5; $y = 2.5; $ww = 21.0; $hh = 19.0
  $path.AddArc($x, $y, 2 * $r, 2 * $r, 180, 90); $path.AddArc($x + $ww - 2 * $r, $y, 2 * $r, 2 * $r, 270, 90)
  $path.AddArc($x + $ww - 2 * $r, $y + $hh - 2 * $r, 2 * $r, 2 * $r, 0, 90); $path.AddArc($x, $y + $hh - 2 * $r, 2 * $r, 2 * $r, 90, 90)
  $path.CloseFigure()
  if (-not $Tile) { $g.DrawPath($frame, $path) }
  $pen = New-Object Drawing.Pen ([Drawing.ColorTranslator]::FromHtml($Pulse)), ([single]($w * 1.15))
  $pen.LineJoin = 'Round'; $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
  $pt = for ($i = 0; $i -lt $PulsePts.Count; $i += 2) { New-Object Drawing.PointF $PulsePts[$i], $PulsePts[$i + 1] }
  $g.DrawLines($pen, [Drawing.PointF[]]$pt)
  $g.Dispose(); $b
}

function SaveIco([string]$File, [string]$Ink) {
  $sizes = 16, 24, 32; $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
  $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count); $off = 6 + 16 * $sizes.Count
  foreach ($n in $sizes) { $mask = [int][Math]::Ceiling($n / 32) * 4 * $n; $len = 40 + $n * $n * 4 + $mask
    $w.Write([byte]$n); $w.Write([byte]$n); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([int]$len); $w.Write([int]$off); $off += $len }
  foreach ($n in $sizes) { $b = Draw $n $Ink $false; $mask = [int][Math]::Ceiling($n / 32) * 4 * $n
    $w.Write([int]40); $w.Write([int]$n); $w.Write([int](2 * $n)); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([int]0); $w.Write([int]($n * $n * 4 + $mask)); 1..4 | ForEach-Object { $w.Write([int]0) }
    for ($y = $n - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $n; $x++) { $w.Write([int]$b.GetPixel($x, $y).ToArgb()) } }
    $w.Write((New-Object byte[] $mask)); $b.Dispose() }
  [IO.File]::WriteAllBytes((Join-Path $PSScriptRoot $File), $ms.ToArray())
}

# 24-bit tile with rounded corners; the bottom-left pixel (white) is the transparent color.
function SaveTile([string]$File, [int]$N) {
  $b = Draw $N '#F1F3F5' $true; $o = New-Object Drawing.Bitmap $N, $N, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $r = $N / 8.0
  for ($y = 0; $y -lt $N; $y++) { for ($x = 0; $x -lt $N; $x++) {
    $dx = [Math]::Max(0, [Math]::Max($r - $x - 0.5, $x + 0.5 - ($N - $r))); $dy = [Math]::Max(0, [Math]::Max($r - $y - 0.5, $y + 0.5 - ($N - $r)))
    $c = if ($dx * $dx + $dy * $dy -gt $r * $r) { [Drawing.Color]::White } else { $b.GetPixel($x, $y) }
    $o.SetPixel($x, $y, $c) } }
  $o.Save((Join-Path $PSScriptRoot $File), [Drawing.Imaging.ImageFormat]::Bmp)
}

SaveIco 'AppDark.ico' '#F1F3F5'
SaveIco 'AppLight.ico' '#171B22'
SaveTile 'AppSplash24.bmp' 24
SaveTile 'AppAbout48.bmp' 48
$svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke-linecap="round" stroke-linejoin="round">' +
  '<rect x="1.5" y="2.5" width="21" height="19" rx="4" stroke="currentColor" stroke-width="1.6"/>' +
  '<path d="M3 12.5h4.5L10 7l4 11 2.5-5.5H21" stroke="' + $Pulse + '" stroke-width="1.9"/></svg>'
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'app-icon.svg'), $svg)
