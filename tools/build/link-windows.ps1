# Links the Windows IR in ir-win into dist/Shinku.exe. Run from the checkout with PowerShell 7.
# Without SHINKU_RELEASE=1 the exe gets the DEV icon (see resources.py).
$ErrorActionPreference = 'Stop'
$ir = 'ir-win'

# Blood's bootstrap script links the std library alone, so what Shinku needs on top is patched in.
$script = Get-Content -Raw "$ir/bootstrap.ps1"
function Edit-Link([string]$Old, [string]$New) {
    if (!$script.Contains($Old)) { throw "Unknown Blood link command: no $Old" }
    $script:script = $script.Replace($Old, $New)
}

# The Win32 libraries of the ui package, and a program without a console.
$libs = 'd3d12 dxgi dwrite dcomp dwmapi imm32 ole32 oleaut32 dxguid user32 gdi32' -split ' ' | ForEach-Object { "'-l$_'" }
Edit-Link 'blood0.res @sysLibs' "blood0.res @sysLibs $($libs -join ' ') '-Wl,/subsystem:windows,/entry:mainCRTStartup'"
# The VC++ runtime goes into the exe. The universal CRT comes with Windows 10.
Edit-Link "'-Wl,/NODEFAULTLIB:libcmt'" "'-Wl,/NODEFAULTLIB:libucrt,/NODEFAULTLIB:msvcrt,/NODEFAULTLIB:vcruntime'"
Edit-Link "'-lmsvcrt', '-lucrt', '-lvcruntime'" "'-llibcmt', '-lucrt', '-llibvcruntime'"
[IO.File]::WriteAllText("$PWD/$ir/link.ps1", $script, [Text.UTF8Encoding]::new($false))

python tools/build/resources.py "$ir/blood0.res"
if ($LASTEXITCODE) { throw 'Resources failed' }
& "./$ir/link.ps1"

$null = New-Item -ItemType Directory -Force dist
Copy-Item "$ir/blood0.exe" dist/Shinku.exe
Copy-Item LICENSE, README.md, "$ir/licenses/*" dist
