<#
.SYNOPSIS
  Cria um acesso SSH permanente PC -> tablet (porta 8022, só chave) e o atalho "ssh tablet".

.DESCRIPTION
  Gera ~/.ssh/tablet_ed25519 (se não existir), envia a chave pública ao tablet via ADB,
  roda tablet/ssh-setup.sh no Termux e adiciona "Host tablet" ao ~/.ssh/config.
  Depois disso o ADB não é mais necessário.

.EXAMPLE
  .\scripts\configurar-ssh.ps1 -Alvo 192.168.0.10:37123
#>
param([Parameter(Mandatory)] [string]$Alvo, [string]$Nome = 'tablet')
$raiz = Split-Path -Parent $PSScriptRoot
$adb  = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$s    = @('-s', $Alvo)
$ip   = $Alvo.Split(':')[0]
$chave = "$env:USERPROFILE\.ssh\${Nome}_ed25519"

New-Item -ItemType Directory -Force "$env:USERPROFILE\.ssh" | Out-Null
if (-not (Test-Path $chave)) { ssh-keygen -t ed25519 -N '""' -C "pc->$Nome" -f $chave -q }

& $adb connect $Alvo | Out-Null
& $adb @s shell mkdir -p /sdcard/Download/termux-debian
& $adb @s push "$chave.pub" /sdcard/Download/termux-debian/pc.pub | Out-Null
& $adb @s push (Join-Path $raiz 'tablet\ssh-setup.sh') /sdcard/Download/termux-debian/ | Out-Null
& $adb @s shell monkey -p com.termux -c android.intent.category.LAUNCHER 1 | Out-Null
Start-Sleep 2
& $adb @s shell input text 'bash%s/sdcard/Download/termux-debian/ssh-setup.sh'
& $adb @s shell input keyevent 66
& $adb @s shell rm -f /sdcard/Download/termux-debian/pc.pub

$cfg = "$env:USERPROFILE\.ssh\config"
if (-not ((Test-Path $cfg) -and (Select-String -Path $cfg -Pattern "^Host $Nome$" -Quiet))) {
  Add-Content -Path $cfg -Encoding ascii -Value @"

Host $Nome
    HostName $ip
    Port 8022
    IdentityFile ~/.ssh/${Nome}_ed25519
    IdentitiesOnly yes
    ServerAliveInterval 30
    StrictHostKeyChecking accept-new
"@
}
Write-Host 'Aguardando o sshd subir...'
for ($i = 0; $i -lt 20; $i++) {
  Start-Sleep 5
  ssh -o BatchMode=yes -o ConnectTimeout=5 $Nome true 2>$null
  if ($LASTEXITCODE -eq 0) { Write-Host "OK! Agora é só usar: ssh $Nome" -ForegroundColor Green; exit 0 }
}
Write-Warning "Não consegui conectar ainda. Veja /sdcard/Download/termux-debian/ssh-setup.log no tablet."
