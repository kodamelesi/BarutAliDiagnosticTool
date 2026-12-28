# Generates icons\GetItIcon.png (154x154), the image shown in the GetIt catalog:
# the add-in's pulse line on a dark rounded tile.
# Run from any folder:  powershell -ExecutionPolicy Bypass -File icons\make-getit-icon.ps1
Add-Type -AssemblyName System.Drawing

$Size = 154
$Out = Join-Path $PSScriptRoot 'GetItIcon.png'

function Color([string]$hex) { return [System.Drawing.ColorTranslator]::FromHtml($hex) }

function New-RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 2 * $r
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

$bmp = New-Object System.Drawing.Bitmap $Size, $Size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.PixelOffsetMode = 'HighQuality'
$g.Clear([System.Drawing.Color]::Transparent)

# Background tile
$g.FillPath((New-Object System.Drawing.SolidBrush (Color '#171B22')), (New-RoundRect 2 2 150 150 28))

# Same drawing as icons\app-icon.svg (24x24 grid), scaled into the tile
$k = 108 / 24.0
$g.TranslateTransform(23, 23)
$g.ScaleTransform([single]$k, [single]$k)

$frame = New-Object System.Drawing.Pen (Color '#E6EDF3'), ([single]1.6)
$g.DrawPath($frame, (New-RoundRect 1.5 2.5 21 19 4))

$pen = New-Object System.Drawing.Pen (Color '#2FA860'), ([single]1.9)
$pen.LineJoin = 'Round'; $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
$pts = 3,12.5, 7.5,12.5, 10,7, 14,18, 16.5,12.5, 21,12.5
$pf = for ($i = 0; $i -lt $pts.Count; $i += 2) { New-Object System.Drawing.PointF $pts[$i], $pts[$i + 1] }
$g.DrawLines($pen, [System.Drawing.PointF[]]$pf)

$g.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output "Wrote $Out"
