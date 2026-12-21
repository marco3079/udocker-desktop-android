<#
.SYNOPSIS
  Envia as versões atuais dos scripts e do painel para o tablet via SSH e reinicia o painel.

.EXAMPLE
  .\scripts\atualizar.ps1            # usa o host "tablet" do ~/.ssh/config
  .\scripts\atualizar.ps1 -Destino meu-tablet
#>
param([string]$Destino = 'tablet')
$raiz = Split-Path -Parent $PSScriptRoot
$t = Join-Path $raiz 'tablet'

function Enviar($local, $remoto) {
  # texto: grava uma cópia UTF-8 sem \r (o pipe do PowerShell 5.1 perderia os acentos)
  $tmp = [IO.Path]::GetTempFileName()
  $txt = [IO.File]::ReadAllText($local) -replace "`r", ''
  [IO.File]::WriteAllText($tmp, $txt, (New-Object Text.UTF8Encoding $false))
  try { EnviarBin $tmp $remoto } finally { Remove-Item $tmp }
}
function EnviarBin($local, $remoto) {
  cmd /c "ssh $Destino `"$remoto`" < `"$local`""
  if ($LASTEXITCODE) { throw "falhou: $local" }
}

Write-Host 'Scripts do Termux…'
foreach ($f in 'debian-ligar.sh','debian-desligar.sh','debian-servico.sh','painel-reiniciar.sh') {
  Enviar (Join-Path $t $f) "cat > ~/bin/$f && chmod 755 ~/bin/$f"
}
Write-Host 'Painel (dentro do Debian)…'
Enviar (Join-Path $t 'iniciar-debian.sh') "proot-distro login debian -- sh -c 'cat > /root/iniciar.sh && chmod 755 /root/iniciar.sh'"
foreach ($f in 'painel.py','index.html','manifest.json','sw.js') {
  Enviar (Join-Path $t "painel\$f") "proot-distro login debian -- sh -c 'cat > /root/painel/$f'"
}
Get-ChildItem (Join-Path $t 'painel') -Filter *.png | ForEach-Object {
  EnviarBin $_.FullName "proot-distro login debian -- sh -c 'cat > /root/painel/$($_.Name)'"
}
Write-Host 'Reiniciando o painel…'
ssh $Destino '~/bin/painel-reiniciar.sh'
Start-Sleep 6
$ok = ssh $Destino 'curl -s -m 5 -o /dev/null -w "%{http_code}" 127.0.0.1:8090/api/sistema'
if ($ok -eq '200') { Write-Host 'Painel no ar.' -ForegroundColor Green } else { Write-Warning "Painel respondeu '$ok'. Veja /root/painel.log no Debian." }
