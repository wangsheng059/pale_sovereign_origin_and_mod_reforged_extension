# Export the accepted 30 px previews. Keep both first-generation symbols in the original master.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$atlas = Join-Path $PSScriptRoot 'resistances_4x2.png'
if ((Get-FileHash -LiteralPath $atlas).Hash -ne 'FE6EDF716C9C044FC859CF19A73A4F388511458EB9F1D6AFB91FE83111202047') {
    throw 'Unexpected resistance atlas. Verify the crop centers before exporting.'
}
$steelPath = Join-Path $PSScriptRoot 'steel_and_sapphire.png'
$bluePath = Join-Path $PSScriptRoot 'magic_barrier.png'
if ((Get-FileHash -LiteralPath $steelPath).Hash -ne '4C75142D1B8AF7BCCDD37C22CEE92578BA396039E68B0E2795336ADA83B7489B' -or
    (Get-FileHash -LiteralPath $bluePath).Hash -ne '96DC5D2A594B6123CCA29CF328D557116C943DEDDF76FAD2715F0B290DC26E57') {
    throw 'Unexpected shield source.'
}
$steel = [System.Drawing.Bitmap]::new($steelPath)
$barrier = [System.Drawing.Bitmap]::new($bluePath)
$art = [System.Drawing.Bitmap]::new($atlas)
$names = 'physical','magic','fire','ice','thunder','acid','holy','necro'
# Optical centers and square crops. Each crop stays in the transparent gutter.
$centers = @(@(445,444,874),@(627,627,1254),@(1114,223,444),@(1552,222,444),
             @(223,670,430),@(660,665,444),@(1108,664,444),@(1549,664,430))
try {
    for ($i = 0; $i -lt 8; $i++) {
        $x,$y,$size = $centers[$i]
        $src = [System.Drawing.Rectangle]::new(($x - $size / 2), ($y - $size / 2), $size, $size)
        $dst = [System.Drawing.Rectangle]::new(0, 0, 30, 30)
        $image = $art
        if ($i -eq 0) { $image = $steel }
        if ($i -eq 1) {
            $image = $barrier
            $dst = [System.Drawing.Rectangle]::new(1, 1, 28, 28)
        }
        $preview = [System.Drawing.Bitmap]::new(30, 30, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $graphics = [System.Drawing.Graphics]::FromImage($preview)
        try {
            $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
            $graphics.DrawImage($image, $dst, $src, [System.Drawing.GraphicsUnit]::Pixel)
            $preview.Save((Join-Path $PSScriptRoot ($names[$i] + '.png')), [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $graphics.Dispose()
            $preview.Dispose()
        }
    }
} finally {
    $art.Dispose()
    $steel.Dispose()
    $barrier.Dispose()
}
