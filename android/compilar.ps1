# Compila e assina o APK "udocker" sem Gradle (aapt2 + javac + d8 + apksigner).
$ErrorActionPreference = 'Stop'
$aqui = $PSScriptRoot
$sdk  = "$env:LOCALAPPDATA\Android\Sdk"
$bt   = Get-ChildItem "$sdk\build-tools" | Sort-Object Name | Select-Object -Last 1 -Expand FullName
$jar  = Get-ChildItem "$sdk\platforms" | Sort-Object Name | Select-Object -Last 1 | ForEach-Object { Join-Path $_.FullName 'android.jar' }
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
$b = Join-Path $aqui 'build'
Remove-Item -Recurse -Force $b -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$b\gen","$b\obj","$b\dex" | Out-Null

function Invoke-Passo($exe) { & $exe @args; if ($LASTEXITCODE) { throw "falhou: $exe $args" } }

"1/6 recursos";  Invoke-Passo "$bt\aapt2.exe" compile --dir "$aqui\res" -o "$b\res.zip"
"2/6 link";      Invoke-Passo "$bt\aapt2.exe" link -o "$b\base.apk" -I $jar --manifest "$aqui\AndroidManifest.xml" "$b\res.zip" `
                   --java "$b\gen" --min-sdk-version 30 --target-sdk-version 35 --version-code 2 --version-name 1.1
"3/6 javac";     $fontes = (Get-ChildItem -Recurse "$aqui\src","$b\gen" -Filter *.java).FullName
                 Invoke-Passo javac -nowarn --release 11 -cp $jar -d "$b\obj" @fontes
"4/6 d8";        $classes = (Get-ChildItem -Recurse "$b\obj" -Filter *.class).FullName
                 Invoke-Passo "$bt\d8.bat" --lib $jar --min-api 30 --release --output "$b\dex" @classes
"5/6 empacotar"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$z = [System.IO.Compression.ZipFile]::Open("$b\base.apk", 'Update')
[System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, "$b\dex\classes.dex", 'classes.dex') | Out-Null
$z.Dispose()
Invoke-Passo "$bt\zipalign.exe" -f -p 4 "$b\base.apk" "$b\alinhado.apk"

"6/6 assinar"
$ks = Join-Path $aqui "udocker.keystore"
$senha = if ($env:UDOCKER_KS_SENHA) { $env:UDOCKER_KS_SENHA } else { "udocker" }   # defina UDOCKER_KS_SENHA para usar a sua
if (-not (Test-Path $ks)) {
  Invoke-Passo keytool -genkeypair -keystore $ks -storepass $senha -keypass $senha -alias udocker -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=udocker painel" 2>$null
}
Invoke-Passo "$bt\apksigner.bat" sign --ks $ks --ks-pass "pass:$senha" --key-pass "pass:$senha" --out "$aqui\udocker.apk" "$b\alinhado.apk"
Invoke-Passo "$bt\apksigner.bat" verify "$aqui\udocker.apk"
"APK pronto: $aqui\udocker.apk ($([math]::Round((Get-Item "$aqui\udocker.apk").Length/1KB)) KB)"




