<#
.SYNOPSIS
  Instalação completa no tablet via ADB: Termux (+Boot, API, Widget), Debian, udocker, painel e app.

.PARAMETER Alvo
  Endereço ADB do tablet (ip:porta), como aparece em "Depuração sem fio". Ex.: 192.168.0.10:37123
  Se omitido, o primeiro aparelho encontrado por mDNS é usado.

.PARAMETER SemApp
  Não instala o app Android "udocker" (android/udocker.apk).

.EXAMPLE
  .\scripts\instalar.ps1 -Alvo 192.168.0.10:37123
#>
param([string]$Alvo, [switch]$SemApp)
$ErrorActionPreference = 'Continue'
$raiz = Split-Path -Parent $PSScriptRoot
$adb  = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (-not (Test-Path $adb)) { $adb = (Get-Command adb -ErrorAction SilentlyContinue).Source }
if (-not $adb) { throw 'adb não encontrado. Instale o Android SDK Platform-Tools.' }
$cache = Join-Path $raiz 'apks'
New-Item -ItemType Directory -Force $cache | Out-Null

function Passo($n, $t) { Write-Host "`n[$n/6] $t" -ForegroundColor Cyan }

# ---------------------------------------------------------------- conexão
if (-not $Alvo) {
  $l = & $adb mdns services | Select-String '_adb-tls-connect' | Select-Object -First 1
  if (-not $l) { throw 'Nenhum tablet encontrado. Ative a Depuração sem fio e pareie (scripts\parear.ps1).' }
  $Alvo = ($l.ToString() -split '\s+')[-1]
}
& $adb connect $Alvo | Out-Host
$s = @('-s', $Alvo)
if ((& $adb @s get-state) -ne 'device') { throw "Tablet $Alvo não está conectado no ADB." }
$abi = (& $adb @s shell getprop ro.product.cpu.abi).Trim()
$sdk = [int](& $adb @s shell getprop ro.build.version.sdk).Trim()
Write-Host "Aparelho: $(& $adb @s shell getprop ro.product.model)  ABI: $abi  SDK: $sdk"

# ---------------------------------------------------------------- 1. apps Termux
Passo 1 'Baixando e instalando Termux, Termux:Boot, Termux:API e Termux:Widget (GitHub oficial)'
foreach ($r in 'termux-app','termux-boot','termux-api','termux-widget') {
  $rel = Invoke-RestMethod "https://api.github.com/repos/termux/$r/releases/latest" -Headers @{ 'User-Agent' = 'tablet-udocker' }
  $a = $rel.assets | Where-Object { $_.name -like '*.apk' }
  $pick = $a | Select-Object -First 1
  if ($r -eq 'termux-app') {
    $pick = $a | Where-Object { $_.name -like "*$abi*" } | Select-Object -First 1
    if (-not $pick) { $pick = $a | Where-Object { $_.name -like '*universal*' } | Select-Object -First 1 }
  }
  $dest = Join-Path $cache $pick.name
  if (-not (Test-Path $dest)) { Write-Host "  baixando $($pick.name)"; Invoke-WebRequest $pick.browser_download_url -OutFile $dest -UseBasicParsing }
  Write-Host "  instalando $($pick.name)"
  & $adb @s install -r -g $dest | Out-Null
}

# ---------------------------------------------------------------- 2. ajustes do Android
Passo 2 'Liberando o Termux de restrições de bateria e do phantom process killer'
& $adb @s shell dumpsys deviceidle whitelist +com.termux | Out-Null
foreach ($p in 'com.termux','com.termux.boot','com.termux.api') { & $adb @s shell cmd appops set $p RUN_ANY_IN_BACKGROUND allow }
& $adb @s shell settings put global settings_enable_monitor_phantom_procs false
& $adb @s shell device_config set_sync_disabled_for_tests persistent
& $adb @s shell device_config put activity_manager max_phantom_processes 2147483647
foreach ($perm in 'READ_EXTERNAL_STORAGE','WRITE_EXTERNAL_STORAGE') { & $adb @s shell pm grant com.termux "android.permission.$perm" 2>$null }
if ($sdk -ge 33) { foreach ($p in 'com.termux','com.termux.api') { & $adb @s shell pm grant $p android.permission.POST_NOTIFICATIONS 2>$null } }

# ---------------------------------------------------------------- 3. Termux:Boot
Passo 3 'Abrindo o Termux:Boot uma vez (obrigatório para receber o evento de boot)'
& $adb @s shell monkey -p com.termux.boot -c android.intent.category.LAUNCHER 1 | Out-Null
Start-Sleep 3

# ---------------------------------------------------------------- 4. arquivos
Passo 4 'Copiando os scripts para /sdcard/Download/termux-debian'
& $adb @s shell mkdir -p /sdcard/Download/termux-debian/painel
Get-ChildItem (Join-Path $raiz 'tablet') -File | ForEach-Object { & $adb @s push $_.FullName /sdcard/Download/termux-debian/ | Out-Null }
Get-ChildItem (Join-Path $raiz 'tablet\painel') -File | ForEach-Object { & $adb @s push $_.FullName /sdcard/Download/termux-debian/painel/ | Out-Null }

# ---------------------------------------------------------------- 5. setup dentro do Termux
Passo 5 'Rodando o setup no Termux (Debian + udocker + painel) — leva de 5 a 20 min'
& $adb @s shell monkey -p com.termux -c android.intent.category.LAUNCHER 1 | Out-Null
Start-Sleep 25                                           # bootstrap do Termux na 1ª abertura
& $adb @s shell input text 'bash%s/sdcard/Download/termux-debian/setup.sh'
& $adb @s shell input keyevent 66
$fim = (Get-Date).AddMinutes(30)
do {
  Start-Sleep 15
  $log = & $adb @s shell tail -n 1 /sdcard/Download/termux-debian/setup.log 2>$null
  Write-Host "  … $log"
} until ($log -match 'FIM-OK' -or (Get-Date) -gt $fim)
if ($log -notmatch 'FIM-OK') { Write-Warning 'O setup não confirmou o fim. Veja /sdcard/Download/termux-debian/setup.log' }

# ---------------------------------------------------------------- 6. app
Passo 6 'App Android "udocker"'
$apk = Join-Path $raiz 'android\udocker.apk'
if ($SemApp) { Write-Host '  pulado (-SemApp)' }
elseif (-not (Test-Path $apk)) { Write-Host '  android\udocker.apk não existe — rode android\compilar.ps1 ou baixe da página de Releases.' }
else {
  & $adb @s install -r $apk | Out-Host
  & $adb @s shell pm grant local.udocker.painel com.termux.permission.RUN_COMMAND
}
Write-Host "`nPronto. Para acesso sem ADB, rode: .\scripts\configurar-ssh.ps1 -Alvo $Alvo" -ForegroundColor Green
