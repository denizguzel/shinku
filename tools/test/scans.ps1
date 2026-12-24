# Tests what a built Shinku.exe finds in folders that are made here. Works in Windows PowerShell and pwsh.
# Keep this file ASCII: Windows PowerShell reads a script without a BOM as ANSI.
param([string]$Exe = 'dist/Shinku.exe', [string]$Work = 'ir-win')
$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
# Not in AppData\Temp, which the rules protect.
$Work = (New-Item -ItemType Directory -Force $Work).FullName

function Assert($Good, [string]$What) { if (!$Good) { throw $What }; Write-Host "ok  $What" }
function New-Folder([string]$Path) { (New-Item -ItemType Directory -Force $Path).FullName }
function New-File([string]$Path, [string]$Text) {
    $null = New-Folder (Split-Path $Path)
    [IO.File]::WriteAllText($Path, $Text)
}
function New-Zeros([string]$Path, [int]$Bytes) {
    $null = New-Folder (Split-Path $Path)
    [IO.File]::WriteAllBytes($Path, (New-Object byte[] $Bytes))
}
function New-Name([string]$Start) { Join-Path $Work "$Start-$([guid]::NewGuid().ToString('N'))" }

# Runs `Shinku.exe "Sample" Options` and returns the file with what it wrote.
function Invoke-Shinku([string]$Sample, [string]$Options) {
    $out = New-Name 'out'
    $run = Start-Process $Exe -ArgumentList "`"$Sample`" $Options" -RedirectStandardOutput $out -WindowStyle Hidden -PassThru
    $null = $run.Handle # or Windows PowerShell loses the exit code
    if (!$run.WaitForExit(60000)) { $run.Kill(); throw "Shinku $Options did not end" }
    if ($run.ExitCode -ne 0) { throw "Shinku $Options ended with $($run.ExitCode)" }
    $out
}
function Get-Times([string]$Sample) { Get-Content -Raw -Encoding UTF8 -LiteralPath (Invoke-Shinku $Sample '--time') }
function Get-Report([string]$Sample) { Get-Content -Raw -Encoding UTF8 -LiteralPath (Invoke-Shinku $Sample '--json') | ConvertFrom-Json }

# Spaces, a letter outside ASCII, and a name that starts like a protected one without being it.
$project = New-Folder (New-Name "LibraryClients test $([char]0xE9)")
New-Zeros "$project/node_modules/bundle.js" 2000000
New-File "$project/package.json" '{}'
New-File "$project/valid/Cargo.toml" '[package]'
# Whole clusters: a tiny file lives in the file table and takes next to no space.
New-Zeros "$project/valid/target/unit.o" 65536
New-File "$project/ordinary/target/unit.o" 'no'
$null = New-Folder "$project/ordinary/Cargo.toml"
# A loop that a scan must not follow.
$null = New-Item -ItemType Junction -Path "$project\loop" -Target $project

$text = Get-Times $project
Write-Host $text
Assert ($text.StartsWith('5 files,')) 'the junction is not followed'
Assert ($text.Contains('2 items') -and $text.Contains('node_modules')) 'node_modules and one Rust build are found'
Assert ($text -match '(?m)^\s+66 KB\t1\tRust builds\r?$') 'only the folder beside a manifest file is a Rust build'
Assert ($text -cmatch '(?m)^Sizes are space used on disk\. A hard-linked file counts once\.\r?$') 'the sizes are explained'

New-File "$project/feature/.git" 'gitdir: C:\example\.git\worktrees\feature'
Assert ((Get-Times $project).Contains('1 linked worktrees')) 'a linked worktree is counted'

$report = Get-Report $project
$feature = Join-Path $project 'feature'
$modules = Join-Path $project 'node_modules'
Assert (@($report.items | Where-Object { $_.worktree -and $_.path -ceq $feature }).Count -eq 1) 'the report lists the worktree'
Assert (@($report.items | Where-Object { $_.category -ceq 'node_modules' -and $_.path -ceq $modules }).Count -eq 1) 'the report lists node_modules'

# Windows ignores the case of the names of a manifest and of its output. A manifest is a file.
$cases = New-Folder (New-Name 'shinku-cargo-case')
$rows = @(
    @('canonical', 'Cargo.toml', 'target', 1),
    @('manifest', 'CARGO.TOML', 'target', 2),
    @('output', 'Cargo.toml', 'TARGET', 4),
    @('both', 'CaRgO.ToMl', 'TaRgEt', 8),
    @('directory', 'CARGO.TOML', 'target', 16),
    @('not-manifest', 'Cargo.toml', 'TARGET', 32)
)
foreach ($row in $rows) {
    $name, $manifest, $output, $id = $row
    if ($id -ge 16) { $null = New-Folder "$cases/$name/$manifest" }
    else { New-File "$cases/$name/$manifest" '[package]' }
    # A size of its own for each, so that the total says which ones count.
    New-Zeros "$cases/$name/$output/object" (65536 * $id)
}
Assert ((Test-Path "$cases/manifest/Cargo.toml") -and (Test-Path "$cases/output/target")) 'the volume ignores case'
Assert ((Get-Times $cases).Contains("983 KB`t4`tRust builds")) 'Rust builds are found whatever the case'

# Sizes are what the disk gives away, not how long the files say they are.
$sizes = New-Folder (New-Name 'shinku-sizes')
New-File "$sizes/plain/package.json" '{}'
New-File "$sizes/packed/package.json" '{}'
$plain = New-Folder "$sizes/plain/node_modules"
$packed = New-Folder "$sizes/packed/node_modules"
New-Zeros "$plain\first.bin" 3145728
$null = New-Item -ItemType HardLink -Path "$plain\second.bin" -Target "$plain\first.bin"
New-File "$plain\sparse.bin" ''
fsutil sparse setflag "$plain\sparse.bin" | Out-Null
if ($LASTEXITCODE) { throw 'No sparse file' }
$stream = [IO.File]::Open("$plain\sparse.bin", 'Open')
try { $stream.SetLength(100MB) } finally { $stream.Dispose() }
New-File "$packed\text.txt" ('abcdefgh' * 1000000)
# Compression is up to the volume. Either way the size on disk is asked below.
compact /c /exe:xpress4k "$packed\text.txt" | Out-Null
$global:LASTEXITCODE = 0

Add-Type -Namespace ShinkuTest -Name Disk -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern uint GetCompressedFileSizeW(string name, out uint high);
'@
$high = [uint32]0
$low = [ShinkuTest.Disk]::GetCompressedFileSizeW("$packed\text.txt", [ref]$high)
$onDisk = [long]$high * 4294967296 + $low
$onDisk = [long][Math]::Ceiling($onDisk / 4096) * 4096

$report = Get-Report $sizes
Assert ($report.files -eq 6) 'every name is a file'
$item = $report.items | Where-Object { $_.path -ceq $plain }
Assert ($item.bytes -eq 3145728) 'a hard link counts once and a hole not at all'
$item = $report.items | Where-Object { $_.path -ceq $packed }
Assert ($item.bytes -eq $onDisk) 'a compressed file counts what it takes'

# CI runners have no GPU.
$env:BLOOD_UI_FORCE_WARP = '1'
New-Zeros "$project/video.bin" 3000000
$frames = Invoke-Shinku $project '--render 2 2.03 10 120'
Assert ((Get-Item -LiteralPath $frames).Length -ge 1440 * 900 * 4) 'a frame is rendered'

. "$PSScriptRoot/hidden-window.ps1"
$window = Open-TestWindow $Exe "`"$project`""
try {
    Write-Host "Window ready: $($window.Title)"
    Assert ($window.Close() -eq 0) 'the window opens and closes'
} finally { $window.Dispose() }

# A name that is not valid Unicode cannot be shown or removed by its path, so it is reported instead.
[IO.File]::WriteAllBytes([IO.Path]::Combine($project, 'omitted-' + [char]0xD800), [byte[]](1))
Assert ((Get-Times $project).Contains('1 private,')) 'the odd name is counted as private'
Assert (@((Get-Report $project).unreadable).Count -eq 1) 'the report lists it as unreadable'

# "Library" protects a folder of that name only, not one whose name merely starts with it.
$roots = New-Folder (New-Name 'roots')
$client = New-Folder "$roots/LibraryClients"
New-Zeros "$client/target/build" 65536
$null = New-Folder "$client/.git"
New-File "$client/Cargo.toml" ''
Assert ((Get-Times $roots).Contains('Rust builds')) 'a build is found from above the project'
Assert ((Get-Times $client).Contains('Rust builds')) 'a build is found from the project itself'

# A bare repository holds history that nothing can build again.
$bare = New-Folder (New-Name 'LibraryClients-bare')
$null = New-Folder "$bare/refs"
$null = New-Folder "$bare/objects"
New-File "$bare/target/file" 'x'
New-File "$bare/HEAD" "ref: refs/heads/main`n"
New-File "$bare/Cargo.toml" ''
Assert ((Get-Times $bare) -match '^3 files, [^\n]*, 0 B to clean up in 0 items') 'nothing goes from a bare repository'

# Folders that belong to apps stay, however their names are written and wherever the scan starts.
foreach ($inside in 'AppData/LibraryClients', 'aPpDaTa/libraryClients', 'lIBRary/client', 'Example.APP/client') {
    $folder = New-Folder "$(New-Name 'guard')/$inside"
    New-File "$folder/package.json" '{}'
    New-File "$folder/node_modules/file.js" 'x'
    Assert ((Get-Times $folder) -match '^2 files, [^\n]*, 0 B to clean up in 0 items') "nothing goes from $inside"
}

# A file is not a folder to read.
$file = "$project\node_modules\bundle.js"
$out = New-Name 'out'
$err = New-Name 'err'
$run = Start-Process $Exe -ArgumentList "`"$file`" --time" -RedirectStandardOutput $out -RedirectStandardError $err -WindowStyle Hidden -PassThru
$null = $run.Handle
if (!$run.WaitForExit(30000)) { $run.Kill(); throw 'Shinku did not end for a file' }
Assert ($run.ExitCode -eq 1) 'a file as the root fails'
Assert ((Get-Item -LiteralPath $out).Length -eq 0) 'with no output'
$said = (Get-Content -Raw -Encoding UTF8 -LiteralPath $err).Trim()
Assert ($said -ceq "shinku: $($file.Replace('\', '/')) is not a folder") 'and says why'
