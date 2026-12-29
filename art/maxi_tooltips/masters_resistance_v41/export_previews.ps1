# Extract small previews from the original transparent atlas. No painting or game files.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$atlas = Join-Path $PSScriptRoot 'resistances_4x2.png'
if ((Get-FileHash -LiteralPath $atlas).Hash -ne 'FE6EDF716C9C044FC859CF19A73A4F388511458EB9F1D6AFB91FE83111202047') {
    throw 'Unexpected resistance atlas. Verify the crop centers before exporting.'
}
$art = [System.Drawing.Bitmap]::new($atlas)
$names = 'physical','magic','fire','ice','thunder','acid','holy','necro'
# Optical centers and square crops. Each crop stays in the transparent gutter.
$centers = @(@(221,232,412),@(663,232,412),@(1114,223,444),@(1552,222,444),
             @(223,670,430),@(660,665,444),@(1108,664,444),@(1549,664,430))
try {
    for ($i = 0; $i -lt 8; $i++) {
        $x,$y,$size = $centers[$i]
        $src = [System.Drawing.Rectangle]::new(($x - $size / 2), ($y - $size / 2), $size, $size)
        $dst = [System.Drawing.Rectangle]::new(0, 0, 30, 30)
        $preview = [System.Drawing.Bitmap]::new(30, 30, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $graphics = [System.Drawing.Graphics]::FromImage($preview)
        try {
            $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
            $graphics.DrawImage($art, $dst, $src, [System.Drawing.GraphicsUnit]::Pixel)
            $preview.Save((Join-Path $PSScriptRoot ($names[$i] + '.png')), [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $graphics.Dispose()
            $preview.Dispose()
        }
    }
} finally {
    $art.Dispose()
}
