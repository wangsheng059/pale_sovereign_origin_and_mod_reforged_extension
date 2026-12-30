param([ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Name="client",[switch]$BarOnly,[switch]$Stream)
$ErrorActionPreference = 'Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../dist/candidate_game'))
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class FactionClient {
    [StructLayout(LayoutKind.Sequential)]
    public struct Bounds {public int l,t,r,b;}
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd,out Bounds rect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr dc, uint flags);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
}
'@
function Test-BlankBattleFrame([Drawing.Bitmap]$Image) {
    $lo=255
    $hi=0
    for($x=200;$x -lt $Image.Width-200;$x+=65){
        for($y=110;$y -lt $Image.Height-110;$y+=55){
            $c=[int]$Image.GetPixel($x,$y).G
            $lo=[Math]::Min($lo,$c)
            $hi=[Math]::Max($hi,$c)
        }
    }
    return ($hi-$lo -lt 30)
}
function Save-CandidateClientFrame {
    param([Parameter(Mandatory=$true)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Name)
    $game=@(Get-Process -Name 'bb-launcher-gog' | Where-Object {
        $_.MainWindowHandle -ne 0 -and $_.Path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)
    })
    if ($game.Count -ne 1) { throw 'Expected a single candidate game client.' }
    $original=[FactionClient]::SetThreadDpiAwarenessContext([IntPtr](-4))
    try {
        $rect=New-Object 'FactionClient+Bounds'
        $window=$game[0].MainWindowHandle
        if (![FactionClient]::GetClientRect($window,[ref]$rect)) {throw 'No client rectangle.'}
        $bmp=New-Object System.Drawing.Bitmap($rect.r,$rect.b)
        try {
            $graphics=[Drawing.Graphics]::FromImage($bmp)
            $dc=$graphics.GetHdc()
            try {if (![FactionClient]::PrintWindow($window,$dc,3)){throw 'PrintWindow failed.'}}
            finally {$graphics.ReleaseHdc($dc);$graphics.Dispose()}
            if (($Stream -or $Name.StartsWith('g174')) -and (Test-BlankBattleFrame $bmp)) {
                throw 'The isolated game client returned a blank frame.'
            }
            $dir=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../dist/faction_refs'))
            [IO.Directory]::CreateDirectory($dir) | Out-Null
            $file=Join-Path $dir ($Name+'.png')
            if ($BarOnly) {
                $crop=New-Object System.Drawing.Rectangle(0,0,$rect.r,[Math]::Min(105,$rect.b))
                $frame=$bmp.Clone($crop,$bmp.PixelFormat)
                try {$frame.Save($file,[Drawing.Imaging.ImageFormat]::Png)}
                finally {$frame.Dispose()}
            }
            else {$bmp.Save($file,[Drawing.Imaging.ImageFormat]::Png)}
            Get-Item -LiteralPath $file | Select-Object Name,Length
        }
        finally {$bmp.Dispose()}
    }
    finally { [FactionClient]::SetThreadDpiAwarenessContext($original) | Out-Null }

}

if (!$Stream) {
    Save-CandidateClientFrame -Name $Name
    return
}
# One process per screen survey. Confirm only after the bitmap has been saved.
while ($null -ne ($key=[Console]::ReadLine())) {
    if (!$key) { break }
    try {
        if ($key -cnotmatch '^g180_[a-zA-Z0-9_-]+$') { throw 'Invalid screen name.' }
        $frame = Save-CandidateClientFrame -Name $key
        [Console]::WriteLine("OK $key " + $frame.Length)
    }
    catch {
        [Console]::WriteLine("ERROR " + $_.Exception.Message)
    }
    [Console]::Out.Flush()
}
