# 윈도에 들어 있는 csc.exe 로 VoiceMask.exe 하나를 만든다. 따로 깔 것이 없다.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
New-Item -ItemType Directory -Force (Join-Path $root 'dist') | Out-Null
$out = Join-Path $root 'dist\VoiceMask.exe'
& $csc /nologo /codepage:65001 /optimize+ /target:winexe /platform:x64 "/out:$out" "/win32icon:$(Join-Path $root 'voice.ico')" `
  /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll (Join-Path $root 'src\*.cs')
if ($LASTEXITCODE -ne 0) { throw "csc $LASTEXITCODE" }
Write-Host $out
