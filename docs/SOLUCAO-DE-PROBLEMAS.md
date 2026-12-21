# Solução de problemas

### "Bloqueado pelo bloqueador automático" ao ativar a depuração
Samsung One UI 6+: **Configurações → Segurança e privacidade → Bloqueador automático** → desligar.
Religue depois da instalação; o SSH, o boot e o app não dependem da depuração.

### `adb connect` falha com "failed to connect"
O PC ainda não foi pareado. Rode `.\scripts\parear.ps1` e toque em
*Parear dispositivo com código de pareamento* no tablet. A porta de **conexão** muda a cada vez que
a depuração sem fio é religada — o `instalar.ps1` sem `-Alvo` descobre sozinho pela rede.

### O APK não instala tocando no arquivo
O Android barra apps de desenvolvedor não verificado instalados fora da loja.
Instale pelo ADB: `.\scripts\instalar-apk.ps1` (ative a depuração sem fio antes).

### O Debian some depois de um tempo
- Confira se o Termux está **sem restrição** de bateria: Configurações → Apps → Termux → Bateria → *Sem restrições*.
- Android 12+: o *phantom process killer* precisa estar desligado (o `instalar.ps1` já faz):
  ```
  adb shell settings put global settings_enable_monitor_phantom_procs false
  adb shell device_config put activity_manager max_phantom_processes 2147483647
  ```

### Não subiu nada depois do boot
O Termux:Boot só recebe o evento de boot se tiver sido **aberto uma vez** depois de instalado.
Abra o app *Termux:Boot* e reinicie o tablet. Em aparelhos com criptografia, os scripts rodam só
depois do **primeiro desbloqueio**.

### O app mostra "Engine stopped" e "Ligar Debian" não faz nada
- O app precisa da permissão *Executar comandos no ambiente Termux*:
  Configurações → Apps → udocker → Permissões, ou
  `adb shell pm grant local.udocker.painel com.termux.permission.RUN_COMMAND`.
- O Termux precisa de `allow-external-apps = true` em `~/.termux/termux.properties`
  (o `setup.sh` já configura) seguido de `termux-reload-settings`.

### Um container não inicia
Abra **⚙️ Editar configuração** e troque o *modo de execução* para **P2** (padrão do painel) ou **F1**.
Veja a aba **Logs** do container e `/root/painel.log` dentro do Debian.

### Ver logs
| Log | Onde |
|---|---|
| Setup | `/sdcard/Download/termux-debian/setup.log` |
| Supervisor do Debian | `~/debian.log` (Termux) |
| Painel | `/root/painel.log` (Debian) |
| Cada container | `/root/.painel/logs/<id>.log` (Debian) ou aba **Logs** |
