# Tests what src/system/remove.c does with real folders and the real Recycle Bin. It runs only on the
# machines of GitHub Actions, which are thrown away afterwards, and never on somebody's PC.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'This test uses the real Recycle Bin. It runs only in GitHub Actions.' }
$root = Join-Path $env:RUNNER_TEMP 'removal'
$null = New-Item -ItemType Directory $root
$exe = Join-Path $root 'removal.exe'
clang -O2 -std=c23 -Wall -Wextra -Werror -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS `
    tools/test/removal.c src/system/remove.c src/system/protect.c src/system/recycle.c -o $exe -lole32 -lshell32 -luuid '-Wl,/entry:wmainCRTStartup,/subsystem:console'
if ($LASTEXITCODE) { throw 'The test program does not compile' }
$done, $changed, $noBin, $inUse, $denied, $online, $failed, $protected = 0..7
$problems = @()

function Folder($name) {
    $path = "$root\$name"
    $null = New-Item -ItemType Directory "$path\sub"
    Set-Content -LiteralPath "$path\sub\a.txt" ('x' * 5000)
    Set-Content -LiteralPath "$path\b.txt" 'y'
    $path
}
# How many folders of this test are in the Recycle Bin.
function InBin {
    $bin = (New-Object -ComObject Shell.Application).Namespace(10)
    @($bin.Items() | Where-Object { "$($_.ExtendedProperty('System.Recycle.DeletedFrom'))".StartsWith($root) }).Count
}
# What removal.exe answers. A window with a question would keep it waiting, which is a failure.
function Ask($program, $path, $mode) {
    $start = New-Object Diagnostics.ProcessStartInfo $program
    $start.ArgumentList.Add($path); $start.ArgumentList.Add($mode)
    $start.RedirectStandardOutput = $true
    $run = [Diagnostics.Process]::Start($start)
    if (!$run.WaitForExit(30000)) { $run.Kill(); return 'it waits for an answer' }
    [int]$run.StandardOutput.ReadToEnd()
}
function There($path) { [IO.Directory]::Exists("\\?\$path") -or [IO.File]::Exists("\\?\$path") }
function Expect($name, $ok, $detail) {
    Write-Host "$(if ($ok) { 'ok  ' } else { 'FAIL' }) $name $detail"
    if (!$ok) { $script:problems += $name }
}

# These only ask. Nothing here is ever handed to the part that removes.
$null = New-Item -ItemType Junction "$root\to-windows" -Target $env:SystemRoot
$drive = $env:SystemDrive
$stay = "$drive\", "$drive\Windows", "$drive\Windows\System32", "$drive\Windows\Temp", "$drive\Windows\SoftwareDistribution", "$root\to-windows\Temp", "$root\to-windows\System32\drivers",
    $env:ProgramFiles, "$env:ProgramFiles\Common Files", ${env:ProgramFiles(x86)}, $env:ProgramData, "$env:ProgramData\Microsoft", "$drive\Users", "$drive\Users\Public",
    $env:USERPROFILE, "$env:USERPROFILE\Desktop", "$env:USERPROFILE\Documents", "$env:USERPROFILE\AppData", $env:LOCALAPPDATA, $env:APPDATA, $env:TEMP, (Get-Location).Path,
    [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), "$drive\progra~1", "$drive\WINDOWS\system32", '\\localhost\c$\Windows', "$drive\does\not\exist"
foreach ($path in $stay) { Expect "stays: $path" ((Ask $exe $path check) -eq 1) }
$ours = Folder 'ours'
Expect 'an ordinary folder may go' ((Ask $exe $ours check) -eq 0)
$null = New-Item -ItemType Directory -Force "$env:LOCALAPPDATA\shinku-test\cache"
Expect 'so may a cache in AppData' ((Ask $exe "$env:LOCALAPPDATA\shinku-test\cache" check) -eq 0)

$p = Folder 'wrong'
$r = Ask $exe $p wrong
Expect 'another folder at the path stays' ($r -eq $changed -and (There "$p\b.txt")) "($r)"

$p = Folder 'bin'
$r = Ask $exe $p bin
Expect 'a folder goes to the bin' ($r -eq $done -and !(There $p) -and (InBin) -eq 1) "($r, $(InBin) in the bin)"

$p = Folder 'Önbellek şüphesi 漢字'
$r = Ask $exe $p bin
Expect 'so does one with other letters' ($r -eq $done -and !(There $p) -and (InBin) -eq 2) "($r, $(InBin) in the bin)"

$keep = Folder 'keep'
$p = Folder 'forever'
$null = New-Item -ItemType Junction "$p\link" -Target $keep
(Get-Item "$p\b.txt").IsReadOnly = $true
$r = Ask $exe $p forever
Expect 'for good skips the bin and leaves what a link leads to' ($r -eq $done -and !(There $p) -and (There "$keep\sub\a.txt") -and (InBin) -eq 2) "($r)"

$null = New-Item -ItemType Junction "$root\link" -Target $keep
$r = Ask $exe "$root\link" forever
Expect 'a link in place of the folder stays' ($r -eq $changed -and (There "$keep\b.txt")) "($r)"

$p = Folder 'online'
[IO.File]::SetAttributes("$p\sub\a.txt", [IO.FileAttributes]::Offline)
$r = Ask $exe $p forever
Expect 'online-only files keep the folder' ($r -eq $online -and (There "$p\b.txt") -and (There "$p\sub\a.txt")) "($r)"

$p = Folder 'busy'
$file = [IO.File]::Open("$p\sub\a.txt", 'Open', 'Read', 'None')
$r = Ask $exe $p bin
Expect 'a file in use keeps the folder out of the bin' ($r -eq $inUse -and (There "$p\sub\a.txt")) "($r)"
$r = Ask $exe $p forever
Expect 'for good names files in use' ($r -eq $inUse -and (There "$p\sub\a.txt")) "($r)"
$file.Close()

# A program that works in the folder keeps it too.
$p = Folder 'cwd'
$sleeper = Start-Process cmd -ArgumentList '/c', 'ping -n 60 127.0.0.1 > nul' -WorkingDirectory "$p\sub" -PassThru -WindowStyle Hidden
$before = InBin
$r = Ask $exe $p bin
Expect 'a folder that a program works in is in the bin or untouched' $(if ($r -eq $done) { !(There $p) -and (InBin) -eq $before + 1 } else { (There "$p\sub\a.txt") -and (There "$p\b.txt") }) "($r)"
Stop-Process -Id $sleeper.Id -Force

$p = Folder 'deep'
$d = "\\?\$p"
1..8 | ForEach-Object { $d += '\' + ('d' * 60); $null = [IO.Directory]::CreateDirectory($d) }
[IO.File]::WriteAllText("$d\z.txt", 'z')
$before = InBin
$r = Ask $exe $p bin
Expect 'a folder too deep for the bin stays' ($r -eq $noBin -and [IO.File]::Exists("$d\z.txt") -and (InBin) -eq $before) "($r)"
$r = Ask $exe $p forever
Expect 'it can go for good' ($r -eq $done -and !(There $p)) "($r)"

# Larger than any bin, but it takes no space.
$p = Folder 'huge'
$null = New-Item "$p\big.bin"
$null = fsutil sparse setflag "$p\big.bin"
$file = [IO.File]::OpenWrite("$p\big.bin"); $file.SetLength(4TB); $file.Close()
$before = InBin
$r = Ask $exe $p bin
Expect 'a folder too large for the bin stays' ($r -eq $noBin -and (There "$p\big.bin") -and (There "$p\b.txt") -and (InBin) -eq $before) "($r)"

# The program itself is in this folder.
$inside = Folder 'inside'
Copy-Item $exe "$inside\sub\removal.exe"
$r = Ask "$inside\sub\removal.exe" $inside forever
Expect 'the folder of the program stays' ($r -eq $protected -and (There "$inside\b.txt")) "($r)"

$r = Ask $exe "$keep." forever
Expect 'a name that Windows would change is refused' ($r -eq $failed -and (There "$keep\b.txt")) "($r)"

if ($problems) { throw "Removal tests failed: $($problems -join '; ')" }
Write-Host 'All removal tests passed'
