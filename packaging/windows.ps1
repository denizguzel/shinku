# Packages dist/ for Windows, into release/: an installer and a zip to run as it is.
$ErrorActionPreference = 'Stop'
$version = (Get-Item dist/Shinku.exe).VersionInfo.ProductVersion
$release = (New-Item -ItemType Directory -Force release).FullName
Compress-Archive -Path dist/* -DestinationPath "$release/Shinku-$version-windows-x64-portable.zip" -Force
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /Qp "/DVersion=$version" "/O$release" packaging\shinku.iss
if ($LASTEXITCODE) { throw 'The installer did not build' }
