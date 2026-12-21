<#
.SYNOPSIS
  Pareia o PC com o tablet pela Depuração sem fio (código de 6 dígitos).

.DESCRIPTION
  Abra no tablet: Opções do desenvolvedor > Depuração sem fio > "Parear dispositivo com código".
  O script detecta o popup pela rede (mDNS) e pede o código. Só é preciso parear uma vez.
#>
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (-not (Test-Path $adb)) { $adb = (Get-Command adb).Source }
Write-Host "No tablet: Depuracao sem fio > 'Parear dispositivo com codigo de pareamento'..." -ForegroundColor Yellow
$alvo = $null
for ($i = 0; $i -lt 150 -and -not $alvo; $i++) {
  $l = & $adb mdns services | Select-String '_adb-tls-pairing' | Select-Object -First 1
  if ($l) { $alvo = ($l.ToString() -split '\s+')[-1] } else { Start-Sleep 2 }
}
if (-not $alvo) { Write-Host 'Nao encontrei o popup de pareamento em 5 minutos.' -ForegroundColor Red; exit 1 }
Write-Host "Popup encontrado em $alvo. Digite o codigo de 6 digitos que aparece no tablet:" -ForegroundColor Green
& $adb pair $alvo
Start-Sleep 2
$c = & $adb mdns services | Select-String '_adb-tls-connect' | Select-Object -First 1
if ($c) { $end = ($c.ToString() -split '\s+')[-1]; & $adb connect $end; Write-Host "Conectado. Use: .\scripts\instalar.ps1 -Alvo $end" -ForegroundColor Green }
