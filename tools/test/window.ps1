# Tests the title bar and the window of a built Shinku.exe, on a hidden desktop (tools/test/hidden-window.ps1).
param([string]$Exe = 'dist/Shinku.exe', [string]$Shots = 'dist/shots')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/hidden-window.ps1"
$shots = (New-Item -ItemType Directory -Force $Shots).FullName
# The CI runners have no GPU, so Direct3D has to draw in software there.
if ($env:CI) { $env:BLOOD_UI_FORCE_WARP = '1' }

function Assert($Good, [string]$What) { if (!$Good) { throw $What }; Write-Host "ok  $What" }
function Wait-Until([scriptblock]$Condition) {
    for ($i = 0; $i -lt 50; $i++) { if (& $Condition) { return $true }; Start-Sleep -Milliseconds 100 }
    $false
}
# The middle of a caption button: 0 minimize, 1 maximize, 2 close.
function Get-Button($w, [int]$i) { $s = $w.Scale; @([int]($w.Client.W - (2.5 - $i) * 46 * $s), [int](16 * $s)) }
# The layout fits the window when the close icon is in its corner.
# A place in the header without a button, which depends on the width of the window.
function Get-Header($w) { $s = $w.Scale; for ($x = 200; $x -lt 1200; $x += 8) { if ($w.Hit($x * $s, 25 * $s) -eq 2 -and $w.Hit(($x + 24) * $s, 25 * $s) -eq 2) { return [int](($x + 12) * $s) } }; throw 'No place to move the window by' }
function Test-Layout($w) { $s = $w.Scale; $x, $y = Get-Button $w 2; $w.Light($x - 8 * $s, $y - 8 * $s, 16 * $s, 16 * $s) -gt 5 }

# A folder that takes a while, so that the window has something to animate.
$w = Open-TestWindow $Exe $env:SystemRoot
try {
    # Shows the window menu, for which Windows runs a loop of its own, as for a move.
    $w.Post(0x112, 0xF100, 32)
    Assert (Wait-Until { $w.InMenu }) 'the window menu opens'
    Assert ($w.Pictures(5, 100) -ge 3) 'the window keeps drawing while its menu is open'
    $w.Post(0x1F, 0, 0)
    Assert (Wait-Until { !$w.InMenu }) 'the window menu closes'
    if ($env:CI) {
        # These loops take the pointer, so they only run where nobody uses it.
        foreach ($loop in @(@('move', 0xF010), @('resize', 0xF000))) {
            $w.Post(0x112, $loop[1], 0)
            Assert (Wait-Until { $w.Moving }) "a $($loop[0]) starts"
            Assert ($w.Pictures(5, 100) -ge 3) "the window keeps drawing during a $($loop[0])"
            $w.Post(0x100, 0x1B, 0)
            Assert (Wait-Until { !$w.Moving }) "a $($loop[0]) ends"
        }
    }

    $s = $w.Scale
    Assert ($w.Client.T -eq $w.Frame.T) 'there is no caption above the header'
    Assert (Wait-Until { Test-Layout $w }) 'the caption buttons are there'
    foreach ($i in 0..2) { $at = Get-Button $w $i; Assert ($w.Hit($at[0], $at[1]) -eq @(8, 9, 20)[$i]) "caption button $i answers to Windows" }
    Assert ($w.Hit((Get-Header $w), 25 * $s) -eq 2) 'the header moves the window'
    Assert ($w.Hit(600 * $s, 2 * $s) -eq 12) 'the top edge resizes'
    Save-Shot $w "$shots/normal.png"

    $w.Resize(1200 * $s, 860 * $s)
    Assert (Wait-Until { Test-Layout $w }) 'the layout follows a new size'
    $at = Get-Button $w 1; $w.Click($at[0], $at[1])
    Assert (Wait-Until { $w.Maximized }) 'the button maximizes'
    Assert (Wait-Until { Test-Layout $w }) 'the layout follows'
    $area = $w.WorkArea; $client = $w.Client
    Assert ($client.L -eq $area.L -and $client.T -eq $area.T -and $client.W -eq $area.W -and $client.H -eq $area.H) 'a maximized window fills the work area'
    Save-Shot $w "$shots/maximized.png"
    $at = Get-Button $w 1; $w.Click($at[0], $at[1])
    Assert (Wait-Until { !$w.Maximized }) 'the button restores'
    $w.Click((Get-Header $w), 25 * $s, $true)
    Assert (Wait-Until { $w.Maximized }) 'a double click on the header maximizes'
    $w.Click((Get-Header $w), 25 * $s, $true)
    Assert (Wait-Until { !$w.Maximized }) 'another one restores'
    $at = Get-Button $w 0; $w.Click($at[0], $at[1])
    Assert (Wait-Until { $w.Minimized }) 'the button minimizes'
    $w.Restore()
    Assert (Wait-Until { !$w.Minimized -and (Test-Layout $w) }) 'the window comes back'
    $at = Get-Button $w 2; $w.Click($at[0], $at[1])
    Assert ($w.App.WaitForExit(15000) -and $w.App.ExitCode -eq 0) 'the button closes'
} finally { $w.Dispose() }
