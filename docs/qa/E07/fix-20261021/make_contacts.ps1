param([string]$CaptureRoot = (Join-Path $PSScriptRoot 'windows'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
# 只拼接本轮截图供逐张核对，不覆盖任何原始 PNG
$taskContactRoot = Join-Path $PSScriptRoot 'contacts'
New-Item -ItemType Directory -Path $taskContactRoot -Force | Out-Null
foreach ($taskViewport in @('390x844-s1.0', '360x800-s1.3')) {
    foreach ($taskScenario in @('unavailable', 'cleanup-only', 'backup-cleanup')) {
        $taskImages = @()
        try {
            foreach ($taskScene in @('authorization', 'privacy-backup', 'privacy-cleanup')) {
                $taskPath = Join-Path $CaptureRoot "$taskScenario-$taskScene-$taskViewport.png"
                $taskImages += [System.Drawing.Image]::FromFile($taskPath)
            }
            $taskWidth = ($taskImages | Measure-Object -Property Width -Sum).Sum
            $taskHeight = ($taskImages | Measure-Object -Property Height -Maximum).Maximum
            $taskBitmap = [System.Drawing.Bitmap]::new([int]$taskWidth, [int]$taskHeight)
            $taskGraphics = [System.Drawing.Graphics]::FromImage($taskBitmap)
            try {
                $taskOffset = 0
                foreach ($taskImage in $taskImages) {
                    $taskGraphics.DrawImageUnscaled($taskImage, $taskOffset, 0)
                    $taskOffset += $taskImage.Width
                }
                $taskBitmap.Save((Join-Path $taskContactRoot "$taskScenario-$taskViewport.png"), [System.Drawing.Imaging.ImageFormat]::Png)
            } finally {
                $taskGraphics.Dispose()
                $taskBitmap.Dispose()
            }
        } finally {
            foreach ($taskImage in $taskImages) { $taskImage.Dispose() }
        }
    }
}
