# 自制几何测试图片，仅含图形和测试标识，不使用设计稿或用户照片
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$fixtureRoot = Join-Path $PSScriptRoot 'fixtures'
New-Item -ItemType Directory -Force -Path $fixtureRoot | Out-Null
foreach ($sceneName in @('landscape', 'shapes')) {
    $bitmap = [System.Drawing.Bitmap]::new(720, 480)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.Clear([System.Drawing.Color]::FromArgb(233, 247, 249))
    $teal = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(13, 148, 136))
    $orange = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(251, 146, 60))
    $dark = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(23, 33, 51))
    if ($sceneName -eq 'landscape') {
        $graphics.FillEllipse($orange, 500, 45, 110, 110)
        $graphics.FillPolygon($teal, [System.Drawing.Point[]]@([System.Drawing.Point]::new(0, 380), [System.Drawing.Point]::new(260, 130), [System.Drawing.Point]::new(550, 380)))
        $graphics.FillRectangle($teal, 0, 380, 720, 100)
    } else {
        $graphics.FillEllipse($teal, 80, 80, 260, 260)
        $graphics.FillRectangle($orange, 410, 100, 220, 250)
    }
    $font = [System.Drawing.Font]::new('Arial', 24, [System.Drawing.FontStyle]::Bold)
    $graphics.DrawString("E01 QA - $sceneName", $font, $dark, 25, 420)
    $bitmap.Save((Join-Path $fixtureRoot "e01-$sceneName.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $font.Dispose()
    $teal.Dispose()
    $orange.Dispose()
    $dark.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
}
Get-ChildItem -LiteralPath $fixtureRoot -File | Get-FileHash -Algorithm SHA256
