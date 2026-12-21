# Espera o tablet aparecer na depuração sem fio (já pareado) e instala o udocker.apk.
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$apk = Join-Path (Split-Path -Parent $PSScriptRoot) 'android\udocker.apk'
$alvo = $null
for ($i = 0; $i -lt 180 -and -not $alvo; $i++) {
  $l = & $adb mdns services 2>$null | Select-String '_adb-tls-connect' | Select-Object -First 1
  if ($l) { $alvo = ($l.ToString() -split '\s+')[-1] } else { Start-Sleep 5 }
}
if (-not $alvo) { "Tablet não apareceu em 15 min."; exit 1 }
"Tablet em $alvo"
& $adb connect $alvo
Start-Sleep 2
& $adb -s $alvo install -r $apk
& $adb -s $alvo shell pm grant local.udocker.painel com.termux.permission.RUN_COMMAND
& $adb -s $alvo shell pm list packages local.udocker
