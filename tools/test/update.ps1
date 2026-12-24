# Lets a Shinku.exe update itself to a made-up release that holds PACKAGE, and checks that a package
# with a wrong checksum changes nothing. An installed copy must also show the new version in Windows.
param([string]$Exe, [string]$Package)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path $Exe).Path
$work = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "shinku-update-$([guid]::NewGuid())")).FullName
$name = 'Shinku-99.0.0-windows-x64-portable.zip'
Copy-Item $Package "$work/$name"
function Update-Shinku([string]$Hash) {
    [IO.File]::WriteAllText("$work/SHA256SUMS", "$Hash  $name`n")
    $run = Start-Process $exe -ArgumentList "C:\ --update 99.0.0 `"$(([uri]$work).AbsoluteUri)`"" -PassThru -RedirectStandardError "$work/err.txt"
    $null = $run.Handle
    if (!$run.WaitForExit(60000)) { $run.Kill(); throw 'The update did not end' }
    $run.ExitCode
}
$born = (Get-Item $exe).CreationTimeUtc
if ((Update-Shinku ('0' * 64)) -ne 1 -or (Get-Item $exe).CreationTimeUtc -ne $born) { throw 'A wrong checksum was accepted' }
if ((Update-Shinku (Get-FileHash $Package -Algorithm SHA256).Hash.ToLower()) -ne 0) { throw "No update: $(Get-Content "$work/err.txt")" }
if (!(Test-Path "$exe.update-old") -or (Test-Path "$exe.update")) { throw 'The old version is not aside, or the download is left over' }
Remove-Item "$exe.update-old"
$old = Start-Process $exe -ArgumentList '--version' -PassThru -Wait -RedirectStandardOutput "$work/version.txt"
if ($old.ExitCode -or (Get-Content "$work/version.txt") -notmatch '^\d+\.\d+\.\d+$') { throw 'The new version does not start' }
if (Test-Path (Join-Path (Split-Path $exe) 'unins000.exe')) {
    $entry = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{6F0B0C1E-5B0B-4B43-9C0A-3D2A6C7E51F4}_is1'
    if ($entry.DisplayVersion -ne '99.0.0' -or $entry.DisplayName -ne 'Shinku 99.0.0') { throw "Installed apps shows $($entry.DisplayName) $($entry.DisplayVersion)" }
}
Remove-Item -Recurse $work
Write-Host "ok: $exe updated itself"
