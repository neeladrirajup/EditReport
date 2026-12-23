param([string]$ToolsRoot='C:\workspace\EditReportTools')
$ErrorActionPreference='Stop'
$t=(Resolve-Path -LiteralPath $ToolsRoot).Path
$s=Join-Path $PSScriptRoot 'app\src\main'
$j="$t\jdk17\bin"
$b="$t\sdk\build-tools\35.0.0"
$android="$t\sdk\platforms\android-35\android.jar"
$key="$t\user\debug.keystore"
$sign="$b\lib\apksigner.jar"
$work=Join-Path $PSScriptRoot ('build\preview-'+[guid]::NewGuid().ToString('N'))
function Invoke-AndroidTool { $exe,$params=$args; & $exe @params; if ($LASTEXITCODE -ne 0) {throw "$exe failed"} }
if (!(Test-Path -LiteralPath $key)) {throw 'Original signing key missing. Keep the existing app installed.'}
New-Item -ItemType Directory -Path "$work\classes" -Force | Out-Null
Push-Location $work
try {
    $manifest=Get-Content "$s\AndroidManifest.xml" -Raw
    $manifest.Replace(('$'+'{appLabel}'),'FinalTake').Replace('<manifest ','<manifest package="com.neelpenmetsa.editreport.preview" android:versionName="2.0.5-ui.10" android:versionCode="10" ') | Set-Content AndroidManifest.xml -Encoding utf8
    Invoke-AndroidTool "$b\aapt2.exe" compile --dir "$s\res" -o res.zip
    Invoke-AndroidTool "$b\aapt2.exe" link -I $android --manifest AndroidManifest.xml --min-sdk-version 26 --target-sdk-version 35 -A "$s\assets" -o unsigned.apk res.zip
    $pkg="$s\java\com\neelpenmetsa\editreport"
    Invoke-AndroidTool "$j\javac.exe" -encoding UTF-8 -source 8 -target 8 -classpath $android -d classes "$pkg\MainActivity.java" "$pkg\TakeStore.java"
    Invoke-AndroidTool "$j\jar.exe" cf app.jar -C classes .
    Invoke-AndroidTool "$j\java.exe" -cp "$b\lib\d8.jar" com.android.tools.r8.D8 --lib $android --min-api 26 --output . app.jar
    Invoke-AndroidTool "$b\aapt.exe" add unsigned.apk classes.dex
    Invoke-AndroidTool "$b\zipalign.exe" -f 4 unsigned.apk aligned.apk
    Invoke-AndroidTool "$j\java.exe" -jar $sign sign --ks $key --ks-pass pass:android --v4-signing-enabled false --out signed.apk aligned.apk
    $cert=Invoke-AndroidTool "$j\java.exe" -jar $sign verify --print-certs signed.apk
    if (!($cert -match '5927ee121a1980493156a70bc0d3cc39b720fcd6d328858189473893b58a828d')) {throw 'Wrong signing certificate for preview 8'}
    Invoke-AndroidTool "$b\zipalign.exe" -c 4 signed.apk
    Invoke-AndroidTool "$j\jar.exe" xf signed.apk assets/EditReport.html
    if((Get-FileHash assets/EditReport.html).Hash -ne (Get-FileHash "$s\assets\EditReport.html").Hash){throw 'HTML verification failed'}
    Copy-Item signed.apk "$PSScriptRoot\FinalTake-2.0.5-ui.10.apk"
    Write-Output "Verified $PSScriptRoot\FinalTake-2.0.5-ui.10.apk"
} finally {Pop-Location}
