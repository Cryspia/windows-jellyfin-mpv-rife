$ErrorActionPreference = "Stop"
$tokens = $null
$errors = $null
$source = Join-Path (Split-Path -Parent $PSScriptRoot) "install.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
if ($errors) { throw ($errors | Out-String) }
foreach ($name in 'Get-CachedWheelRequirement', 'Copy-PythonRuntime', 'Update-VsrifeWarp',
    'Initialize-Config', 'Copy-ExampleIfMissing', 'Ensure-Directory', 'Get-RuntimeConfigMap',
    'Add-RuntimeConfigDefaultValues', 'Set-RuntimeConfigValues', 'Remove-RuntimeConfigKeys') {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true)
    if (-not $definition) { throw "Installer helper not found: $name" }
    . ([scriptblock]::Create($definition.Extent.Text))
}

& {
    function Write-Step {}
    $ExamplesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "assets\examples"
    $fixture = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
    try {
        $MpvConfigDir = Join-Path $fixture.FullName "mpv"
        $ShimConfigDir = Join-Path $fixture.FullName "shim"
        $PlaybackTrc = $null
        Initialize-Config
        if ((Get-RuntimeConfigMap)["playback_trc"] -ne "auto") { throw "Missing auto default" }
        if (-not (Test-Path "$MpvConfigDir\scripts\playback_trc.lua")) { throw "Missing playback script" }
        Set-Content "$MpvConfigDir\runtime.conf" "hdr_output_mode=scrgb"
        Initialize-Config
        Initialize-Config
        $conf = Get-RuntimeConfigMap
        if ($conf["playback_trc"] -ne "scrgb" -or $conf.Contains("hdr_output_mode")) { throw "TRC migration failed" }
        $PlaybackTrc = "pq"
        Initialize-Config
        if ((Get-RuntimeConfigMap)["playback_trc"] -ne "pq") { throw "TRC override failed" }
        Write-Host "PASS: playback TRC defaults, migration, preservation and override."
    } finally {
        Remove-Item -LiteralPath $fixture.FullName -Recurse -Force
    }
}

$DownloadsDir = "D:\Portable Apps\_downloads"
$wheels = @(
    "torch-2.14.0+cu130-cp312-cp312-win_amd64.whl",
    "torch-2.15.0+cu134-cp313-cp313-win_amd64.whl",
    "torch-2.15.0+cu134-cp312-cp312-manylinux_2_28_x86_64.whl",
    "torch-2.15.0+cu134-cp312-cp312-win_amd64.whl",
    "tensorrt_cu13_libs-11.4.0.106-py3-none-win_amd64.whl",
    "tensorrt_rtx_cu13_libs-1.7.1.116-py3-none-win_amd64.whl"
) | ForEach-Object { [pscustomobject]@{ Name = $_; FullName = Join-Path $DownloadsDir $_ } }
function Get-ChildItem {
    param($LiteralPath, [switch]$File, $ErrorAction)
    $wheels
}
foreach ($case in @(
    @{ Name = "torch"; Version = "2.15.0+cu134"; File = $wheels[3].FullName },
    @{ Name = "tensorrt-cu13-libs"; Version = "11.4.0.106"; File = $wheels[4].FullName },
    @{ Name = "tensorrt-rtx-cu13-libs"; Version = "1.7.1.116"; File = $wheels[5].FullName }
)) {
    $actual = Get-CachedWheelRequirement $case.Name $case.Version
    if ($actual -ne ('"{0}"' -f $case.File)) { throw "Wrong wheel requirement: $actual" }
}
if ((Get-CachedWheelRequirement "torch" "2.16.0+cu134") -ne "torch==2.16.0+cu134") {
    throw "Missing wheel did not fall back to the pinned requirement"
}
Write-Output "PASS: installer parses; standard/RTX cached wheels, Python ABI, platform, version and spaced paths."

$PortableDir = "D:\Portable Apps"
$stage = Join-Path $PortableDir "_p1234abcd"
$script:CopyCalls = 0
$script:CopyExitCode = 1
function robocopy.exe {
    $script:CopyCalls++
    $global:LASTEXITCODE = $script:CopyExitCode
}
Copy-PythonRuntime "$PortableDir\python" $stage
if ($script:CopyCalls -ne 1) { throw "Runtime copy did not use robocopy" }
try {
    Copy-PythonRuntime "$PortableDir-backup\python" $stage
    throw "Sibling source was accepted"
} catch {
    if ($_.Exception.Message -notlike "Python runtime copy must stay inside portable:*") { throw }
}
$script:CopyExitCode = 8
try {
    Copy-PythonRuntime "$PortableDir\python" $stage
    throw "Failed runtime copy was accepted"
} catch {
    if ($_.Exception.Message -notlike "Python runtime copy failed with robocopy exit code 8") { throw }
}
$global:LASTEXITCODE = 0
Write-Output "PASS: long-path runtime copy uses robocopy, enforces directory boundaries and checks exit codes."

$PythonDir = Join-Path $PortableDir "python"
$VsrifeVersion = "5.7.0"
$DryRun = $false
function Write-Step { param($Message) }
function Read-Utf8Text { param($Path) $script:WarpText }
function Write-Utf8NoBom { param($Path, $Value) $script:WarpText = $Value; $script:WarpWrites++ }
$old = '    tenFlow = torch.cat([tenFlow[:, 0:1] / tenFlow_div[0], tenFlow[:, 1:2] / tenFlow_div[1]], 1)'
$new = '    tenFlow = tenFlow / tenFlow_div.view(1, 2, 1, 1)'
foreach ($eol in @("`n", "`r`n")) {
    $script:WarpText = @(
        '    tenInput = tenInput.to(torch.float)',
        '    tenFlow = tenFlow.to(torch.float)',
        $old,
        '    return F.grid_sample(input=tenInput, grid=g, align_corners=True).to(dtype)'
    ) -join $eol
    $script:WarpWrites = 0
    Update-VsrifeWarp
    Update-VsrifeWarp
    if ($script:WarpWrites -ne 1 -or -not $script:WarpText.Contains($new) -or $script:WarpText.Contains($old)) {
        throw "Warp patch is not idempotent"
    }
    $validWarp = $script:WarpText
    $script:WarpText += $eol + $new
    try {
        Update-VsrifeWarp
        throw "Duplicate warp graph was accepted"
    } catch {
        if ($_.Exception.Message -notlike "vsrife * FP32 warp patch did not match *") { throw }
    }
    $script:WarpText = $validWarp.Replace('    tenFlow = tenFlow.to(torch.float)', '')
    try {
        Update-VsrifeWarp
        throw "Reduced precision warp was accepted"
    } catch {
        if ($_.Exception.Message -notlike "vsrife * FP32 warp patch did not match *") { throw }
    }
}
Write-Output "PASS: warpvec1 patch is idempotent on LF/CRLF and rejects ambiguous or reduced-precision layouts."
