# Gera os ícones PNG do app udocker (painel) com System.Drawing.
Add-Type -AssemblyName System.Drawing
$raiz = Split-Path -Parent $PSScriptRoot
$dest = Join-Path $raiz 'tablet\painel'

function Desenhar([int]$tam, [string]$arquivo, [bool]$maskable, [bool]$soFrente = $false) {
  $bmp = New-Object System.Drawing.Bitmap $tam, $tam
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
  $g.Clear([System.Drawing.Color]::Transparent)
  $rect = New-Object System.Drawing.RectangleF 0, 0, $tam, $tam
  $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush $rect, ([System.Drawing.Color]::FromArgb(255,0x3d,0x86,0xff)), ([System.Drawing.Color]::FromArgb(255,0x16,0x46,0xc4)), 45
  if ($soFrente) {
    # frente do ícone adaptativo do Android: só o cubo, fundo transparente, dentro da zona segura (66/108)
    $escala = $tam * 0.44 / 24; $off = $tam * 0.28
  } elseif ($maskable) {
    $g.FillRectangle($grad, $rect)
    $escala = $tam * 0.50 / 24; $off = $tam * 0.25
  } else {
    $r = $tam * 0.22; $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc(0, 0, 2*$r, 2*$r, 180, 90); $p.AddArc($tam-2*$r, 0, 2*$r, 2*$r, 270, 90)
    $p.AddArc($tam-2*$r, $tam-2*$r, 2*$r, 2*$r, 0, 90); $p.AddArc(0, $tam-2*$r, 2*$r, 2*$r, 90, 90); $p.CloseFigure()
    $g.FillPath($grad, $p)
    $escala = $tam * 0.62 / 24; $off = $tam * 0.19
  }
  $pt = { param($x,$y) New-Object System.Drawing.PointF ($off + $x*$escala), ($off + $y*$escala) }
  # faces do cubo (topo mais claro)
  $topo = [System.Drawing.PointF[]]@((& $pt 3 8), (& $pt 12 3), (& $pt 21 8), (& $pt 12 13))
  $esq  = [System.Drawing.PointF[]]@((& $pt 3 8), (& $pt 12 13), (& $pt 12 21), (& $pt 3 16))
  $dir  = [System.Drawing.PointF[]]@((& $pt 12 13), (& $pt 21 8), (& $pt 21 16), (& $pt 12 21))
  $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(110,255,255,255))), $topo)
  $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(45,255,255,255))), $esq)
  $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(20,255,255,255))), $dir)
  $caneta = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), ([float](1.7*$escala))
  $caneta.LineJoin = 'Round'; $caneta.StartCap = 'Round'; $caneta.EndCap = 'Round'
  $g.DrawPolygon($caneta, [System.Drawing.PointF[]]@((& $pt 12 3), (& $pt 21 8), (& $pt 21 16), (& $pt 12 21), (& $pt 3 16), (& $pt 3 8)))
  $g.DrawLines($caneta, [System.Drawing.PointF[]]@((& $pt 3 8), (& $pt 12 13), (& $pt 21 8)))
  $g.DrawLine($caneta, (& $pt 12 13), (& $pt 12 21))
  $saida = if ([IO.Path]::IsPathRooted($arquivo)) { $arquivo } else { Join-Path $dest $arquivo }
  New-Item -ItemType Directory -Force (Split-Path $saida) | Out-Null
  $bmp.Save($saida, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
}
Desenhar 192 'icon-192.png' $false
Desenhar 512 'icon-512.png' $false
Desenhar 512 'icon-maskable.png' $true
Desenhar 180 'apple-touch-icon.png' $false
# app Android
$res = Join-Path $raiz 'android\res'
Desenhar 432 (Join-Path $res 'mipmap-xxxhdpi\ic_fg.png') $false $true
"ok"
