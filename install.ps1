param(
    [ValidateSet("install", "status", "uninstall", "cleanup", "test-mpv", "test-rife", "test-all", "start-shim", "stop-shim", "create-startup", "remove-startup")]
    [string]$Command = "install",
    [switch]$DryRun,
    [switch]$SkipDownloads,
    [switch]$KeepDownloads,
    [switch]$PurgeConfig,
    [switch]$SkipRifeTrtPrecompile,
    [switch]$BenchmarkRifeRuntime,
    [ValidateSet("auto", "pq", "scrgb")]
    [Alias("HdrOutputMode")]
    [string]$PlaybackTrc,
    [switch]$EnableDownsampled4kVsr,
    [ValidateSet("auto", "standard", "rtx", "torch")]
    [string]$RifeTrtBackend = "auto",
    [ValidateSet("mixed", "fp32")]
    [string]$RifePrecision,
    [switch]$AllowExperimentalBlackwellStandardMixed,
    [ValidateSet("sc", "tc", "hk", "jp", "kr")]
    [string]$CjkFontLanguage = "sc"
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$PortableName = "jellyfin-mpv-shim-portable"
$PortableDir = Join-Path $ProjectRoot $PortableName
$LegacyPortableDir = Join-Path $ProjectRoot "portable"
$LegacyConfigDir = Join-Path $ProjectRoot "config"
$ConfigDir = Join-Path $PortableDir "config"
$AssetsDir = Join-Path $ProjectRoot "assets"
$ExamplesDir = Join-Path $AssetsDir "examples"
$DownloadsDir = Join-Path $PortableDir "_downloads"
$LogsDir = Join-Path $ConfigDir "logs"
$MpvDir = Join-Path $PortableDir "mpv"
$PythonDir = Join-Path $PortableDir "python"
$ToolsDir = Join-Path $PortableDir "tools"
$FontsDir = Join-Path $PortableDir "fonts"
$ScriptsDir = Join-Path $PortableDir "scripts"
$MpvConfigDir = Join-Path $ConfigDir "mpv"
$ShimConfigDir = Join-Path $ConfigDir "jellyfin-mpv-shim"
$CacheDir = Join-Path $ConfigDir "cache"

$PythonVersion = "3.12.10"
$ShimVersion = "3.3.0"
$JellyfinApiClientVersion = "1.21.0"
$PythonMpvVersion = "1.0.8"
$PythonMpvJsonIpcVersion = "1.5.0"
$PyWin32Version = "312"
$VapourSynthVersion = "82"
$VsrifeVersion = "5.7.0"
$CertifiVersion = "2026.11.20"
$NumpyVersion = "2.5.5"
$RequestsVersion = "2.34.2"
$WebSocketClientVersion = "1.9.2"
$PillowVersion = "13.0.0"
$PythonZipUrl = "https://www.python.org/ftp/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip"
$GetPipUrl = "https://bootstrap.pypa.io/get-pip.py"
$SevenZipUrl = "https://www.7-zip.org/a/7zr.exe"
$FfmpegVersion = "9.1"
$FfmpegZipUrl = "https://www.gyan.dev/ffmpeg/builds/packages/ffmpeg-$FfmpegVersion-essentials_build.zip"
$MpvBuildTag = "2026-11-23-35efcf53d5"
$MpvAssetName = "mpv-x86_64-20261123-git-35efcf53d5.7z"
$MpvAssetUrl = "https://github.com/zhongfly/mpv-winbuild/releases/download/$MpvBuildTag/$MpvAssetName"
$DanmakuRef = "061eab3f8ea8df5b5bcf3198b45b6cda24a253cd"
$DanmakuZipUrl = "https://github.com/Cryspia/mpv-dandanplay-danmaku/archive/$DanmakuRef.zip"
$GoogleFontsRawBase = "https://raw.githubusercontent.com/google/fonts/main/ofl"
$TorchCudaVersion = "13.4"
$TorchCudaTag = "cu" + $TorchCudaVersion.Replace(".", "")
$PyTorchCudaIndex = "https://download.pytorch.org/whl/$TorchCudaTag"
$NvidiaPipIndex = "https://pypi.nvidia.com"
$TorchVersion = "2.15.0"
$TensorRtVersion = "11.4.0.106"
$TensorRtRtxVersion = "1.7.1.116"
$TorchTensorRtVersion = "2.15.0"
$OriginalPath = $env:PATH
$RifeProfilePath = Join-Path $MpvConfigDir "rife-backend.json"

$MpvRootLauncherExe = Join-Path $PortableDir "MPV Portable.exe"
$MpvRootLauncherBat = Join-Path $PortableDir "MPV Portable.bat"
$StartShimRootLauncherExe = Join-Path $PortableDir "start-shim.exe"
$StartShimRootLauncherBat = Join-Path $PortableDir "start-shim.bat"
$StopShimRootLauncherExe = Join-Path $PortableDir "stop-shim.exe"
$StopShimRootLauncherBat = Join-Path $PortableDir "stop-shim.bat"

function Write-Step {
    param([string]$Message)
    Write-Host "[+] $Message" -ForegroundColor Cyan
}

function Write-Warn {
    param([string]$Message)
    Write-Host "[!] $Message" -ForegroundColor Yellow
}

function Write-Utf8NoBom {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Value
    )
    [System.IO.File]::WriteAllText(
        $Path,
        $Value,
        [System.Text.UTF8Encoding]::new($false)
    )
}

function Read-Utf8Text {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    return [System.IO.File]::ReadAllText(
        $Path,
        [System.Text.UTF8Encoding]::new($false, $true)
    )
}

function Invoke-Logged {
    param(
        [string]$FilePath,
        [string[]]$ArgumentList,
        [string]$WorkingDirectory = $ProjectRoot
    )

    if ($DryRun) {
        Write-Host "DRY-RUN: $FilePath $($ArgumentList -join ' ')"
        return
    }

    $p = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $WorkingDirectory -Wait -NoNewWindow -PassThru
    if ($p.ExitCode -ne 0) {
        throw "Command failed with exit code $($p.ExitCode): $FilePath $($ArgumentList -join ' ')"
    }
}

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path $Path)) {
        if ($DryRun) {
            Write-Host "DRY-RUN: mkdir $Path"
        } else {
            New-Item -ItemType Directory -Path $Path | Out-Null
        }
    }
}

function Move-DirectoryContents {
    param(
        [string]$Source,
        [string]$Destination
    )
    Ensure-Directory $Destination
    Get-ChildItem -LiteralPath $Source -Force | ForEach-Object {
        $target = Join-Path $Destination $_.Name
        if (Test-Path $target) {
            return
        }
        Move-Item -LiteralPath $_.FullName -Destination $target
    }
}

function Migrate-LegacyLayout {
    if ((Test-Path $LegacyPortableDir) -and -not (Test-Path $PortableDir)) {
        Write-Step "Renaming portable to $PortableName"
        if ($DryRun) {
            Write-Host "DRY-RUN: rename $LegacyPortableDir -> $PortableDir"
        } else {
            Move-Item -LiteralPath $LegacyPortableDir -Destination $PortableDir
        }
    }

    if (Test-Path $LegacyConfigDir) {
        Write-Step "Moving root config into $PortableName"
        if ($DryRun) {
            Write-Host "DRY-RUN: move $LegacyConfigDir -> $ConfigDir"
        } elseif (Test-Path $ConfigDir) {
            Move-DirectoryContents $LegacyConfigDir $ConfigDir
            Remove-Item -LiteralPath $LegacyConfigDir -Recurse -Force -ErrorAction SilentlyContinue
        } else {
            Ensure-Directory $PortableDir
            Move-Item -LiteralPath $LegacyConfigDir -Destination $ConfigDir
        }
    }
}

function Download-File {
    param(
        [string]$Url,
        [string]$Path
    )

    if (Test-Path $Path) {
        if ((Get-Item -LiteralPath $Path).Length -gt 0) {
            return
        }
        if (-not $DryRun) {
            Remove-Item -LiteralPath $Path -Force
        }
    }
    if ($SkipDownloads) {
        throw "Missing download and -SkipDownloads was specified: $Path"
    }
    Ensure-Directory (Split-Path -Parent $Path)
    Write-Step "Downloading $Url"
    if ($DryRun) {
        Write-Host "DRY-RUN: Invoke-WebRequest $Url -> $Path"
        return
    }
    $partialPath = "$Path.partial"
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -LiteralPath $partialPath -Force -ErrorAction SilentlyContinue
            Invoke-WebRequest -Uri $Url -OutFile $partialPath -UseBasicParsing
            if (-not (Test-Path $partialPath) -or (Get-Item -LiteralPath $partialPath).Length -eq 0) {
                throw "Download produced an empty file."
            }
            Move-Item -LiteralPath $partialPath -Destination $Path -Force
            return
        } catch {
            Remove-Item -LiteralPath $partialPath -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw
            }
            Write-Warn "Download attempt $attempt failed; retrying in $attempt second(s): $($_.Exception.Message)"
            Start-Sleep -Seconds $attempt
        }
    }
}

function Expand-Zip {
    param(
        [string]$ZipPath,
        [string]$Destination
    )

    Ensure-Directory $Destination
    if ($DryRun) {
        Write-Host "DRY-RUN: Expand-Archive $ZipPath -> $Destination"
        return
    }
    Expand-Archive -Path $ZipPath -DestinationPath $Destination -Force
}

function Get-GitHubLatestAsset {
    param(
        [string]$Repo,
        [string]$AssetPattern
    )

    $api = "https://api.github.com/repos/$Repo/releases/latest"
    $release = Invoke-RestMethod -Uri $api -Headers @{ "User-Agent" = "windows-jellyfin-mpv-rife-installer" }
    $asset = $release.assets | Where-Object { $_.name -match $AssetPattern } | Select-Object -First 1
    if (-not $asset) {
        throw "No release asset matched '$AssetPattern' in $Repo"
    }
    return $asset
}

function Get-SevenZip {
    Ensure-Directory $ToolsDir
    $sevenZip = Join-Path $ToolsDir "7zr.exe"
    Download-File $SevenZipUrl $sevenZip
    return $sevenZip
}

function Expand-7zArchive {
    param(
        [string]$ArchivePath,
        [string]$Destination
    )

    $sevenZip = Get-SevenZip
    Ensure-Directory $Destination
    Invoke-Logged $sevenZip @("x", "-y", "-o$Destination", $ArchivePath)
}

function Initialize-Layout {
    Write-Step "Preparing project directories"
    foreach ($dir in @(
        $PortableDir, $ConfigDir, $LogsDir, $MpvConfigDir, $ShimConfigDir,
        $ScriptsDir, $FontsDir,
        $CacheDir, $DownloadsDir, $ToolsDir
    )) {
        Ensure-Directory $dir
    }
}

function Copy-ExampleIfMissing {
    param(
        [string]$Example,
        [string]$Target
    )

    if (Test-Path $Target) {
        return
    }
    Ensure-Directory (Split-Path -Parent $Target)
    if ($DryRun) {
        Write-Host "DRY-RUN: copy $Example -> $Target"
    } else {
        Copy-Item -Path $Example -Destination $Target
    }
}

function Initialize-Config {
    Write-Step "Initializing persistent config inside portable"
    if ($DryRun) { return }
    Copy-ExampleIfMissing (Join-Path $ExamplesDir "mpv.conf.example") (Join-Path $MpvConfigDir "mpv.conf")
    Copy-ExampleIfMissing (Join-Path $ExamplesDir "input.conf.example") (Join-Path $MpvConfigDir "input.conf")
    Copy-ExampleIfMissing (Join-Path $ExamplesDir "runtime.conf.example") (Join-Path $MpvConfigDir "runtime.conf")
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "rife-4.26.vpy.example") -Destination (Join-Path $MpvConfigDir "rife-4.26.vpy") -Force
    foreach ($name in @(
        "rife-4.26-x2.vpy",
        "rife-4.26-x3.vpy",
        "rife-4.26-x4.vpy",
        "rife-4.26-half-x2.vpy",
        "rife-4.26-down1080-x2.vpy",
        "rife-4.26-down1080-x3.vpy",
        "rife-4.26-down1080-x4.vpy"
    )) {
        Copy-Item -LiteralPath (Join-Path $ExamplesDir "$name.example") -Destination (Join-Path $MpvConfigDir $name) -Force
    }
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "rife_vpy_common.py.example") -Destination (Join-Path $MpvConfigDir "rife_vpy_common.py") -Force
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "rife_backend.py.example") -Destination (Join-Path $MpvConfigDir "rife_backend.py") -Force
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "vs_gpu_helpers.py.example") -Destination (Join-Path $MpvConfigDir "vs_gpu_helpers.py") -Force
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "rife_trt_build_cache.py.example") -Destination (Join-Path $MpvConfigDir "rife_trt_build_cache.py") -Force
    Copy-ExampleIfMissing (Join-Path $ExamplesDir "shim-conf.json.example") (Join-Path $ShimConfigDir "conf.json")
    Ensure-Directory (Join-Path $MpvConfigDir "scripts")
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "autorife.lua.example") -Destination (Join-Path $MpvConfigDir "scripts\autorife.lua") -Force
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "autovsr.lua.example") -Destination (Join-Path $MpvConfigDir "scripts\autovsr.lua") -Force
    Copy-Item -LiteralPath (Join-Path $ExamplesDir "playback_trc.lua.example") -Destination (Join-Path $MpvConfigDir "scripts\playback_trc.lua") -Force
    $saved = Get-RuntimeConfigMap
    if (-not $PlaybackTrc -and -not $saved.Contains("playback_trc")) {
        $legacy = $saved["hdr_output_mode"]
        if ($legacy -in @("auto", "pq", "scrgb")) { $PlaybackTrc = $legacy }
    }
    Add-RuntimeConfigDefaultValues @{
        max_factor_720 = "4"
        max_factor_1080 = "4"
        max_factor_4k = "4"
        rife_model_720 = "4.26"
        rife_model_1080 = "4.26"
        rife_model_4k = "4.26"
        rife_buffered_frames = "12"
        rife_concurrent_frames = "4"
        rife_chroma_upsample = "krig"
        rife_output_subsampling = "auto"
        enable_vsr = "yes"
        enable_rtx_hdr = "yes"
        playback_trc = "auto"
        enable_4k_downsample_vsr = "no"
        allow_runtime_trt_build = "no"
        trt_cache_build = "background"
    }
    Set-RuntimeConfigValues @{
        trt_cache_build = "background"
        rife_chroma_upsample = "krig"
        rife_output_subsampling = "auto"
        enable_vsr = "yes"
    }
    if ($PlaybackTrc) {
        Set-RuntimeConfigValues @{ playback_trc = $PlaybackTrc.ToLowerInvariant() }
    }
    Remove-RuntimeConfigKeys @("enable_krig_shader", "hdr_output_mode")
    if ($EnableDownsampled4kVsr) {
        Set-RuntimeConfigValues @{
            enable_4k_downsample_vsr = "yes"
            rife_model_4k = "4.26-down1080"
            max_factor_4k = "4"
        }
    } else {
        Set-RuntimeConfigValues @{ enable_4k_downsample_vsr = "no" }
    }

    $shaderTargetDir = Join-Path $MpvConfigDir "shaders"
    $legacyKrigShader = Join-Path $shaderTargetDir "KrigBilateral.glsl"
    if ((Test-Path $legacyKrigShader) -and -not $DryRun) {
        Remove-Item -LiteralPath $legacyKrigShader -Force
    }
    if ((Test-Path $shaderTargetDir) -and -not (Get-ChildItem -LiteralPath $shaderTargetDir -Force -ErrorAction SilentlyContinue) -and -not $DryRun) {
        Remove-Item -LiteralPath $shaderTargetDir -Force
    }
}

function Update-MpvRuntimePolicyConfig {
    $mpvConf = Join-Path $MpvConfigDir "mpv.conf"
    if (Test-Path $mpvConf) {
        if ($DryRun) {
            Write-Host "DRY-RUN: remove legacy RIFE auto profiles from $mpvConf"
        } else {
            $content = Get-Content -LiteralPath $mpvConf -Raw
            $content = $content -replace '(?ms)\r?\n?\[rife-4k60-heavy\]\s*.*?(?=\r?\n\[no-rife-high-fps-or-large\])', ''
            $content = $content -replace '(?ms)\r?\n?\[no-rife-high-fps-or-large\]\s*.*?(?=\r?\n\[|\z)', ''
            $content = $content -replace '(?m)^# Windows default:.*(?:autorife\.lua|autovsr\.lua).*$',
                '# Windows default: scripts/autorife.lua manages RIFE; scripts/autovsr.lua manages @vsr:d3d11vpp.'
            foreach ($line in @("d3d11-exclusive-fs=no", "d3d11-flip=yes")) {
                $key = ($line -split "=", 2)[0]
                if ($content -match "(?m)^\s*$([regex]::Escape($key))\s*=") {
                    $content = $content -replace "(?m)^\s*$([regex]::Escape($key))\s*=.*$", $line
                } elseif ($content -match "(?m)^gpu-context=d3d11\s*$") {
                    $content = $content -replace "(?m)^gpu-context=d3d11\s*$", "gpu-context=d3d11`r`n$line"
                } else {
                    $content = "$line`r`n" + $content
                }
            }
            Set-Content -LiteralPath $mpvConf -Value $content.TrimEnd() -Encoding UTF8
        }
    }

    $inputConf = Join-Path $MpvConfigDir "input.conf"
    if (Test-Path $inputConf) {
        if ($DryRun) {
            Write-Host "DRY-RUN: remove legacy F9 vf cycle from $inputConf"
        } else {
            $content = Get-Content -LiteralPath $inputConf -Raw
            $content = $content -replace '(?m)^F9\s+cycle-values\s+vf.*\r?\n?', ''
            $content = $content -replace '(?m)^# F9 cycles RIFE modes manually:.*\r?\n?', ''
            $content = $content -replace '(?m)^# F9 is handled by scripts/autorife\.lua:.*$',
                '# F9 is handled by scripts/autorife.lua: auto/default x4 -> 4.26 x3 -> 4.26 x2 -> 4K downsample+VSR or 4.26 x2 scale=0.5 -> off.'
            if ($content -notmatch 'autorife\.lua') {
                $content = "# F9 is handled by scripts/autorife.lua: auto/default x4 -> 4.26 x3 -> 4.26 x2 -> 4K downsample+VSR or 4.26 x2 scale=0.5 -> off.`r`n" + $content
            }
            Set-Content -LiteralPath $inputConf -Value $content.TrimEnd() -Encoding UTF8
        }
    }
}

function Get-NvidiaGpuGeneration {
    $nvidiaSmi = Get-Command "nvidia-smi.exe" -ErrorAction SilentlyContinue
    $names = @()
    if ($nvidiaSmi) {
        try { $names = & $nvidiaSmi.Source --query-gpu=name --format=csv,noheader 2>$null } catch {}
    }
    if (-not $names) {
        $names = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty Name
    }

    $generations = @()
    foreach ($name in $names) {
        if ($name -match "RTX.*Blackwell") {
            $generations += 50
        } elseif ($name -match "GeForce\s+RTX\s+([0-9]{2})[0-9]{2}\b") {
            $generations += [int]$Matches[1]
        }
    }
    if ($generations.Count -eq 0) {
        return $null
    }
    return ($generations | Measure-Object -Maximum).Maximum
}


function Update-VsrifeWarp {
    Write-Step "Patching vsrife FP32 warp normalization (warpvec1)"
    $path = Join-Path $PythonDir "Lib\site-packages\vsrife\warplayer.py"
    if ($DryRun) { Write-Host "DRY-RUN: patch $path"; return }
    $content = Read-Utf8Text $path
    $old = '    tenFlow = torch.cat([tenFlow[:, 0:1] / tenFlow_div[0], tenFlow[:, 1:2] / tenFlow_div[1]], 1)'
    $new = '    tenFlow = tenFlow / tenFlow_div.view(1, 2, 1, 1)'
    $oldPattern = '(?m)^' + [regex]::Escape($old) + '(?=\r?$)'
    $newPattern = '(?m)^' + [regex]::Escape($new) + '(?=\r?$)'
    $oldCount = [regex]::Matches($content, $oldPattern).Count
    $newCount = [regex]::Matches($content, $newPattern).Count
    if (-not (($oldCount -eq 1 -and $newCount -eq 0) -or ($oldCount -eq 0 -and $newCount -eq 1)) -or
        [regex]::Matches($content, '(?m)^    tenInput = tenInput\.to\(torch\.float\)\r?$').Count -ne 1 -or
        [regex]::Matches($content, '(?m)^    tenFlow = tenFlow\.to\(torch\.float\)\r?$').Count -ne 1 -or
        -not $content.Contains('align_corners=True).to(dtype)')) {
        throw "vsrife $VsrifeVersion FP32 warp patch did not match $path"
    }
    if ($oldCount -eq 1) {
        Write-Utf8NoBom -Path $path -Value ([regex]::Replace($content, $oldPattern, $new))
    }
}

function Update-VsrifeTensorRtPrecision {
    Update-VsrifeWarp
    Write-Step "Patching vsrife TensorRT precision policy"
    $vsrifeInit = Join-Path $PythonDir "Lib\site-packages\vsrife\__init__.py"
    if (-not (Test-Path $vsrifeInit)) {
        Write-Warn "vsrife is not installed yet; skipping TensorRT precision patch."
        return
    }

    if ($DryRun) {
        Write-Host "DRY-RUN: patch $vsrifeInit use_explicit_typing=True -> use_explicit_typing=False + enabled_precisions={torch.float16, torch.float32}"
        return
    }

    $content = Read-Utf8Text $vsrifeInit
    $updated = $content
    if (-not $updated.Contains('import tensorrt_rtx as tensorrt')) {
        $updated = [regex]::Replace($updated, '(?m)^        import tensorrt\r?$', @'
        if os.environ.get("RIFE_TRT_BACKEND") == "rtx":
            import tensorrt_rtx as tensorrt
        else:
            import tensorrt
'@)
    }
    $updated = $updated -replace '(?m)^( +)use_explicit_typing=True,', "`$1use_explicit_typing=False,`n`$1enabled_precisions={torch.float16, torch.float32},"
    $updated = $updated.Replace('enabled_precisions={torch.float16, torch.float32},', 'enabled_precisions={torch.float16, torch.float32} if fp16 else {torch.float32},')
    # vsrife otherwise allows TF32 for FP32 inputs on Ampere and newer.
    $updated = $updated -replace '(?m)^( +)(enabled_precisions=\{torch.float16, torch.float32\} if fp16 else \{torch.float32\},)(?!\r?\n +disable_tf32=)', "`$1`$2`n`$1disable_tf32=not fp16,"
    if (-not $updated.Contains('import tensorrt_rtx as tensorrt') -or
        [regex]::Matches($updated, 'disable_tf32=not fp16').Count -ne 2) {
        throw "vsrife $VsrifeVersion TensorRT patch did not match $vsrifeInit"
    }
    if ($updated -ne $content) {
        Write-Utf8NoBom -Path $vsrifeInit -Value $updated
    }
}

function Install-Python {
    $pythonExe = Join-Path $PythonDir "python.exe"
    if (Test-Path $pythonExe) {
        Write-Step "Portable Python already exists"
        return
    }

    Write-Step "Installing portable Python $PythonVersion"
    $zip = Join-Path $DownloadsDir "python-$PythonVersion-embed-amd64.zip"
    Download-File $PythonZipUrl $zip
    Expand-Zip $zip $PythonDir
    if ($DryRun) {
        $getPip = Join-Path $DownloadsDir "get-pip.py"
        Download-File $GetPipUrl $getPip
        Invoke-Logged $pythonExe @($getPip, "--no-warn-script-location")
        return
    }

    $pth = Get-ChildItem -Path $PythonDir -Filter "python*._pth" | Select-Object -First 1
    if ($pth) {
        $content = Get-Content $pth.FullName
        $content = $content | ForEach-Object {
            if ($_ -eq "#import site") { "import site" } else { $_ }
        }
        if ($content -notcontains "Lib\site-packages") {
            $content += "Lib\site-packages"
        }
        if ($content -notcontains "Lib") {
            $content = @("Lib") + $content
        }
        if (-not $DryRun) {
            Set-Content -Path $pth.FullName -Value $content -Encoding ASCII
        }
    }

    $getPip = Join-Path $DownloadsDir "get-pip.py"
    Download-File $GetPipUrl $getPip
    Invoke-Logged $pythonExe @($getPip, "--no-warn-script-location")
}

function Install-Mpv {
    $mpvExe = Join-Path $MpvDir "mpv.exe"
    $versionMarker = Join-Path $MpvDir "portable-build-tag.txt"
    $installedTag = if (Test-Path $versionMarker) {
        (Get-Content -Raw -LiteralPath $versionMarker).Trim()
    } else {
        ""
    }
    if ((Test-Path $mpvExe) -and $installedTag -eq $MpvBuildTag) {
        Write-Step "Portable mpv $MpvBuildTag already exists"
        return
    }
    Write-Step "Installing portable mpv Windows build $MpvBuildTag"
    if ($DryRun) {
        $archive = Join-Path $DownloadsDir $MpvAssetName
    } elseif ($SkipDownloads) {
        $archive = Join-Path $DownloadsDir $MpvAssetName
        if (-not (Test-Path $archive)) {
            throw "Put $MpvAssetName into $DownloadsDir or remove -SkipDownloads."
        }
    } else {
        $archive = Join-Path $DownloadsDir $MpvAssetName
        Download-File $MpvAssetUrl $archive
    }
    $tmp = Join-Path $PortableDir "_mpv_extract"
    if ((Test-Path $tmp) -and -not $DryRun) {
        Remove-Item -Path $tmp -Recurse -Force
    }
    Expand-7zArchive $archive $tmp
    if (-not $DryRun) {
        $found = Get-ChildItem -Path $tmp -Recurse -File -Filter "mpv.exe" | Select-Object -First 1
        if (-not $found) {
            throw "mpv.exe not found after extracting $archive"
        }
        $root = Split-Path -Parent $found.FullName
        if (Test-Path $MpvDir) {
            Remove-Item -Path $MpvDir -Recurse -Force
        }
        Move-Item -Path $root -Destination $MpvDir
        Set-Content -LiteralPath $versionMarker -Value $MpvBuildTag -Encoding ASCII
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-Ffmpeg {
    $ffmpegExe = Join-Path $ToolsDir "ffmpeg.exe"
    $versionPattern = '^ffmpeg version ' + [regex]::Escape($FfmpegVersion) + '(?:[-\s]|$)'
    if ((Test-Path $ffmpegExe) -and (Test-Path (Join-Path $ToolsDir "ffprobe.exe"))) {
        $versionOutput = @(& $ffmpegExe -version 2>$null)
        $installedVersion = $versionOutput | Select-Object -First 1
        if ($LASTEXITCODE -eq 0 -and $installedVersion -match $versionPattern) {
            Write-Step "Portable ffmpeg $FfmpegVersion already exists"
            return
        }
    }
    Write-Step "Installing portable ffmpeg $FfmpegVersion for test media conversion"
    $zip = Join-Path $DownloadsDir "ffmpeg-$FfmpegVersion-essentials_build.zip"
    Download-File $FfmpegZipUrl $zip
    $tmp = Join-Path $PortableDir "_ffmpeg_extract"
    if ((Test-Path $tmp) -and -not $DryRun) {
        Remove-Item -Path $tmp -Recurse -Force
    }
    Expand-Zip $zip $tmp
    if (-not $DryRun) {
        $bin = Get-ChildItem -Path $tmp -Recurse -Directory -Filter "bin" | Select-Object -First 1
        if (-not $bin) {
            throw "ffmpeg bin directory not found after extracting $zip"
        }
        $versionOutput = @(& (Join-Path $bin.FullName "ffmpeg.exe") -version 2>$null)
        $downloadedVersion = $versionOutput | Select-Object -First 1
        if ($LASTEXITCODE -ne 0 -or $downloadedVersion -notmatch $versionPattern) {
            throw "Downloaded ffmpeg does not match pinned version $FfmpegVersion (exit ${LASTEXITCODE}): $downloadedVersion"
        }
        Copy-Item -Path (Join-Path $bin.FullName "ffmpeg.exe") -Destination $ToolsDir -Force
        Copy-Item -Path (Join-Path $bin.FullName "ffprobe.exe") -Destination $ToolsDir -Force
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Test-PythonModule {
    param(
        [string]$PythonExe,
        [string]$Code,
        [switch]$ShowOutput,
        [int]$TimeoutSeconds = 60
    )

    if (-not (Test-Path $PythonExe)) {
        return $false
    }
    Ensure-Directory $CacheDir
    $scriptPath = Join-Path $CacheDir ("python-check-" + [Guid]::NewGuid().ToString("N") + ".py")
    $stdoutPath = Join-Path $CacheDir ("python-check-" + [Guid]::NewGuid().ToString("N") + ".out")
    $stderrPath = Join-Path $CacheDir ("python-check-" + [Guid]::NewGuid().ToString("N") + ".err")
    Set-PortablePythonEnvironment
    try {
        Set-Content -Path $scriptPath -Value $Code -Encoding UTF8
        $p = Start-Process -FilePath $PythonExe -ArgumentList ('"{0}"' -f $scriptPath) -WorkingDirectory $ProjectRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
        $null = $p.Handle
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            $p.Kill()
            $p.WaitForExit()
            Write-Warn "Portable Python self-test timed out after ${TimeoutSeconds}s."
            return $false
        }
        if ($ShowOutput) {
            if (Test-Path $stdoutPath) {
                Get-Content -LiteralPath $stdoutPath | ForEach-Object { Write-Host $_ }
            }
            if (Test-Path $stderrPath) {
                Get-Content -LiteralPath $stderrPath | ForEach-Object { Write-Host $_ }
            }
        }
        return ($p.ExitCode -eq 0)
    } finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stdoutPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stderrPath -Force -ErrorAction SilentlyContinue
    }
}

function Remove-StalePipUninstallDirs {
    $sitePackages = Join-Path $PythonDir "Lib\site-packages"
    if (-not (Test-Path $sitePackages)) {
        return
    }
    Get-ChildItem -Path $sitePackages -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "^~(orch|riton|unctorch)" } |
        ForEach-Object {
            Write-Warn "Removing stale pip uninstall directory: $($_.FullName)"
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
}

function Test-CorePythonPackages {
    param([string]$PythonExe)
    $code = @"
import importlib.util
import importlib.metadata as md

expected = {
    "jellyfin-mpv-shim": "$ShimVersion",
    "jellyfin-apiclient-python": "$JellyfinApiClientVersion",
    "python-mpv": "$PythonMpvVersion",
    "python-mpv-jsonipc": "$PythonMpvJsonIpcVersion",
    "pywin32": "$PyWin32Version",
    "vapoursynth": "$VapourSynthVersion",
    "vsrife": "$VsrifeVersion",
    "certifi": "$CertifiVersion",
    "numpy": "$NumpyVersion",
    "requests": "$RequestsVersion",
    "websocket-client": "$WebSocketClientVersion",
    "pillow": "$PillowVersion",
}
for name, version in expected.items():
    if md.version(name) != version:
        raise SystemExit(1)

mods = ["jellyfin_mpv_shim", "vapoursynth", "vsrife", "appdirs", "win32api"]
missing = [m for m in mods if importlib.util.find_spec(m) is None]
raise SystemExit(1 if missing else 0)
"@
    return (Test-PythonModule $PythonExe $code)
}

function Test-CudaTorch {
    param([string]$PythonExe, [switch]$ShowOutput)
    $code = @"
import torch
expected = "$TorchVersion"
assert torch.__version__ == expected + "+$TorchCudaTag" and torch.version.cuda == "$TorchCudaVersion", (torch.__version__, torch.version.cuda)
assert torch.backends.cuda.is_built() and torch.cuda.is_available(), "CUDA unavailable"
torch.ones(1, device="cuda")
"@
    return (Test-PythonModule $PythonExe $code -ShowOutput:$ShowOutput)
}

function Test-TensorRtPackages {
    param([string]$PythonExe, [switch]$ShowOutput)
    $version = if ($SelectedRifeBackend -eq "rtx") { $TensorRtRtxVersion } else { $TensorRtVersion }
    $code = @"
import importlib
import importlib.metadata as md
import importlib.util
import re
import torch
backend = "$SelectedRifeBackend"
runtime = "tensorrt-rtx" if backend == "rtx" else "tensorrt"
bridge = "torch-" + runtime
names = {re.sub(r"[-_.]+", "-", d.metadata["Name"]).lower(): d.version for d in md.distributions() if d.metadata["Name"]}
required = {runtime, runtime + "-cu13", runtime + "-cu13-bindings", runtime + "-cu13-libs"}
expected = required | {bridge} if backend != "torch" else set()
assert {n for n in names if n.startswith(("tensorrt", "torch-tensorrt"))} == expected, "Conflicting or missing TensorRT distributions"
for family in ("tensorrt", "tensorrt_rtx"):
    if backend == "torch" or family != runtime.replace("-", "_"):
        for suffix in ("", "_bindings", "_libs"):
            assert importlib.util.find_spec(family + suffix) is None, "Conflicting bindings: " + family + suffix
if backend == "torch":
    assert importlib.util.find_spec("torch_tensorrt") is None
    raise SystemExit(0)
assert all(names[n] == "$version" for n in required), "TensorRT package version mismatch"
assert names[bridge].split("+")[0] == "$TorchTensorRtVersion", "Torch-TensorRT version mismatch"
trt = importlib.import_module(runtime.replace("-", "_"))
import torch_tensorrt
assert trt.__version__ == "$version"
assert callable(torch_tensorrt.dynamo.compile)
"@
    return (Test-PythonModule $PythonExe $code -ShowOutput:$ShowOutput)
}

function Test-RifeBackendInference {
    param([string]$PythonExe)
    $code = @"
import os
import tempfile
import numpy as np
import torch
import vapoursynth as vs
from vsrife import rife
os.environ["RIFE_TRT_BACKEND"] = "$SelectedRifeBackend"
torch.ones(1, device="cuda")
fmt = vs.RGBS if "$SelectedRifePrecision" == "fp32" else vs.RGBH
base = vs.core.std.BlankClip(width=256, height=256, format=fmt, length=2)
x = np.linspace(0, 1, 256, dtype=np.float32)
def motion(n, f):
    out = f.copy()
    for plane in range(3):
        np.asarray(out[plane])[:] = np.roll(x, n * 12)[None, :]
    return out
clip = vs.core.std.ModifyFrame(base, base, motion)
with tempfile.TemporaryDirectory() as cache:
    args = dict(model="4.26", factor_num=2, auto_download=False)
    ref = np.stack([np.asarray(p, dtype=np.float32) for p in rife(clip, **args).get_frame(1)])
    if "$SelectedRifeBackend" != "torch":
        out = rife(clip, trt=True, trt_cache_dir=cache, **args)
        frame = np.stack([np.asarray(p, dtype=np.float32) for p in out.get_frame(1)])
    else:
        frame = ref
    mae = float(np.abs(frame - ref).mean())
    print(f"RIFE $SelectedRifeBackend/${SelectedRifePrecision}: range={frame.min():.5f}..{frame.max():.5f}, MAE={mae:.6f}")
    assert np.isfinite(frame).all() and frame.min() >= -0.1 and frame.max() <= 1.1 and mae < 0.03
"@
    if (-not (Test-PythonModule $PythonExe $code -ShowOutput -TimeoutSeconds 240)) {
        throw "RIFE $SelectedRifeBackend/$SelectedRifePrecision GPU inference self-test failed."
    }
}

function Read-RifeBackendProfile {
    if (Test-Path -LiteralPath $RifeProfilePath) {
        try {
            return (Read-Utf8Text $RifeProfilePath | ConvertFrom-Json)
        } catch {
            Write-Warn "Ignoring invalid RIFE backend profile. Rerun install to regenerate it."
        }
    }
}

function Select-RifeBackend {
    $installed = Read-RifeBackendProfile
    $blackwell = (Get-NvidiaGpuGeneration) -ge 50
    $script:SelectedRifeBackend = if ($RifeTrtBackend -ne "auto") { $RifeTrtBackend }
        elseif ($blackwell -and (-not $installed -or
            ($installed.backend -eq "standard" -and $installed.precision -ne "fp32"))) { "rtx" }
        elseif ($installed.backend -in @("standard", "rtx", "torch")) { $installed.backend }
        else { "standard" }
    $script:SelectedRifePrecision = if ($RifePrecision) { $RifePrecision }
        elseif ($installed.backend -eq $SelectedRifeBackend -and $installed.precision -in @("mixed", "fp32")) { $installed.precision }
        else { "mixed" }
    if ($blackwell -and $SelectedRifeBackend -eq "standard" -and $SelectedRifePrecision -eq "mixed") {
        if (-not ($AllowExperimentalBlackwellStandardMixed -and $RifeTrtBackend -eq "standard" -and $RifePrecision -eq "mixed")) {
            throw "Standard TensorRT mixed can corrupt frames on RTX 50-series. Use RTX or standard FP32. For comparison testing only, explicitly pass -RifeTrtBackend standard -RifePrecision mixed -AllowExperimentalBlackwellStandardMixed."
        }
        Write-Warn "Experimental Blackwell standard/mixed mode: stop playback if interpolated frames are corrupted. An automatic install will select RTX again."
    }
    Write-Step "RIFE profile: $SelectedRifeBackend / $SelectedRifePrecision"
}

function Write-RifeBackendProfile {
    param([string]$PythonExe)
    $probe = & $PythonExe -c 'import json, torch; print(json.dumps(dict(torch=torch.__version__, cuda=torch.version.cuda, gpu=torch.cuda.get_device_name(0))))'
    if ($LASTEXITCODE -ne 0) { throw "Could not identify portable PyTorch/GPU for RIFE cache isolation." }
    $hardware = $probe | ConvertFrom-Json
    $torch, $cuda, $gpu = $hardware.torch, $hardware.cuda, $hardware.gpu
    if (-not ($torch -and $cuda -and $gpu)) { throw "Incomplete portable PyTorch/GPU identity." }
    $version = switch ($SelectedRifeBackend) {
        "standard" { $TensorRtVersion }
        "rtx" { $TensorRtRtxVersion }
        "torch" { "none" }
    }
    $bridge = if ($SelectedRifeBackend -eq "torch") { "none" } else {
        $name = if ($SelectedRifeBackend -eq "rtx") { "torch-tensorrt-rtx" } else { "torch-tensorrt" }
        & $PythonExe -c "from importlib.metadata import version; print(version('$name'))"
        if ($LASTEXITCODE -ne 0) { throw "Could not identify installed $name." }
    }
    $identity = @($bridge, $torch, $cuda, $gpu) -join "|"
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $fingerprint = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity))).Replace("-", "").Substring(0, 16).ToLowerInvariant()
    } finally { $sha.Dispose() }
    $namespace = "v2-$SelectedRifeBackend-$version-$SelectedRifePrecision-$fingerprint"
    $profile = [ordered]@{
        backend = $SelectedRifeBackend; version = $version; precision = $SelectedRifePrecision
        bridge = $bridge; torch = $torch; cuda = $cuda; gpu = $gpu; namespace = $namespace
    }
    Write-Utf8NoBom -Path $RifeProfilePath -Value ($profile | ConvertTo-Json)
    Write-Step "RIFE backend $SelectedRifeBackend $version / $SelectedRifePrecision (Torch-TensorRT $bridge)"
}

function Get-CachedWheelRequirement {
    param([string]$Name, [string]$Version)
    $prefix = [regex]::Escape($Name.Replace("-", "_") + "-" + $Version)
    $pattern = '^' + $prefix + '-(?:cp312|py3)-(?:cp312|none)-(?:win_amd64|any)\.whl$'
    $wheel = Get-ChildItem -LiteralPath $DownloadsDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $pattern } | Select-Object -First 1
    if ($wheel) { return ('"{0}"' -f $wheel.FullName) }
    return "$Name==$Version"
}

function Copy-PythonRuntime {
    param([string]$Source, [string]$Destination)
    $prefix = [IO.Path]::GetFullPath($PortableDir).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    foreach ($path in @($Source, $Destination)) {
        if (-not [IO.Path]::GetFullPath($path).StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Python runtime copy must stay inside portable: $path"
        }
    }
    # PyTorch's bundled license paths can exceed MAX_PATH in a staging directory.
    & robocopy.exe $Source $Destination /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Host
    if ($LASTEXITCODE -ge 8) { throw "Python runtime copy failed with robocopy exit code $LASTEXITCODE" }
}

function Install-RifeBackendPackages {
    param([string]$PythonExe)
    $installed = Read-RifeBackendProfile
    if ($installed -and $installed.namespace -like "v2-*" -and
        (Test-CudaTorch $PythonExe) -and (Test-TensorRtPackages $PythonExe)) {
        Update-VsrifeTensorRtPrecision
        if ($installed.backend -ne $SelectedRifeBackend -or $installed.precision -ne $SelectedRifePrecision) {
            Test-RifeBackendInference $PythonExe
        }
        Write-RifeBackendProfile $PythonExe
        return
    }

    # Both distributions install torch_tensorrt into the same path. Stage the
    # replacement so pip or GPU self-test failure leaves the original intact.
    $original = $PythonDir
    # Keep pip's deeply nested bundled licenses below MAX_PATH on stock Windows.
    do {
        $id = [Guid]::NewGuid().ToString("N").Substring(0, 8)
        $stage = Join-Path $PortableDir ("_p" + $id)
        $backup = Join-Path $PortableDir ("_b" + $id)
    } while ((Test-Path -LiteralPath $stage) -or (Test-Path -LiteralPath $backup))
    $committed = $false
    $previousProfile = if (Test-Path $RifeProfilePath) { Read-Utf8Text $RifeProfilePath }
    Write-Step "Staging mutually exclusive RIFE backend: $SelectedRifeBackend"
    try {
        Copy-PythonRuntime $original $stage
        $script:PythonDir = $stage
        $stagedExe = Join-Path $stage "python.exe"
        Set-PortablePythonEnvironment
        $packages = & $stagedExe -c "import importlib.metadata as m; print('\n'.join(d.metadata['Name'] for d in m.distributions() if (d.metadata['Name'] or '').lower().replace('_','-').startswith(('tensorrt', 'torch-tensorrt'))))"
        if ($LASTEXITCODE -ne 0) { throw "Could not enumerate installed TensorRT packages." }
        $packages = @($packages | Where-Object { $_ })
        if ($packages.Count) {
            Invoke-Logged $stagedExe (@("-m", "pip", "uninstall", "-y") + $packages)
        }
        if (-not (Test-CudaTorch $stagedExe)) {
            Write-Step "Installing CUDA PyTorch $TorchVersion in staged runtime"
            $torchArgs = @(
                "-m", "pip", "install", "--no-cache-dir", "--force-reinstall",
                "--find-links", ('"{0}"' -f $DownloadsDir),
                "--index-url", $PyTorchCudaIndex,
                "--extra-index-url", "https://pypi.org/simple",
                (Get-CachedWheelRequirement "torch" "$TorchVersion+$TorchCudaTag"),
                "setuptools<82"
            )
            if ($SkipDownloads) { $torchArgs += "--no-index" }
            Invoke-Logged $stagedExe $torchArgs
        }
        if ($SelectedRifeBackend -ne "torch") {
            $runtime, $version = if ($SelectedRifeBackend -eq "rtx") { "tensorrt-rtx", $TensorRtRtxVersion }
                else { "tensorrt", $TensorRtVersion }
            $requirements = @("$runtime==$version", "${runtime}-cu13==$version", "${runtime}-cu13-bindings==$version",
                "${runtime}-cu13-libs==$version", "torch-${runtime}==$TorchTensorRtVersion", "torch==$TorchVersion+$TorchCudaTag")
            $requirements = @($requirements | ForEach-Object {
                $name, $requiredVersion = $_ -split "==", 2
                Get-CachedWheelRequirement $name $requiredVersion
            })
            $args = @("-m", "pip", "install", "--find-links", ('"{0}"' -f $DownloadsDir),
                "--extra-index-url", $PyTorchCudaIndex, "--extra-index-url", $NvidiaPipIndex) + $requirements
            if ($SkipDownloads) { $args += "--no-index" }
            Invoke-Logged $stagedExe $args
        }
        if (-not ((Test-CudaTorch $stagedExe -ShowOutput) -and (Test-TensorRtPackages $stagedExe -ShowOutput))) {
            throw "TensorRT package isolation/import check failed for $SelectedRifeBackend."
        }
        Invoke-Logged $stagedExe @("-m", "pip", "check")
        Update-VsrifeTensorRtPrecision
        Ensure-RifeModels
        Test-RifeBackendInference $stagedExe

        [IO.Directory]::Move($original, $backup)
        try {
            [IO.Directory]::Move($stage, $original)
            $script:PythonDir = $original
            Set-PortablePythonEnvironment
            Write-RifeBackendProfile $PythonExe
            $committed = $true
        } catch {
            if (Test-Path -LiteralPath $original) { [IO.Directory]::Move($original, $stage) }
            [IO.Directory]::Move($backup, $original)
            if ($null -ne $previousProfile) { Write-Utf8NoBom -Path $RifeProfilePath -Value $previousProfile }
            throw
        }
    } finally {
        $script:PythonDir = $original
        Set-PortablePythonEnvironment
        foreach ($path in @($stage, $backup)) {
            if (Test-Path -LiteralPath $path) {
                $item = Get-Item -LiteralPath $path -Force
                if ($item.Parent.FullName -eq $PortableDir -and
                    -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
                    ($path -ne $backup -or $committed)) {
                    $cleanupPath = if ($PSVersionTable.PSVersion.Major -lt 6) { '\\?\' + $item.FullName } else { $item.FullName }
                    Remove-Item -LiteralPath $cleanupPath -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}

function Install-PythonPackages {
    $pythonExe = Join-Path $PythonDir "python.exe"
    if ($DryRun) {
        Write-Host "DRY-RUN: install jellyfin-mpv-shim, vapoursynth, vsrife, torch, tensorrt into $pythonExe"
        return
    }
    if (-not (Test-Path $pythonExe)) {
        throw "Portable Python is missing: $pythonExe"
    }

    if (Test-CorePythonPackages $pythonExe) {
        Write-Step "Core Python packages already present"
    } else {
        Invoke-Logged $pythonExe @("-m", "pip", "install", "--upgrade", "pip", "wheel", "setuptools<82")
        $packages = @(
            "jellyfin-mpv-shim[gui]==$ShimVersion",
            "jellyfin-apiclient-python==$JellyfinApiClientVersion",
            "python-mpv==$PythonMpvVersion",
            "python-mpv-jsonipc==$PythonMpvJsonIpcVersion",
            "pywin32==$PyWin32Version",
            "vapoursynth==$VapourSynthVersion",
            "vsrife==$VsrifeVersion",
            "certifi==$CertifiVersion",
            "numpy==$NumpyVersion",
            "requests==$RequestsVersion",
            "websocket-client==$WebSocketClientVersion",
            "pillow==$PillowVersion",
            "wheel-stub",
            "appdirs"
        )
        Invoke-Logged $pythonExe (@("-m", "pip", "install", "--upgrade") + $packages)
    }

    Remove-StalePipUninstallDirs
    Install-RifeBackendPackages $pythonExe
}

function Install-ShimFonts {
    $families = @{
        sc = @{ Folder = "notosanssc"; File = "NotoSansSC%5Bwght%5D.ttf"; Name = "Noto Sans SC" }
        tc = @{ Folder = "notosanstc"; File = "NotoSansTC%5Bwght%5D.ttf"; Name = "Noto Sans TC" }
        hk = @{ Folder = "notosanshk"; File = "NotoSansHK%5Bwght%5D.ttf"; Name = "Noto Sans HK" }
        jp = @{ Folder = "notosansjp"; File = "NotoSansJP%5Bwght%5D.ttf"; Name = "Noto Sans JP" }
        kr = @{ Folder = "notosanskr"; File = "NotoSansKR%5Bwght%5D.ttf"; Name = "Noto Sans KR" }
    }
    $family = $families[$CjkFontLanguage]
    Write-Step ("Installing portable CJK UI font: {0} ({1})" -f $family.Name, $CjkFontLanguage)
    Ensure-Directory $FontsDir
    $fontPath = Join-Path $FontsDir "NotoSansCJK-VF.ttf"
    $licensePath = Join-Path $FontsDir "NotoSansCJK-OFL.txt"
    $languagePath = Join-Path $FontsDir "cjk-language.txt"

    # Migrate the first SC-only portable layout without redownloading it.
    $legacyFont = Join-Path $FontsDir "NotoSansSC-VF.ttf"
    $legacyLicense = Join-Path $FontsDir "NotoSansSC-OFL.txt"
    if ($CjkFontLanguage -eq "sc" -and -not (Test-Path $fontPath) -and (Test-Path $legacyFont)) {
        if (-not $DryRun) {
            Move-Item -LiteralPath $legacyFont -Destination $fontPath
            if (Test-Path $legacyLicense) {
                Move-Item -LiteralPath $legacyLicense -Destination $licensePath -Force
            }
            Set-Content -LiteralPath $languagePath -Value "sc" -Encoding ASCII
        }
    }

    $installedLanguage = if (Test-Path $languagePath) {
        (Get-Content -Raw -LiteralPath $languagePath).Trim().ToLowerInvariant()
    } else {
        ""
    }
    $fontReady = (Test-Path $fontPath) -and (Test-Path $licensePath) -and
        ($installedLanguage -eq $CjkFontLanguage)
    if (-not $fontReady) {
        if ($SkipDownloads) {
            throw "Portable CJK font '$CjkFontLanguage' is not installed; rerun without -SkipDownloads to switch fonts."
        }
        $downloadFont = Join-Path $DownloadsDir ("NotoSansCJK-{0}-VF.ttf" -f $CjkFontLanguage)
        $downloadLicense = Join-Path $DownloadsDir ("NotoSansCJK-{0}-OFL.txt" -f $CjkFontLanguage)
        Download-File ("$GoogleFontsRawBase/{0}/{1}" -f $family.Folder, $family.File) $downloadFont
        Download-File ("$GoogleFontsRawBase/{0}/OFL.txt" -f $family.Folder) $downloadLicense
        if (-not $DryRun) {
            $downloaded = Get-Item -LiteralPath $downloadFont
            if ($downloaded.Length -lt 1MB) {
                throw "Downloaded CJK font is unexpectedly small: $downloadFont"
            }
            Copy-Item -LiteralPath $downloadFont -Destination $fontPath -Force
            Copy-Item -LiteralPath $downloadLicense -Destination $licensePath -Force
            Set-Content -LiteralPath $languagePath -Value $CjkFontLanguage -Encoding ASCII
        }
    }

    if (-not $DryRun) {
        $font = Get-Item -LiteralPath $fontPath
        if ($font.Length -lt 1MB) {
            throw "Installed CJK font is unexpectedly small: $fontPath"
        }
    }
}

function Install-KrigChromaExtension {
    $pythonExe = Join-Path $PythonDir "python.exe"
    $source = Join-Path $AssetsDir "python\fsrcnnx_cudnn"
    $target = Join-Path $PythonDir "Lib\site-packages\fsrcnnx_cudnn"

    if (-not (Test-Path $source)) {
        Write-Warn "KrigBilateral chroma package asset is missing; RIFE will use bilinear chroma fallback."
        return
    }
    if (-not (Test-Path $pythonExe)) {
        throw "Portable Python is missing: $pythonExe"
    }

    Write-Step "Installing prebuilt KrigBilateral chroma extension"
    if ($DryRun) {
        Write-Host "DRY-RUN: copy $source -> $target"
        return
    }

    Ensure-Directory (Split-Path -Parent $target)
    Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue
    Ensure-Directory $target
    $nestedTarget = Join-Path $target "fsrcnnx_cudnn"
    Remove-Item -LiteralPath $nestedTarget -Recurse -Force -ErrorAction SilentlyContinue
    Copy-Item -Path (Join-Path $source "*") -Destination $target -Recurse -Force

    $code = @'
import torch
from fsrcnnx_cudnn.chroma_krig import precompile

precompile()
y = torch.full((1, 1, 32, 32), 0.5, device="cuda", dtype=torch.float16)
u = torch.full((1, 1, 16, 16), 0.0, device="cuda", dtype=torch.float16)
v = torch.full((1, 1, 16, 16), 0.0, device="cuda", dtype=torch.float16)
from fsrcnnx_cudnn.chroma_krig import krig_bilateral_chroma
uo, vo = krig_bilateral_chroma(y, u, v, h_out=32, w_out=32)
torch.cuda.synchronize()
assert tuple(uo.shape) == (1, 1, 32, 32)
assert tuple(vo.shape) == (1, 1, 32, 32)
print("krig chroma ok")
'@
    $ok = Test-PythonModule $pythonExe $code -ShowOutput
    if (-not $ok) {
        Write-Warn "KrigBilateral prebuilt extension did not validate; runtime will fall back to bilinear/source-subsampling behavior."
    }
}

function Ensure-RifeModels {
    $pythonExe = Join-Path $PythonDir "python.exe"
    if ($DryRun) {
        Write-Host "DRY-RUN: predownload RIFE 4.26 model"
        return
    }
    if (-not (Test-Path $pythonExe)) {
        throw "Portable Python is missing: $pythonExe"
    }
    $code = @'
from pathlib import Path
from vsrife import model_dir
from vsrife.__main__ import download_model

models = {
    "flownet_v4.26.pkl": "https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.26.pkl",
}

root = Path(model_dir)
root.mkdir(parents=True, exist_ok=True)
for name, url in models.items():
    path = root / name
    if path.exists() and path.stat().st_size > 1024 * 1024:
        print(f"{name}: present")
        continue
    if path.exists():
        path.unlink()
    print(f"{name}: downloading")
    download_model(url)
'@
    Write-Step "Checking RIFE model files"
    Ensure-Directory $CacheDir
    $scriptPath = Join-Path $CacheDir ("rife-models-" + [Guid]::NewGuid().ToString("N") + ".py")
    try {
        Set-Content -Path $scriptPath -Value $code -Encoding UTF8
        Invoke-Logged $pythonExe @($scriptPath)
    } finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
    }
}

function Install-Danmaku {
    $target = Join-Path $MpvConfigDir "scripts\dandanplay"
    Write-Step "Syncing mpv dandanplay danmaku script from upstream"
    $zip = Join-Path $DownloadsDir ("mpv-dandanplay-danmaku-{0}.zip" -f $DanmakuRef.Substring(0, 12))
    if ($SkipDownloads -and (Test-Path (Join-Path $target "main.lua")) -and -not (Test-Path $zip)) {
        Write-Step "Danmaku script already exists; -SkipDownloads set and no cached upstream zip found"
        return
    }
    try {
        Download-File $DanmakuZipUrl $zip
    } catch {
        if (Test-Path (Join-Path $target "main.lua")) {
            Write-Warn "Could not update danmaku script from upstream; keeping existing installed copy. $($_.Exception.Message)"
            return
        }
        throw
    }
    $tmp = Join-Path $PortableDir "_danmaku_extract"
    if ((Test-Path $tmp) -and -not $DryRun) {
        Remove-Item -Path $tmp -Recurse -Force
    }
    Expand-Zip $zip $tmp
    if (-not $DryRun) {
        Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue
        $installPy = Get-ChildItem -Path $tmp -Recurse -File -Filter "install.py" | Select-Object -First 1
        if ($installPy) {
            $pythonExe = Join-Path $PythonDir "python.exe"
            $oldMpvHome = $env:MPV_HOME
            $oldPythonUtf8 = $env:PYTHONUTF8
            $oldPythonIoEncoding = $env:PYTHONIOENCODING
            $env:MPV_HOME = $MpvConfigDir
            $env:PYTHONUTF8 = "1"
            $env:PYTHONIOENCODING = "utf-8"
            try {
                Invoke-Logged $pythonExe @($installPy.FullName)
            } finally {
                $env:MPV_HOME = $oldMpvHome
                $env:PYTHONUTF8 = $oldPythonUtf8
                $env:PYTHONIOENCODING = $oldPythonIoEncoding
            }
        } else {
            $bundle = Get-ChildItem -Path $tmp -Directory | Select-Object -First 1
            Ensure-Directory (Split-Path -Parent $target)
            Copy-Item -Path $bundle.FullName -Destination $target -Recurse -Force
        }
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Update-DanmakuShim3Compatibility {
    $main = Join-Path $MpvConfigDir "scripts\dandanplay\main.lua"
    if (-not (Test-Path $main)) {
        throw "Installed danmaku script is missing: $main"
    }
    Write-Step "Patching danmaku modal UI for Shim 3 mpvtk"
    if ($DryRun) {
        Write-Host "DRY-RUN: patch Shim 3 modal integration in $main"
        return
    }

    # Windows PowerShell 5.1 treats UTF-8 without a BOM as the active ANSI
    # code page unless encoding is explicit. The upstream Lua file contains
    # translated menu labels, so a default Get-Content would corrupt them.
    $content = Read-Utf8Text -Path $main
    $patched = $content
    if ($patched -notmatch 'mpvtk-external-modal') {
        $patched = $patched.Replace(
@'
local function modal_clear_bindings()
'@,
@'
local function shim_external_modal(active)
    mp.commandv("script-message", "mpvtk-external-modal",
                active and "yes" or "no")
end

local function modal_input_get(opts)
    shim_external_modal(true)
    local user_closed = opts.closed
    opts.closed = function(...)
        shim_external_modal(false)
        if user_closed then user_closed(...) end
    end
    local ok, err = pcall(input.get, opts)
    if not ok then
        shim_external_modal(false)
        error(err)
    end
end

local function modal_clear_bindings()
'@
        )
        $patched = $patched.Replace(
@'
    modal.active = nil
end

-- ============================================================================
-- Settings panel  (Shift+F10)
'@,
@'
    modal.active = nil
    shim_external_modal(false)
end

-- ============================================================================
-- Settings panel  (Shift+F10)
'@
        )
        $patched = $patched.Replace(
@'
panel_open = function()
    modal_close()  -- close any other modal
    modal.active = "panel"
'@,
@'
panel_open = function()
    modal_close()  -- close any other modal
    shim_external_modal(true)
    modal.active = "panel"
'@
        )
        $patched = $patched.Replace(
@'
    if #items == 0 then
        mp.osd_message("无结果", 1.5)
        return
    end

    local cursor = 1
'@,
@'
    if #items == 0 then
        mp.osd_message("无结果", 1.5)
        return
    end
    shim_external_modal(true)

    local cursor = 1
'@
        )
        $patched = $patched.Replace('            input.get({', '            modal_input_get({')
        $patched = $patched.Replace('        input.get({', '        modal_input_get({')
        $patched = $patched.Replace(
            'mp.add_key_binding("Shift+F10", "danmaku-panel", panel_open)',
            'mp.add_forced_key_binding("Shift+F10", "danmaku-panel", panel_open)'
        )
        $patched = $patched.Replace(
            'mp.add_key_binding("Ctrl+F10", "danmaku-search", open_search_input)',
            'mp.add_forced_key_binding("Ctrl+F10", "danmaku-search", open_search_input)'
        )
    }

    if ($patched -notmatch 'local function modal_input_get\(opts\)' -or
        $patched -notmatch 'shim_external_modal\(true\)' -or
        $patched -notmatch 'mp\.add_forced_key_binding\("Shift\+F10"' -or
        $patched -notmatch 'mp\.add_forced_key_binding\("Ctrl\+F10"') {
        throw "Danmaku Shim 3 compatibility patch did not match pinned revision $DanmakuRef"
    }
    if ($patched -ne $content) {
        Write-Utf8NoBom -Path $main -Value $patched
    }
}

function Update-ShimPortablePaths {
    $options = Join-Path $PythonDir "Lib\site-packages\jellyfin_mpv_shim\mpv_options.py"
    if (-not (Test-Path $options)) {
        throw "jellyfin-mpv-shim $ShimVersion mpv_options.py is missing: $options"
    }
    Write-Step "Patching shim 3 portable mpv path/config directory"
    if ($DryRun) {
        Write-Host "DRY-RUN: patch portable paths in $options"
        return
    }

    $content = Read-Utf8Text -Path $options
    $patched = $content
    if ($patched -notmatch '(?m)^import os$') {
        $patched = $patched.Replace("import logging`r`nimport platform", "import logging`r`nimport os`r`nimport platform")
        $patched = $patched.Replace("import logging`nimport platform", "import logging`nimport os`nimport platform")
    }
    $patched = $patched.Replace(
@'
    mpv_location = settings.mpv_ext_path
    if (
'@,
@'
    mpv_location = settings.mpv_ext_path
    if mpv_location and not os.path.isabs(mpv_location):
        portable_dir = os.path.dirname(os.path.dirname(sys.executable))
        candidate = os.path.join(portable_dir, mpv_location)
        if os.path.exists(candidate):
            mpv_location = candidate
    if (
'@
    )
    $patched = $patched.Replace(
@'
        mpv_options["config"] = True
        mpv_options["config_dir"] = conffile.confdir(APP_NAME)
'@,
@'
        mpv_options["config"] = True
        mpv_options["config_dir"] = os.environ.get("MPV_HOME") or conffile.confdir(APP_NAME)
'@
    )

    if ($patched -notmatch '(?m)^import os$' -or
        $patched -notmatch 'portable_dir = os\.path\.dirname\(os\.path\.dirname\(sys\.executable\)\)' -or
        $patched -notmatch 'os\.environ\.get\("MPV_HOME"\)') {
        throw "jellyfin-mpv-shim $ShimVersion portable path patch did not match upstream mpv_options.py"
    }
    if ($patched -ne $content) {
        Write-Utf8NoBom -Path $options -Value $patched
    }
}

function Update-ShimPortableFonts {
    $pilfont = Join-Path $PythonDir "Lib\site-packages\jellyfin_mpv_shim\mpvtk\pilfont.py"
    if (-not (Test-Path $pilfont)) {
        throw "jellyfin-mpv-shim $ShimVersion pilfont.py is missing: $pilfont"
    }
    Write-Step "Patching shim 3 CJK font preference"
    if ($DryRun) {
        Write-Host "DRY-RUN: patch portable font path in $pilfont"
        return
    }

    $content = Read-Utf8Text -Path $pilfont
    $patched = $content
    # Remove a preference written by an earlier run so changing the locale is reversible.
    $patched = [Regex]::Replace($patched, '(?m)^\s+"msyh(?:bd)?\.ttc",\r?\n', '')
    $patched = $patched.Replace(
        'os.path.join(_PORTABLE_FONT_DIR, "NotoSansSC-VF.ttf")',
        'os.path.join(_PORTABLE_FONT_DIR, "NotoSansCJK-VF.ttf")'
    )
    if ($patched -notmatch '(?m)^import sys$') {
        $patched = $patched.Replace("import os`r`n", "import os`r`nimport sys`r`n")
        $patched = $patched.Replace("import os`n", "import os`nimport sys`n")
    }
    if ($patched -notmatch '(?m)^_PORTABLE_FONT_DIR = ') {
        $patched = $patched.Replace(
            'log = logging.getLogger("mpvtk.pilfont")',
            'log = logging.getLogger("mpvtk.pilfont")' + "`r`n`r`n" +
            '_PORTABLE_FONT_DIR = os.path.join(' + "`r`n" +
            '    os.path.dirname(os.path.dirname(sys.executable)), "fonts")'
        )
    }
    if ($patched -notmatch 'os\.path\.join\(_PORTABLE_FONT_DIR, "NotoSansCJK-VF\.ttf"\)') {
        $patched = $patched.Replace(
            '    "cjk": [' + "`r`n" + '        "NotoSansCJK-Regular.ttc",',
            '    "cjk": [' + "`r`n" +
            '        os.path.join(_PORTABLE_FONT_DIR, "NotoSansCJK-VF.ttf"),' + "`r`n" +
            '        "NotoSansCJK-Regular.ttc",'
        )
        $patched = $patched.Replace(
            '    "cjk": [' + "`n" + '        "NotoSansCJK-Regular.ttc",',
            '    "cjk": [' + "`n" +
            '        os.path.join(_PORTABLE_FONT_DIR, "NotoSansCJK-VF.ttf"),' + "`n" +
            '        "NotoSansCJK-Regular.ttc",'
        )
    }
    if ($patched -notmatch '(?s)_BOLD = \{.*?"cjk": \[os\.path\.join\(_PORTABLE_FONT_DIR, "NotoSansCJK-VF\.ttf"\)') {
        $patched = $patched.Replace(
            '    "cjk": ["NotoSansCJK-Bold.ttc",',
            '    "cjk": [os.path.join(_PORTABLE_FONT_DIR, "NotoSansCJK-VF.ttf"),' + "`r`n" +
            '            "NotoSansCJK-Bold.ttc",'
        )
    }

    if ($CjkFontLanguage -eq "sc") {
        $patched = [Regex]::Replace(
            $patched,
            '("cjk": \[\r?\n)(\s+os\.path\.join\(_PORTABLE_FONT_DIR, "NotoSansCJK-VF\.ttf"\),)',
            '$1        "msyh.ttc",' + "`r`n" + '$2',
            1
        )
        $patched = [Regex]::Replace(
            $patched,
            '(?s)(_BOLD = \{.*?"cjk": \[)(os\.path\.join\(_PORTABLE_FONT_DIR, "NotoSansCJK-VF\.ttf"\),)',
            '$1"msyhbd.ttc",' + "`r`n" + '            "msyh.ttc",' + "`r`n" + '            $2',
            1
        )
    }

    if ($patched -notmatch '(?m)^import sys$' -or
        $patched -notmatch '(?m)^_PORTABLE_FONT_DIR = ' -or
        $patched -notmatch 'os\.path\.join\(_PORTABLE_FONT_DIR, "NotoSansCJK-VF\.ttf"\)' -or
        ($CjkFontLanguage -eq "sc" -and $patched -notmatch '"msyh\.ttc"') -or
        ($CjkFontLanguage -ne "sc" -and $patched -match '"msyh(?:bd)?\.ttc"')) {
        throw "jellyfin-mpv-shim $ShimVersion portable CJK font patch did not match upstream pilfont.py"
    }
    if ($patched -ne $content) {
        Write-Utf8NoBom -Path $pilfont -Value $patched
    }
}

function Update-ShimExternalModalBridge {
    $renderer = Join-Path $PythonDir "Lib\site-packages\jellyfin_mpv_shim\mpvtk\renderer.lua"
    if (-not (Test-Path $renderer)) {
        throw "jellyfin-mpv-shim $ShimVersion renderer.lua is missing: $renderer"
    }
    Write-Step "Patching Shim 3 external modal bridge"
    if ($DryRun) {
        Write-Host "DRY-RUN: patch external modal bridge in $renderer"
        return
    }

    $content = Read-Utf8Text -Path $renderer
    $patched = $content
    # Windows PowerShell 5.1 used the active ANSI code page when this file was
    # read by older installer revisions. Repair their corrupted UTF-8 ellipsis
    # before applying or validating the bridge patch.
    $ellipsis = [char]0x2026
    $patched = [Regex]::Replace(
        $patched,
        "(?m)^\s*local ell = text_w\([^\r\n]*$",
        "    local ell = text_w('$ellipsis', size, bold)",
        1
    )
    $patched = [Regex]::Replace(
        $patched,
        "(?m)^\s*return table\.concat\(out\) \.\. [^\r\n]*$",
        "    return table.concat(out) .. '$ellipsis'",
        1
    )
    $bullet = [char]0x2022
    $patched = [Regex]::Replace(
        $patched,
        "(?m)^\s*local disp = node\.mask and string\.rep\([^\r\n]*$",
        "    local disp = node.mask and string.rep('$bullet', u8_count(text)) or text",
        1
    )
    if ($patched -notmatch "mpvtk-external-modal") {
        $patched = [Regex]::Replace(
            $patched,
            '(?m)^(local function phud_skip_bind\(\)\r?\n)',
            '$1    if state.external_modal then return end' + "`r`n",
            1
        )
        $patched = [Regex]::Replace(
            $patched,
            '(?m)^(function phud_bind_summon\(\)\r?\n)',
            '$1    if state.external_modal then return end' + "`r`n",
            1
        )
        $patched = [Regex]::Replace(
            $patched,
            '(?m)^(function phud_summon\(src\)\r?\n)',
            '$1    if state.external_modal then return end' + "`r`n",
            1
        )
        $patched = $patched.Replace(
@'
-- What Select or a direction means while the bar is HIDDEN. One
'@,
@'
-- Third-party ASS modals need the playback HUD's bitmap overlays and
-- summon bindings out of the way. Keep HUD mode attached so closing the
-- modal can restore its idle wake surface without reconstructing settings.
mp.register_script_message('mpvtk-external-modal', function(on)
    state.external_modal = (on == 'yes' or on == 'true' or on == '1')
    if state.external_modal then
        if state.phud.shown then phud_hide() end
        phud_unbind_summon()
        phud_skip_hide()
    elseif state.phud.mode and not state.phud.shown then
        phud_bind_summon()
        phud_skip_bind()
    end
    request_render()
end)

-- What Select or a direction means while the bar is HIDDEN. One
'@
        )
    }

    if ($patched -notmatch "mp\.register_script_message\('mpvtk-external-modal'" -or
        $patched -notmatch 'function phud_bind_summon\(\)\r?\n\s+if state\.external_modal' -or
        $patched -notmatch 'function phud_summon\(src\)\r?\n\s+if state\.external_modal') {
        throw "jellyfin-mpv-shim $ShimVersion external modal bridge patch did not match renderer.lua"
    }
    if ($patched -ne $content) {
        Write-Utf8NoBom -Path $renderer -Value $patched
    }
}

function Write-LauncherScripts {
    Write-Step "Writing portable launcher scripts"
    Ensure-Directory $ScriptsDir
    $startMpvBat = Join-Path $ScriptsDir "start-mpv.bat"
    $startMpvVbs = Join-Path $PortableDir "start-mpv.vbs"
    $shimMpvWrapper = Join-Path $PortableDir "mpv-shim-wrapper.cmd"
    $shimEntryPy = Join-Path $ScriptsDir "shim-entry.py"
    $startShimBat = Join-Path $ScriptsDir "start-shim.bat"
    $startShimPs1 = Join-Path $ScriptsDir "start-shim.ps1"
    $configureServerBat = Join-Path $PortableDir "configure-server.bat"
    $configureServerPs1 = Join-Path $PortableDir "configure-server.ps1"
    $stopShimPs1 = Join-Path $ScriptsDir "stop-shim.ps1"
    $stopShimBat = Join-Path $ScriptsDir "stop-shim.bat"
    $registerMpvAssocPs1 = Join-Path $ScriptsDir "register-mpv-file-association.ps1"
    $registerMpvAssocBat = Join-Path $ScriptsDir "register-mpv-file-association.bat"
    $unregisterMpvAssocPs1 = Join-Path $ScriptsDir "unregister-mpv-file-association.ps1"
    $unregisterMpvAssocBat = Join-Path $ScriptsDir "unregister-mpv-file-association.bat"

    $startMpv = @"
@echo off
set "ROOT=%~dp0.."
set "MPV=%ROOT%\mpv\mpv.exe"
set "CFG=%ROOT%\config\mpv"
set "PY=%ROOT%\python"
set PYTHONHOME=%PY%
set PYTHONPATH=%PY%\Lib\site-packages
set PYTHONUTF8=1
set PYTHONIOENCODING=utf-8
set VSSCRIPT_PATH=%PY%\Lib\site-packages\vapoursynth\vsscript.dll
set DANMAKU_CACHE_DIR=%ROOT%\config\cache\danmaku
set RIFE_TRT_CACHE_DIR=%ROOT%\config\cache\rife-trt
set MPV_HOME=%CFG%
set PATH=%PY%;%PY%\Scripts;%PY%\Lib\site-packages;%PY%\Lib\site-packages\vapoursynth;%PY%\Lib\site-packages\torch\lib;%PY%\Lib\site-packages\torch_tensorrt\lib;%PY%\Lib\site-packages\tensorrt_libs;%PY%\Lib\site-packages\tensorrt_rtx_libs;%PATH%
start "" "%MPV%" --config-dir="%CFG%" %*
"@

    $startShimBatText = @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0start-shim.ps1"
"@

    $shimEntryText = @"
from jellyfin_mpv_shim.mpv_shim import main

if __name__ == "__main__":
    main()
"@

    $stopShimBatText = @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop-shim.ps1"
"@

    $registerMpvAssocPs1Text = @'
$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PortableDir = Split-Path -Parent $ScriptDir
$StartMpvExe = Join-Path $PortableDir "MPV Portable.exe"
$StartMpvBat = Join-Path $PortableDir "MPV Portable.bat"
$ProgId = "WindowsJellyfinMpvRife.MPV"
$Extensions = @(
    ".mkv", ".mp4", ".m4v", ".mov", ".avi", ".wmv", ".webm", ".flv", ".ts", ".m2ts",
    ".mpg", ".mpeg", ".ogm", ".ogv", ".3gp", ".3g2", ".vob", ".rm", ".rmvb"
)

function Set-DefaultValue {
    param([string]$Path, [string]$Value)
    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    Set-Item -Path $Path -Value $Value
}

$StartMpvLauncher = if (Test-Path $StartMpvExe) { $StartMpvExe } else { $StartMpvBat }
if (-not (Test-Path $StartMpvLauncher)) { throw "Missing launcher: $StartMpvLauncher" }

$classesRoot = "HKCU:\Software\Classes"
$progRoot = Join-Path $classesRoot $ProgId
Set-DefaultValue $progRoot "MPV Portable"
Set-DefaultValue (Join-Path $progRoot "DefaultIcon") "`"$StartMpvLauncher`",0"
Set-DefaultValue (Join-Path $progRoot "shell\open\command") "`"$StartMpvLauncher`" `"%1`""

$appRoot = "HKCU:\Software\Clients\Media\MPV Portable"
$capRoot = Join-Path $appRoot "Capabilities"
if (-not (Test-Path $capRoot)) {
    New-Item -Path $capRoot -Force | Out-Null
}
Set-ItemProperty -Path $capRoot -Name "ApplicationName" -Value "MPV Portable"
Set-ItemProperty -Path $capRoot -Name "ApplicationDescription" -Value "Portable MPV configured by windows-jellyfin-mpv-rife"
$fileAssocRoot = Join-Path $capRoot "FileAssociations"
if (-not (Test-Path $fileAssocRoot)) {
    New-Item -Path $fileAssocRoot -Force | Out-Null
}

foreach ($ext in $Extensions) {
    $extRoot = Join-Path $classesRoot $ext
    if (-not (Test-Path $extRoot)) {
        New-Item -Path $extRoot -Force | Out-Null
    }
    $openWith = Join-Path $extRoot "OpenWithProgids"
    if (-not (Test-Path $openWith)) {
        New-Item -Path $openWith -Force | Out-Null
    }
    New-ItemProperty -Path $openWith -Name $ProgId -PropertyType String -Value "" -Force | Out-Null
    Set-ItemProperty -Path $fileAssocRoot -Name $ext -Value $ProgId
}

$registeredApps = "HKCU:\Software\RegisteredApplications"
if (-not (Test-Path $registeredApps)) {
    New-Item -Path $registeredApps -Force | Out-Null
}
Set-ItemProperty -Path $registeredApps -Name "MPV Portable" -Value "Software\Clients\Media\MPV Portable\Capabilities"

Write-Host "Registered MPV Portable for current-user Open With entries."
Write-Host "Windows protects default-app selection; choose MPV Portable from Settings > Apps > Default apps, or right-click a video > Open with > Choose another app."
'@

    $registerMpvAssocBatText = @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0register-mpv-file-association.ps1"
pause
"@

    $unregisterMpvAssocPs1Text = @'
$ErrorActionPreference = "Stop"
$ProgId = "WindowsJellyfinMpvRife.MPV"
$Extensions = @(
    ".mkv", ".mp4", ".m4v", ".mov", ".avi", ".wmv", ".webm", ".flv", ".ts", ".m2ts",
    ".mpg", ".mpeg", ".ogm", ".ogv", ".3gp", ".3g2", ".vob", ".rm", ".rmvb"
)

$classesRoot = "HKCU:\Software\Classes"
foreach ($ext in $Extensions) {
    $openWith = Join-Path (Join-Path $classesRoot $ext) "OpenWithProgids"
    if (Test-Path $openWith) {
        Remove-ItemProperty -Path $openWith -Name $ProgId -ErrorAction SilentlyContinue
    }
}

$progRoot = Join-Path $classesRoot $ProgId
if (Test-Path $progRoot) {
    Remove-Item -LiteralPath $progRoot -Recurse -Force
}

Remove-ItemProperty -Path "HKCU:\Software\RegisteredApplications" -Name "MPV Portable" -ErrorAction SilentlyContinue
$appRoot = "HKCU:\Software\Clients\Media\MPV Portable"
if (Test-Path $appRoot) {
    Remove-Item -LiteralPath $appRoot -Recurse -Force
}

Write-Host "Unregistered MPV Portable Open With entries for the current user."
Write-Host "If Windows still shows it in Default apps, restart Explorer or sign out and back in."
'@

    $unregisterMpvAssocBatText = @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0unregister-mpv-file-association.ps1"
pause
"@

    $rootMpvBatText = @"
@echo off
call "%~dp0scripts\start-mpv.bat" %*
"@

    $rootStartShimBatText = @"
@echo off
call "%~dp0scripts\start-shim.bat"
"@

    $rootStopShimBatText = @"
@echo off
call "%~dp0scripts\stop-shim.bat"
"@

$startShim = @'
$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PortableDir = Split-Path -Parent $ScriptDir
$PythonExe = Join-Path $PortableDir "python\python.exe"
$MpvExe = Join-Path $PortableDir "mpv\mpv.exe"
$ConfigDir = Join-Path $PortableDir "config"
$ShimConfigDir = Join-Path $ConfigDir "jellyfin-mpv-shim"
$MpvConfigDir = Join-Path $ConfigDir "mpv"
$LogDir = Join-Path $ConfigDir "logs"
$CacheDir = Join-Path $ConfigDir "cache"
$PidFile = Join-Path $CacheDir "shim.pid"
$Today = Get-Date -Format "yyyy-MM-dd"
$LauncherLog = Join-Path $LogDir "shim_launcher_$Today.log"
$StdOutLog = Join-Path $LogDir "shim_stdout_$Today.log"
$StdErrLog = Join-Path $LogDir "shim_stderr_$Today.log"

function Write-LauncherLog {
    param([string]$Message)
    if (-not (Test-Path $LogDir)) {
        New-Item -ItemType Directory -Path $LogDir | Out-Null
    }
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $LauncherLog -Value "[$timestamp] $Message" -Encoding UTF8
}

function Test-ShimProcess {
    param([int]$ProcessId)
    try {
        $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $ProcessId" -ErrorAction Stop
        if (-not $proc -or -not $proc.ExecutablePath) { return $false }
        $actualExe = [System.IO.Path]::GetFullPath($proc.ExecutablePath)
        $expectedExe = [System.IO.Path]::GetFullPath($PythonExe)
        $commandLine = [string]$proc.CommandLine
        return (
            $actualExe.Equals($expectedExe, [System.StringComparison]::OrdinalIgnoreCase) -and
            $commandLine.Contains("shim-entry.py") -and
            $commandLine.Contains($ShimConfigDir)
        )
    } catch {
        return $false
    }
}

try {
    if (-not (Test-Path $PythonExe)) { throw "python.exe not found: $PythonExe" }
    if (-not (Test-Path $MpvExe)) { throw "mpv.exe not found: $MpvExe" }
    if (-not (Test-Path $ShimConfigDir)) { New-Item -ItemType Directory -Path $ShimConfigDir | Out-Null }
    if (-not (Test-Path $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir | Out-Null }

    if (Test-Path $PidFile) {
        $oldPidText = Get-Content -Raw -LiteralPath $PidFile -ErrorAction SilentlyContinue
        $oldPid = 0
        if ([int]::TryParse(($oldPidText -as [string]).Trim(), [ref]$oldPid)) {
            if (Test-ShimProcess $oldPid) {
                Write-LauncherLog "jellyfin-mpv-shim already running, PID=$oldPid"
                exit 0
            }
            Write-LauncherLog "Removing stale shim PID file, PID=$oldPid is not this portable shim"
        }
        Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
    }

    $PythonDir = Split-Path -Parent $PythonExe
    $env:PYTHONHOME = $PythonDir
    $env:PYTHONPATH = Join-Path $PythonDir "Lib\site-packages"
    $env:PYTHONUTF8 = "1"
    $env:PYTHONIOENCODING = "utf-8"
    $env:VSSCRIPT_PATH = Join-Path $PythonDir "Lib\site-packages\vapoursynth\vsscript.dll"
    $env:PATH = "$PythonDir;$(Join-Path $PythonDir 'Scripts');$(Join-Path $PythonDir 'Lib\site-packages');$(Join-Path $PythonDir 'Lib\site-packages\vapoursynth');$(Join-Path $PythonDir 'Lib\site-packages\torch\lib');$(Join-Path $PythonDir 'Lib\site-packages\torch_tensorrt\lib');$(Join-Path $PythonDir 'Lib\site-packages\tensorrt_libs');$(Join-Path $PythonDir 'Lib\site-packages\tensorrt_rtx_libs');$env:PATH"
    $env:MPV_HOME = $MpvConfigDir
    $env:DANMAKU_CACHE_DIR = Join-Path $CacheDir "danmaku"
    $env:RIFE_TRT_CACHE_DIR = Join-Path $CacheDir "rife-trt"
    $argList = @(
        (Join-Path $ScriptDir "shim-entry.py"),
        "--gui",
        "--config", $ShimConfigDir
    )

    Write-LauncherLog "Starting shim with config: $ShimConfigDir"
    $proc = Start-Process -FilePath $PythonExe -ArgumentList $argList -WorkingDirectory $PortableDir -RedirectStandardOutput $StdOutLog -RedirectStandardError $StdErrLog -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 3
    if (Test-ShimProcess $proc.Id) {
        Set-Content -LiteralPath $PidFile -Value $proc.Id -Encoding ASCII
        Write-LauncherLog "jellyfin-mpv-shim running, PID=$($proc.Id)"
        exit 0
    }
    Write-LauncherLog "jellyfin-mpv-shim exited shortly after launch"
    exit 1
}
catch {
    Write-LauncherLog "ERROR: $($_.Exception.Message)"
    exit 1
}
'@

$stopShim = @'
$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PortableDir = Split-Path -Parent $ScriptDir
$PythonExe = Join-Path $PortableDir "python\python.exe"
$ShimConfigDir = Join-Path $PortableDir "config\jellyfin-mpv-shim"
$LogDir = Join-Path $PortableDir "config\logs"
$CacheDir = Join-Path $PortableDir "config\cache"
$PidFile = Join-Path $CacheDir "shim.pid"
$Today = Get-Date -Format "yyyy-MM-dd"
$LauncherLog = Join-Path $LogDir "shim_launcher_$Today.log"

function Write-LauncherLog {
    param([string]$Message)
    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $LauncherLog -Value "[$timestamp] $Message" -Encoding UTF8
}

function Test-ShimProcess {
    param([int]$ProcessId)
    try {
        $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $ProcessId" -ErrorAction Stop
        if (-not $proc -or -not $proc.ExecutablePath) { return $false }
        $actualExe = [System.IO.Path]::GetFullPath($proc.ExecutablePath)
        $expectedExe = [System.IO.Path]::GetFullPath($PythonExe)
        $commandLine = [string]$proc.CommandLine
        return (
            $actualExe.Equals($expectedExe, [System.StringComparison]::OrdinalIgnoreCase) -and
            $commandLine.Contains("shim-entry.py") -and
            $commandLine.Contains($ShimConfigDir)
        )
    } catch {
        return $false
    }
}

$pidText = if (Test-Path $PidFile) { Get-Content -Raw -LiteralPath $PidFile -ErrorAction SilentlyContinue } else { "" }
$procId = 0
if ([int]::TryParse(($pidText -as [string]).Trim(), [ref]$procId) -and (Test-ShimProcess $procId)) {
    Write-LauncherLog "Stopping shim PID=$procId"
    & taskkill.exe /PID $procId /T /F 2>$null | Out-Null
    Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
} else {
    Write-LauncherLog "No shim process found"
}
$separators = [char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
$portablePrefix = [System.IO.Path]::GetFullPath($PortableDir).TrimEnd($separators) + [System.IO.Path]::DirectorySeparatorChar
Get-Process -ErrorAction SilentlyContinue | Where-Object {
    if ($_.ProcessName -notin @("mpv", "python")) { return $false }
    try {
        # The process can exit while its executable path is being queried.
        $processPath = $_.Path
        if ([string]::IsNullOrWhiteSpace($processPath)) { return $false }
        $fullPath = [System.IO.Path]::GetFullPath($processPath)
        return $fullPath.StartsWith($portablePrefix, [System.StringComparison]::OrdinalIgnoreCase)
    } catch {
        return $false
    }
} | ForEach-Object {
    Write-LauncherLog "Stopping portable child process $($_.ProcessName) PID=$($_.Id)"
    Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
}
Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
'@

    if (-not $DryRun) {
        Set-Content -Path $startMpvBat -Value $startMpv -Encoding ASCII
        Set-Content -Path $shimEntryPy -Value $shimEntryText -Encoding ASCII
        Set-Content -Path $startShimBat -Value $startShimBatText -Encoding ASCII
        Set-Content -Path $stopShimBat -Value $stopShimBatText -Encoding ASCII
        Set-Content -Path $startShimPs1 -Value $startShim -Encoding ASCII
        Set-Content -Path $stopShimPs1 -Value $stopShim -Encoding ASCII
        Set-Content -Path $registerMpvAssocPs1 -Value $registerMpvAssocPs1Text -Encoding ASCII
        Set-Content -Path $registerMpvAssocBat -Value $registerMpvAssocBatText -Encoding ASCII
        Set-Content -Path $unregisterMpvAssocPs1 -Value $unregisterMpvAssocPs1Text -Encoding ASCII
        Set-Content -Path $unregisterMpvAssocBat -Value $unregisterMpvAssocBatText -Encoding ASCII
        Set-Content -Path $MpvRootLauncherBat -Value $rootMpvBatText -Encoding ASCII
        Set-Content -Path $StartShimRootLauncherBat -Value $rootStartShimBatText -Encoding ASCII
        Set-Content -Path $StopShimRootLauncherBat -Value $rootStopShimBatText -Encoding ASCII
        Remove-Item -LiteralPath `
            (Join-Path $PortableDir "start-mpv.bat"),
            $startMpvVbs,
            $shimMpvWrapper,
            (Join-Path $PortableDir "shim-entry.py"),
            (Join-Path $PortableDir "start-shim.ps1"),
            (Join-Path $PortableDir "stop-shim.ps1"),
            (Join-Path $PortableDir "register-mpv-file-association.bat"),
            (Join-Path $PortableDir "register-mpv-file-association.ps1"),
            (Join-Path $PortableDir "unregister-mpv-file-association.bat"),
            (Join-Path $PortableDir "unregister-mpv-file-association.ps1"),
            (Join-Path $PortableDir "MPV Portable.lnk"),
            $configureServerBat,
            $configureServerPs1,
            (Join-Path $PortableDir "add-server.bat"),
            (Join-Path $PortableDir "add-server.ps1") -Force -ErrorAction SilentlyContinue
    }
}

function Get-CSharpCompiler {
    $cmd = Get-Command csc.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($path in @(
        "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
        "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe"
    )) {
        if (Test-Path $path) { return $path }
    }
    return $null
}

function Export-AssociatedIcon {
    param(
        [string]$SourcePath,
        [string]$IconPath
    )
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($SourcePath)
        if (-not $icon) { return $false }
        $stream = [System.IO.File]::Open($IconPath, [System.IO.FileMode]::Create)
        try {
            $icon.Save($stream)
        } finally {
            $stream.Dispose()
            $icon.Dispose()
        }
        return $true
    } catch {
        return $false
    }
}

function Convert-PngToIcon {
    param(
        [string]$PngPath,
        [string]$IconPath
    )
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $bitmap = [System.Drawing.Bitmap]::new($PngPath)
        try {
            $handle = $bitmap.GetHicon()
            $icon = [System.Drawing.Icon]::FromHandle($handle)
            try {
                $stream = [System.IO.File]::Open($IconPath, [System.IO.FileMode]::Create)
                try {
                    $icon.Save($stream)
                } finally {
                    $stream.Dispose()
                }
            } finally {
                $icon.Dispose()
                Add-Type -Namespace NativeMethods -Name User32 -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool DestroyIcon(System.IntPtr hIcon);' -ErrorAction SilentlyContinue
                [NativeMethods.User32]::DestroyIcon($handle) | Out-Null
            }
        } finally {
            $bitmap.Dispose()
        }
        return $true
    } catch {
        return $false
    }
}

function New-PortableLauncherExe {
    param(
        [string]$OutputPath,
        [string]$RelativeTarget,
        [string]$IconPath = $null
    )
    $compiler = Get-CSharpCompiler
    if (-not $compiler) { return $false }

    Ensure-Directory $CacheDir
    $sourcePath = Join-Path $CacheDir ("launcher-" + [Guid]::NewGuid().ToString("N") + ".cs")
    $escapedTarget = $RelativeTarget.Replace("\", "\\").Replace('"', '\"')
    $source = @"
using System;
using System.Diagnostics;
using System.IO;
using System.Text;

internal static class PortableLauncher {
    private const string RelativeTarget = "$escapedTarget";

    private static string Quote(string value) {
        if (String.IsNullOrEmpty(value)) return "\"\"";
        var sb = new StringBuilder();
        sb.Append('"');
        foreach (char c in value) {
            if (c == '\\' || c == '"') sb.Append('\\');
            sb.Append(c);
        }
        sb.Append('"');
        return sb.ToString();
    }

    private static int Main(string[] args) {
        string baseDir = AppDomain.CurrentDomain.BaseDirectory;
        string target = Path.GetFullPath(Path.Combine(baseDir, RelativeTarget));
        if (!File.Exists(target)) return 2;
        var psi = new ProcessStartInfo();
        psi.FileName = target;
        psi.WorkingDirectory = baseDir;
        psi.UseShellExecute = true;
        psi.WindowStyle = ProcessWindowStyle.Hidden;
        if (args.Length > 0) {
            var sb = new StringBuilder();
            for (int i = 0; i < args.Length; i++) {
                if (i > 0) sb.Append(' ');
                sb.Append(Quote(args[i]));
            }
            psi.Arguments = sb.ToString();
        }
        Process.Start(psi);
        return 0;
    }
}
"@

    try {
        Set-Content -LiteralPath $sourcePath -Value $source -Encoding ASCII
        $args = @("/nologo", "/target:winexe", "/optimize+", "/out:$OutputPath")
        if ($IconPath -and (Test-Path $IconPath)) {
            $args += "/win32icon:$IconPath"
        }
        $args += $sourcePath
        $compilerOutput = & $compiler @args 2>&1
        $ok = ((Test-Path $OutputPath) -and ($LASTEXITCODE -eq 0))
        if (-not $ok -and $compilerOutput) {
            Write-Warn ("Launcher compiler failed for {0}: {1}" -f (Split-Path -Leaf $OutputPath), ($compilerOutput -join " "))
        }
        return $ok
    } finally {
        Remove-Item -LiteralPath $sourcePath -Force -ErrorAction SilentlyContinue
    }
}

function Create-RootLaunchers {
    Write-Step "Creating portable root launchers"
    if ($DryRun) {
        Write-Host "DRY-RUN: create root launchers"
        return
    }

    $mpvIcon = Join-Path $AssetsDir "icons\mpv.ico"
    $shimIcon = Join-Path $AssetsDir "icons\jellyfin.ico"

    $compiled = $true
    $compiled = (New-PortableLauncherExe $MpvRootLauncherExe "scripts\start-mpv.bat" $mpvIcon) -and $compiled
    $compiled = (New-PortableLauncherExe $StartShimRootLauncherExe "scripts\start-shim.bat" $shimIcon) -and $compiled
    $compiled = (New-PortableLauncherExe $StopShimRootLauncherExe "scripts\stop-shim.bat" $shimIcon) -and $compiled

    if ($compiled) {
        Remove-Item -LiteralPath $MpvRootLauncherBat, $StartShimRootLauncherBat, $StopShimRootLauncherBat -Force -ErrorAction SilentlyContinue
        Write-Host "Created root .exe launchers."
    } else {
        Remove-Item -LiteralPath $MpvRootLauncherExe, $StartShimRootLauncherExe, $StopShimRootLauncherExe -Force -ErrorAction SilentlyContinue
        Write-Warn "C# compiler is not available or launcher build failed; using root .bat launchers instead."
    }
}

function Update-ShimConfig {
    Write-Step "Writing shim config mpv path"
    $conf = Join-Path $ShimConfigDir "conf.json"
    if (-not (Test-Path $conf)) {
        Copy-ExampleIfMissing (Join-Path $ExamplesDir "shim-conf.json.example") $conf
    }
    if ($DryRun) {
        Write-Host "DRY-RUN: update $conf"
        return
    }
    $json = Get-Content $conf -Raw | ConvertFrom-Json
    $setJson = {
        param($Object, [string]$Name, $Value)
        if ($Object.PSObject.Properties.Name -contains $Name) {
            $Object.$Name = $Value
        } else {
            $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
        }
    }
    & $setJson $json "mpv_ext" $true
    & $setJson $json "enable_gui" $true
    if ($json.PSObject.Properties.Name -contains "enable_osc") {
        if (-not ($json.PSObject.Properties.Name -contains "osc_style")) {
            & $setJson $json "osc_style" $(if ([bool]$json.enable_osc) { "mpvtk" } else { "none" })
        }
        $json.PSObject.Properties.Remove("enable_osc")
    }
    if (-not ($json.PSObject.Properties.Name -contains "osc_style")) {
        & $setJson $json "osc_style" "mpvtk"
    }
    if (-not ($json.PSObject.Properties.Name -contains "start_minimized")) {
        & $setJson $json "start_minimized" $true
    }
    & $setJson $json "mpv_ext_no_ovr" $false
    & $setJson $json "mpv_ext_path" "mpv\mpv.exe"
    & $setJson $json "mpv_ext_ipc" $null
    & $setJson $json "screenshot_dir" $null
    & $setJson $json "auto_play" $true
    & $setJson $json "playback_timeout" 60
    # Older project releases shortened this to 30 seconds. A failed server
    # check can itself block for about 80 seconds, so an outage kept the shim
    # almost permanently inside network retries. Restore the upstream 3.3
    # interval while preserving any value the user chose explicitly.
    if (-not ($json.PSObject.Properties.Name -contains "health_check_interval") -or $json.health_check_interval -eq 30) {
        & $setJson $json "health_check_interval" 300
    }
    # Jellyfin is normally a network source. The upstream default buffers only
    # one second; use its built-in 20-second/400-MiB preset unless the user has
    # already selected another policy.
    if (-not ($json.PSObject.Properties.Name -contains "network_buffer") -or $json.network_buffer -eq "default") {
        & $setJson $json "network_buffer" "large"
    }
    # Shim's upstream default remote_kbps=10000 can force remote/reverse-proxy
    # Jellyfin sessions into HLS transcode and lose HDR/color metadata. Seed an
    # effectively unlimited default only when the user has not chosen a cap.
    if (-not ($json.PSObject.Properties.Name -contains "remote_kbps")) {
        & $setJson $json "remote_kbps" 2147483
    }
    $jsonText = $json | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText($conf, $jsonText, [System.Text.UTF8Encoding]::new($false))
}

function Remove-LegacyShimMpvCopies {
    Write-Step "Removing legacy copied mpv config from shim config"
    $paths = @(
        "mpv.conf",
        "input.conf",
        "rife-4.26.vpy",
        "scripts",
        "shaders"
    ) | ForEach-Object { Join-Path $ShimConfigDir $_ }
    foreach ($path in $paths) {
        if (Test-Path $path) {
            if ($DryRun) {
                Write-Host "DRY-RUN: remove $path"
            } else {
                Remove-Item -LiteralPath $path -Recurse -Force
            }
        }
    }
}

function Cleanup-Downloads {
    Write-Step "Cleaning generated download/extract caches"
    $paths = @(
        $DownloadsDir,
        (Join-Path $PortableDir "_mpv_extract"),
        (Join-Path $PortableDir "_ffmpeg_extract"),
        (Join-Path $PortableDir "_danmaku_extract"),
        (Join-Path $PortableDir "_tcltk_extract"),
        (Join-Path $PortableDir "_python_layout"),
        (Join-Path $PortableDir "_python_layout_full"),
        (Join-Path $PortableDir "_pyinstaller_extract"),
        (Join-Path $PortableDir "_nuget_check"),
        (Join-Path $PortableDir "_tk_test")
    )
    foreach ($path in $paths) {
        if (Test-Path $path) {
            if ($DryRun) {
                Write-Host "DRY-RUN: remove $path"
            } else {
                Remove-Item -LiteralPath $path -Recurse -Force
            }
        }
    }
    $portablePipIni = Join-Path $PythonDir "pip.ini"
    if (Test-Path $portablePipIni) {
        if ($DryRun) {
            Write-Host "DRY-RUN: remove $portablePipIni"
        } else {
            Remove-Item -LiteralPath $portablePipIni -Force
        }
    }
}

function Cleanup-ObsoleteConfig {
    $legacyRootCache = Join-Path $PortableDir "cache"
    if (Test-Path $legacyRootCache) {
        Write-Step "Removing obsolete portable root cache"
        if ($DryRun) {
            Write-Host "DRY-RUN: remove $legacyRootCache"
        } else {
            Remove-Item -LiteralPath $legacyRootCache -Recurse -Force
        }
    }

    $danmakuDir = Join-Path $ConfigDir "danmaku"
    if (Test-Path $danmakuDir) {
        Write-Step "Removing obsolete config/danmaku"
        if ($DryRun) {
            Write-Host "DRY-RUN: remove $danmakuDir"
        } else {
            Remove-Item -LiteralPath $danmakuDir -Recurse -Force
        }
    }

    foreach ($name in @(
        "rife-4.6-light.vpy",
        "rife-4.6-light-x2.vpy",
        "rife-4.6-light-x3.vpy",
        "rife-4.6-light-x4.vpy"
    )) {
        $path = Join-Path $MpvConfigDir $name
        if (Test-Path $path) {
            Write-Step "Removing obsolete $name"
            if ($DryRun) {
                Write-Host "DRY-RUN: remove $path"
            } else {
                Remove-Item -LiteralPath $path -Force
            }
        }
    }

    $conf = Get-RuntimeConfigMap
    $runtimeUpdates = @{}
    foreach ($key in @("rife_model_720", "rife_model_1080", "rife_model_4k")) {
        if ($conf.Contains($key) -and ([string]$conf[$key]) -match '^4\.6') {
            $runtimeUpdates[$key] = "4.26"
        }
    }
    if ($runtimeUpdates.Count -gt 0) {
        Write-Step "Migrating obsolete RIFE 4.6 runtime profiles to 4.26"
        Set-RuntimeConfigValues $runtimeUpdates
    }

}

function Remove-StaleMpvVapourSynthDlls {
    Write-Step "Removing stale VapourSynth loader DLLs from mpv"
    foreach ($name in @("vsscript.dll", "libvapoursynth.dll")) {
        $path = Join-Path $MpvDir $name
        if (Test-Path $path) {
            if ($DryRun) {
                Write-Host "DRY-RUN: remove $path"
            } else {
                Remove-Item -LiteralPath $path -Force
            }
        }
    }
}

function Sync-VcRuntimeDlls {
    Write-Step "Copying VC runtime DLLs into portable runtime"
    $names = @(
        "vcruntime140.dll",
        "vcruntime140_1.dll",
        "msvcp140.dll",
        "msvcp140_1.dll",
        "msvcp140_2.dll",
        "msvcp140_atomic_wait.dll",
        "msvcp140_codecvt_ids.dll",
        "concrt140.dll"
    )
    $targets = @($PythonDir, $MpvDir)
    foreach ($name in $names) {
        $src = Join-Path $env:SystemRoot "System32\$name"
        if (-not (Test-Path $src)) {
            Write-Warn "VC runtime DLL missing on host: $src"
            continue
        }
        foreach ($target in $targets) {
            $dst = Join-Path $target $name
            if ($DryRun) {
                Write-Host "DRY-RUN: copy $src -> $dst"
            } else {
                try {
                    Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop
                } catch {
                    Write-Warn "Could not update $dst; it may be in use. Existing DLL will be kept."
                }
            }
        }
    }
}

function Configure-VapourSynthPython {
    Write-Step "Configuring VapourSynth for portable Python"
    $pythonExe = Join-Path $PythonDir "python.exe"
    $pythonStableDll = Join-Path $PythonDir "python3.dll"
    if (-not (Test-Path $pythonExe)) {
        Write-Warn "python.exe not found for VapourSynth config: $pythonExe"
        return
    }
    if (Test-Path $pythonStableDll) {
        Write-Host "VapourSynth implicit portable Python config detected."
        return
    }
    if ($DryRun) {
        Write-Host "DRY-RUN: run VapourSynth config"
        return
    }
    Set-PortablePythonEnvironment
    & $pythonExe -m vapoursynth config
    if ($LASTEXITCODE -ne 0) {
        Write-Warn "VapourSynth config returned exit code $LASTEXITCODE"
    }
}


function New-RifeRenderBenchmarkSample {
    param(
        [int]$Width,
        [int]$Height,
        [int]$DurationSeconds = 8
    )

    $ffmpegExe = Join-Path $ToolsDir "ffmpeg.exe"
    if (-not (Test-Path $ffmpegExe)) {
        throw "ffmpeg.exe is missing. Run install first."
    }

    $sampleDir = Join-Path $CacheDir "render-benchmark"
    Ensure-Directory $sampleDir
    $samplePath = Join-Path $sampleDir ("rife-render-{0}x{1}-24fps-{2}s.mp4" -f $Width, $Height, $DurationSeconds)
    if (Test-Path $samplePath) {
        return $samplePath
    }

    Write-Step ("Generating synthetic render benchmark sample {0}x{1} 24fps" -f $Width, $Height)
    if ($DryRun) {
        Write-Host "DRY-RUN: generate $samplePath"
        return $samplePath
    }

    Invoke-Logged $ffmpegExe @(
        "-hide_banner",
        "-loglevel", "error",
        "-y",
        "-f", "lavfi",
        "-i", ("testsrc2=size={0}x{1}:rate=24:duration={2}" -f $Width, $Height, $DurationSeconds),
        "-an",
        "-pix_fmt", "yuv420p",
        "-c:v", "libx264",
        "-preset", "veryfast",
        "-crf", "18",
        $samplePath
    )
    return $samplePath
}

function Precompile-RifeTensorRtEngines {
    if ($SkipRifeTrtPrecompile -or $SelectedRifeBackend -eq "torch") {
        Write-Step "Skipping RIFE TensorRT precompile"
        return
    }
    Write-Step "Precompiling common RIFE engines ($SelectedRifeBackend / $SelectedRifePrecision)"
    if ($DryRun) { return }
    $profile = Read-RifeBackendProfile
    $root = Join-Path $CacheDir "rife-trt"
    $pythonExe = Join-Path $PythonDir "python.exe"
    $builder = Join-Path $MpvConfigDir "rife_trt_build_cache.py"
    Set-PortablePythonEnvironment
    foreach ($size in @("1280x720", "1920x1080", "3840x2160")) {
        $width, $height = $size -split "x"
        $cases = @(@{ Label = "4.26"; Scale = "1" }, @{ Label = "4.26-half"; Scale = "0.5" })
        if ($EnableDownsampled4kVsr -and $height -eq "2160") {
            $cases += @{ Label = "4.26-down1080"; Scale = "1"; Downsample = $true }
        }
        foreach ($case in $cases) {
            $effectiveSize = if ($case.Downsample) { "1920x1080" } else { $size }
            $key = "$($case.Label)-scale-$($case.Scale)-$effectiveSize"
            $args = @(('"{0}"' -f $builder), "--width", $width, "--height", $height, "--scale", $case.Scale,
                "--config-dir", ('"{0}"' -f $MpvConfigDir), "--cache-dir", ('"{0}"' -f $root), "--namespace", $profile.namespace)
            if ($case.Downsample) { $args += "--downsample-1080" }
            Write-Step "Validating RIFE cache: $key"
            try {
                # Factor is not part of the engine ABI; x2 warms the same engine used by x3/x4.
                Invoke-Logged $pythonExe $args
            } catch {
                Write-Warn "RIFE $key failed for $($profile.namespace); see the build logs in $root. Playback remains available."
            }
        }
    }
}

function Get-RuntimeConfigMap {
    $path = Join-Path $MpvConfigDir "runtime.conf"
    $map = [ordered]@{}
    if (Test-Path $path) {
        foreach ($line in Get-Content -LiteralPath $path) {
            if ($line -match '^\s*([A-Za-z0-9_\-]+)\s*=\s*(.*?)\s*$') {
                $map[$Matches[1]] = $Matches[2]
            }
        }
    }
    return $map
}

function Set-RuntimeConfigValues {
    param([hashtable]$Values)

    $path = Join-Path $MpvConfigDir "runtime.conf"
    if (-not (Test-Path $path)) {
        Copy-ExampleIfMissing (Join-Path $ExamplesDir "runtime.conf.example") $path
    }
    if ($DryRun) {
        foreach ($key in $Values.Keys) {
            Write-Host "DRY-RUN: set runtime.conf $key=$($Values[$key])"
        }
        return
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path $path) {
        foreach ($line in Get-Content -LiteralPath $path) {
            $lines.Add($line)
        }
    }
    foreach ($key in $Values.Keys) {
        $found = $false
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match "^\s*$([regex]::Escape($key))\s*=") {
                $lines[$i] = "$key=$($Values[$key])"
                $found = $true
                break
            }
        }
        if (-not $found) {
            $lines.Add("$key=$($Values[$key])")
        }
    }
    Set-Content -LiteralPath $path -Value $lines -Encoding UTF8
}

function Remove-RuntimeConfigKeys {
    param([string[]]$Keys)

    $path = Join-Path $MpvConfigDir "runtime.conf"
    if (-not (Test-Path $path)) {
        return
    }
    if ($DryRun) {
        foreach ($key in $Keys) {
            Write-Host "DRY-RUN: remove runtime.conf $key"
        }
        return
    }

    $patterns = @{}
    foreach ($key in $Keys) {
        $patterns[$key] = "^\s*$([regex]::Escape($key))\s*="
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in Get-Content -LiteralPath $path) {
        $remove = $false
        foreach ($pattern in $patterns.Values) {
            if ($line -match $pattern) {
                $remove = $true
                break
            }
        }
        if (-not $remove) {
            $lines.Add($line)
        }
    }
    Set-Content -LiteralPath $path -Value $lines -Encoding UTF8
}

function Add-RuntimeConfigDefaultValues {
    param([hashtable]$Values)

    $existing = Get-RuntimeConfigMap
    $missing = @{}
    foreach ($key in $Values.Keys) {
        if (-not $existing.Contains($key)) {
            $missing[$key] = $Values[$key]
        }
    }
    if ($missing.Count -gt 0) {
        Set-RuntimeConfigValues $missing
    }
}

function Get-WindowsDisplayRefresh {
    try {
        $typeName = "PortableDisplayMode"
        if (-not ($typeName -as [type])) {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class PortableDisplayMode {
    private const int ENUM_CURRENT_SETTINGS = -1;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE {
        private const int CCHDEVICENAME = 32;
        private const int CCHFORMNAME = 32;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHDEVICENAME)]
        public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHFORMNAME)]
        public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
    }

    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

    public static DEVMODE Current() {
        DEVMODE mode = new DEVMODE();
        mode.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        EnumDisplaySettings(null, ENUM_CURRENT_SETTINGS, ref mode);
        return mode;
    }

    public static DEVMODE MaxRefreshAtCurrentResolution() {
        DEVMODE current = Current();
        if (current.dmPelsWidth <= 0 || current.dmPelsHeight <= 0) {
            return current;
        }

        DEVMODE best = current;
        int bestRefresh = current.dmDisplayFrequency;
        for (int i = 0; ; i++) {
            DEVMODE mode = new DEVMODE();
            mode.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
            if (!EnumDisplaySettings(null, i, ref mode)) {
                break;
            }
            if (mode.dmPelsWidth != current.dmPelsWidth ||
                mode.dmPelsHeight != current.dmPelsHeight) {
                continue;
            }
            if (current.dmBitsPerPel > 0 &&
                mode.dmBitsPerPel > 0 &&
                mode.dmBitsPerPel != current.dmBitsPerPel) {
                continue;
            }
            if (mode.dmDisplayFrequency > bestRefresh) {
                best = mode;
                bestRefresh = mode.dmDisplayFrequency;
            }
        }
        return best;
    }
}
"@
        }
        $current = [PortableDisplayMode]::Current()
        $mode = [PortableDisplayMode]::MaxRefreshAtCurrentResolution()
        if ($mode.dmDisplayFrequency -gt 1) {
            $source = "Windows max display mode refresh at current resolution"
            if ($current.dmDisplayFrequency -eq $mode.dmDisplayFrequency) {
                $source = "Windows current display mode"
            }
            return [pscustomobject]@{
                Refresh = [double]$mode.dmDisplayFrequency
                Width = [int]$mode.dmPelsWidth
                Height = [int]$mode.dmPelsHeight
                Source = $source
            }
        }
    } catch {
        Write-Warn "Could not read Windows display refresh: $($_.Exception.Message)"
    }
    return $null
}

function Get-ConfiguredDisplayRefresh {
    $conf = Get-RuntimeConfigMap
    $configured = 0.0
    if ($conf.Contains("display_refresh") -and [double]::TryParse([string]$conf["display_refresh"], [ref]$configured) -and $configured -gt 0) {
        return [pscustomobject]@{
            Refresh = $configured
            Width = $null
            Height = $null
            Source = "runtime.conf display_refresh"
        }
    }
    $detected = Get-WindowsDisplayRefresh
    if ($detected) {
        return $detected
    }
    return [pscustomobject]@{
        Refresh = 60.0
        Width = $null
        Height = $null
        Source = "fallback default"
    }
}

function Invoke-RifeRuntimeBenchmarkCase {
    param(
        [int]$Width,
        [int]$Height,
        [int]$Factor,
        [string]$Model = "4.26",
        [double]$Scale = 1.0,
        [switch]$UseGpuYuv,
        [switch]$DownsampleTo1080,
        [double]$BudgetMs = 41.667,
        [int]$TimeoutSeconds = 900
    )

    $pythonExe = Join-Path $PythonDir "python.exe"
    if (-not (Test-Path $pythonExe)) {
        throw "python.exe is missing. Run install first."
    }

    $scriptPath = Join-Path $CacheDir ("rife-benchmark-" + [Guid]::NewGuid().ToString("N") + ".py")
    $mpvConfigPath = ConvertTo-Json -InputObject $MpvConfigDir -Compress
    $useGpuYuvPy = if ($UseGpuYuv) { "True" } else { "False" }
    $downsamplePy = if ($DownsampleTo1080) { "True" } else { "False" }
    $code = @"
import json
import statistics
import time
import sys

import vapoursynth as vs

sys.path.insert(0, $mpvConfigPath)
from rife_backend import profile
from rife_vpy_common import _cpu_rife, run_rife_profile

info = profile()
core = vs.core
base = core.std.BlankClip(width=$Width, height=$Height, format=vs.YUV420P10, length=1, fpsnum=24, fpsden=1, color=[512, 512, 512])
base = core.std.SetFrameProps(base, _Matrix=1, _Range=int(vs.Range.RANGE_LIMITED))
clip = (base + core.std.BlankClip(base, color=[544, 512, 512], keep=True)) * 160
args = dict(model="$Model", scale=$Scale, factor_num=$Factor, factor_den=1)

if ${useGpuYuvPy}:
    clip = run_rife_profile(clip, downsample_1080=${downsamplePy}, strict=True, **args)
else:
    width = (($Width * 1080) // $Height) & ~1 if ${downsamplePy} else None
    clip = _cpu_rife(clip, width=width, height=1080 if width else None, **args)

for group in range(8):
    base = group * $Factor
    for offset in range($Factor):
        clip.get_frame(base + offset)

samples = []
early_failed = False
for group in range(8, 32):
    base = group * $Factor
    clip.get_frame(base)
    t0 = time.perf_counter()
    for offset in range(1, $Factor):
        clip.get_frame(base + offset)
    samples.append((time.perf_counter() - t0) * 1000.0)
    if len(samples) >= 6:
        quick = sorted(samples)
        quick_p99 = quick[-1]
        quick_mean = statistics.fmean(samples)
        if quick_p99 > ($BudgetMs * 1.35) and quick_mean > ($BudgetMs * 1.10):
            early_failed = True
            break

ordered = sorted(samples)
p99 = ordered[min(len(ordered) - 1, int(len(ordered) * 0.99))]
print(json.dumps({
    "backend": info["backend"],
    "backend_version": info["version"],
    "precision": info["precision"],
    "width": $Width,
    "height": $Height,
    "factor": $Factor,
    "model": "$Model",
    "scale": $Scale,
    "group_p99_ms": p99,
    "group_mean_ms": statistics.fmean(samples),
    "inserted_frames_per_group": $Factor - 1,
    "samples": len(samples),
    "early_failed": early_failed,
}))
"@

    if ($DryRun) {
        Write-Host "DRY-RUN: benchmark RIFE $Model scale=$Scale $Width x $Height factor $Factor gpuYuv=$UseGpuYuv down1080=$DownsampleTo1080"
        return @{ width = $Width; height = $Height; factor = $Factor; model = $Model; scale = $Scale; group_p99_ms = 0.0; group_mean_ms = 0.0 }
    }

    Set-PortablePythonEnvironment
    $previousInlineTrtBuild = $env:RIFE_ALLOW_INLINE_TRT_BUILD
    $env:RIFE_ALLOW_INLINE_TRT_BUILD = "1"
    Set-Content -LiteralPath $scriptPath -Value $code -Encoding UTF8
    $stdoutPath = Join-Path $LogsDir ("rife-benchmark-" + [Guid]::NewGuid().ToString("N") + ".out.log")
    $stderrPath = Join-Path $LogsDir ("rife-benchmark-" + [Guid]::NewGuid().ToString("N") + ".err.log")
    try {
        Ensure-Directory $LogsDir
        $p = Start-Process -FilePath $pythonExe -ArgumentList @($scriptPath) -WorkingDirectory $ProjectRoot -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            throw "benchmark timed out after ${TimeoutSeconds}s: RIFE $Model scale=$Scale ${Width}x$Height x$Factor gpuYuv=$UseGpuYuv down1080=$DownsampleTo1080"
        }
        $output = @()
        if (Test-Path $stdoutPath) { $output += Get-Content -LiteralPath $stdoutPath }
        if (Test-Path $stderrPath) { $output += Get-Content -LiteralPath $stderrPath }
        if ($p.ExitCode -ne 0) {
            throw "benchmark python failed: $output"
        }
        $jsonLine = $output | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1
        if (-not $jsonLine) {
            throw "benchmark did not return JSON: $output"
        }
        return ($jsonLine | ConvertFrom-Json)
    } finally {
        if ($null -eq $previousInlineTrtBuild) {
            Remove-Item Env:\RIFE_ALLOW_INLINE_TRT_BUILD -ErrorAction SilentlyContinue
        } else {
            $env:RIFE_ALLOW_INLINE_TRT_BUILD = $previousInlineTrtBuild
        }
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
    }
}

function Get-RenderBenchmarkVsrScale {
    param(
        [int]$Width,
        [int]$Height,
        [switch]$DownsampleTo1080,
        [object]$RefreshInfo
    )

    $targetW = 0
    $targetH = 0
    $conf = Get-RuntimeConfigMap
    if ($conf.Contains("vsr_target_w")) {
        [int]::TryParse([string]$conf["vsr_target_w"], [ref]$targetW) | Out-Null
    }
    if ($conf.Contains("vsr_target_h")) {
        [int]::TryParse([string]$conf["vsr_target_h"], [ref]$targetH) | Out-Null
    }
    if (($targetW -le 0 -or $targetH -le 0) -and $RefreshInfo -and $RefreshInfo.Width -and $RefreshInfo.Height) {
        $targetW = [int]$RefreshInfo.Width
        $targetH = [int]$RefreshInfo.Height
    }
    if ($targetW -le 0 -or $targetH -le 0) {
        $displayInfo = Get-WindowsDisplayRefresh
        if ($displayInfo -and $displayInfo.Width -and $displayInfo.Height) {
            $targetW = [int]$displayInfo.Width
            $targetH = [int]$displayInfo.Height
        }
    }
    if ($targetW -le 0 -or $targetH -le 0) {
        return $null
    }

    $effectiveW = $Width
    $effectiveH = $Height
    if ($DownsampleTo1080 -and $Height -gt 1080) {
        $effectiveH = 1080
        $effectiveW = [int](($Width * $effectiveH) / $Height)
        if (($effectiveW % 2) -eq 1) { $effectiveW -= 1 }
    }
    if (-not (($Width -le 1920 -and $Height -le 1080) -or $DownsampleTo1080)) {
        return $null
    }

    $scale = [Math]::Min($targetW / [double]$effectiveW, $targetH / [double]$effectiveH)
    $scale = [Math]::Floor($scale * 10.0) / 10.0
    if ($scale -gt 4.0) { $scale = 4.0 }
    if ($scale -le 1.0) { return $null }
    return $scale
}

function Invoke-RifeRenderBenchmarkCase {
    param(
        [int]$Width,
        [int]$Height,
        [int]$Factor,
        [string]$Model = "4.26",
        [switch]$DownsampleTo1080,
        [object]$RefreshInfo,
        [int]$DurationSeconds = 8,
        [int]$TimeoutSeconds = 0
    )

    $mpvCli = Join-Path $MpvDir "mpv.com"
    if (-not (Test-Path $mpvCli)) {
        throw "mpv.com is missing. Run install first."
    }

    $samplePath = New-RifeRenderBenchmarkSample $Width $Height $DurationSeconds
    $scriptPath = Join-Path $CacheDir ("render-benchmark-" + [Guid]::NewGuid().ToString("N") + ".lua")
    $stdoutPath = Join-Path $LogsDir ("render-benchmark-" + [Guid]::NewGuid().ToString("N") + ".out.log")
    $stderrPath = Join-Path $LogsDir ("render-benchmark-" + [Guid]::NewGuid().ToString("N") + ".err.log")
    $statsLua = @'
local utils = require("mp.utils")
local msg = require("mp.msg")
local emitted = false
local data = {}

local function nprop(name)
    return mp.get_property_number(name, 0) or 0
end

local function sample_stats()
    local pos = nprop("time-pos")
    if pos <= 0 or pos < (data.time_pos or 0) then return end
    data = {
        time_pos = pos,
        frame_drop_count = math.max(nprop("frame-drop-count"), data.frame_drop_count or 0),
        mistimed_frame_count = math.max(nprop("mistimed-frame-count"), data.mistimed_frame_count or 0),
        vo_delayed_frame_count = math.max(nprop("vo-delayed-frame-count"), data.vo_delayed_frame_count or 0),
        display_fps = nprop("display-fps"),
        estimated_vf_fps = nprop("estimated-vf-fps"),
        container_fps = nprop("container-fps"),
    }
end

local function emit_stats()
    if emitted then return end
    emitted = true
    local line = "RENDER_BENCH_JSON:" .. utils.format_json(data)
    msg.info(line)
    io.stderr:write(line .. "\n")
    io.stderr:flush()
end

mp.add_periodic_timer(0.1, sample_stats)
mp.register_event("end-file", emit_stats)
mp.register_event("shutdown", emit_stats)
'@

    $maxBadFrames = [Math]::Max(2, [Math]::Ceiling((24 * $Factor * $DurationSeconds) * 0.005))
    if ($TimeoutSeconds -le 0) {
        $TimeoutSeconds = [int][Math]::Ceiling(($DurationSeconds * 2.0) + 10.0)
    }

    if ($DryRun) {
        Write-Host "DRY-RUN: render benchmark RIFE $Model ${Width}x$Height x$Factor down1080=$DownsampleTo1080"
        return [pscustomobject]@{ frame_drop_count = 0; mistimed_frame_count = 0; vo_delayed_frame_count = 0; bad_frame_count = 0; max_bad_frames = $maxBadFrames; timed_out = $false; timeout_seconds = $TimeoutSeconds; passed = $true }
    }

    Ensure-Directory $LogsDir
    Set-Content -LiteralPath $scriptPath -Value $statsLua -Encoding UTF8
    Set-PortablePythonEnvironment
    $renderConfigDir = Join-Path $CacheDir "render-mpv-config"
    Ensure-Directory $renderConfigDir
    foreach ($name in @(
        "rife-4.26.vpy",
        "rife-4.26-x2.vpy",
        "rife-4.26-x3.vpy",
        "rife-4.26-x4.vpy",
        "rife-4.26-half-x2.vpy",
        "rife-4.26-down1080-x2.vpy",
        "rife-4.26-down1080-x3.vpy",
        "rife-4.26-down1080-x4.vpy",
        "rife_vpy_common.py",
        "rife_backend.py",
        "rife-backend.json",
        "runtime.conf",
        "mpv.conf",
        "vs_gpu_helpers.py"
    )) {
        $src = Join-Path $MpvConfigDir $name
        if (Test-Path $src) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $renderConfigDir $name) -Force
        }
    }

    $vpyModel = $Model
    if ($Model -eq "4.26-half") {
        $vpyName = "rife-4.26-half-x2.vpy"
    } elseif ($Model -eq "4.26-down1080") {
        $vpyName = "rife-4.26-down1080-x$Factor.vpy"
    } else {
        $vpyName = "rife-$vpyModel-x$Factor.vpy"
    }
    $vf = "@rife:vapoursynth=file=~~/$vpyName" + ":buffered-frames=12:concurrent-frames=4"
    $vsrScale = Get-RenderBenchmarkVsrScale $Width $Height -DownsampleTo1080:$DownsampleTo1080 -RefreshInfo $RefreshInfo
    $runtime = Get-RuntimeConfigMap
    $useRtxHdr = $runtime["enable_rtx_hdr"] -notin @("no", "false", "0", "off")
    $targetTrc = ([string]$runtime["playback_trc"]).ToLowerInvariant()
    if ($targetTrc -notin @("pq", "scrgb")) { $targetTrc = "auto" }
    if ($vsrScale) {
        $vf += ",@vsr:d3d11vpp=scale=$vsrScale" + ":scaling-mode=nvidia"
    } elseif ($useRtxHdr) {
        $vf += ",@vsr:d3d11vpp=scale=1"
    }
    if ($useRtxHdr) { $vf += ":nvidia-true-hdr=yes" }

    $args = @(
        "--config-dir=$renderConfigDir",
        "--load-scripts=yes",
        "--script=$scriptPath",
        "--no-audio",
        "--keep-open=no",
        "--length=$DurationSeconds",
        "--vo=gpu-next",
        "--gpu-api=d3d11",
        "--gpu-context=d3d11",
        "--hwdec=d3d11va",
        "--profile=gpu-hq",
        "--video-sync=display-resample",
        "--interpolation=no",
        "--tscale=oversample",
        "--scale=ewa_lanczossharp",
        "--cscale=ewa_lanczossharp",
        "--dscale=mitchell",
        "--correct-downscaling=yes",
        "--linear-downscaling=yes",
        "--sigmoid-upscaling=yes",
        "--deband=yes",
        "--target-colorspace-hint=yes",
        "--target-trc=$targetTrc",
        "--dither-depth=auto",
        "--msg-level=all=warn,cplayer=info,vf=info,d3d11vpp=v",
        "--vf=$vf",
        $samplePath
    )

    $keepLogs = $true
    try {
        $p = Start-Process -FilePath $mpvCli -ArgumentList $args -WorkingDirectory $renderConfigDir -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath -WindowStyle Hidden
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            # The Windows console launcher may own a separate mpv.exe.
            Get-CimInstance Win32_Process -Filter "ParentProcessId = $($p.Id) AND Name = 'mpv.exe'" |
                Where-Object ExecutablePath -eq (Join-Path $MpvDir "mpv.exe") |
                ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            return [pscustomobject]@{
                frame_drop_count = 0
                mistimed_frame_count = 0
                vo_delayed_frame_count = 0
                display_fps = 0.0
                estimated_vf_fps = 0.0
                container_fps = 24.0
                bad_frame_count = $maxBadFrames + 1
                max_bad_frames = $maxBadFrames
                timed_out = $true
                timeout_seconds = $TimeoutSeconds
                passed = $false
            }
        }
        $output = @()
        if (Test-Path $stdoutPath) { $output += Get-Content -LiteralPath $stdoutPath }
        if (Test-Path $stderrPath) { $output += Get-Content -LiteralPath $stderrPath }
        if ($p.ExitCode -ne 0) {
            throw "render benchmark mpv failed: $output"
        }
        $jsonLine = $output | Where-Object { $_ -match '^RENDER_BENCH_JSON:' } | Select-Object -Last 1
        if (-not $jsonLine) {
            throw "render benchmark did not return stats: $output"
        }
        $stats = (($jsonLine -replace '^RENDER_BENCH_JSON:', '') | ConvertFrom-Json)
        $badFrames = [int]$stats.frame_drop_count + [int]$stats.mistimed_frame_count + [int]$stats.vo_delayed_frame_count
        $expectedFps = 24 * $Factor
        $interpolationOk = [double]$stats.time_pos -ge ($DurationSeconds - 0.75) -and
            [math]::Abs([double]$stats.estimated_vf_fps - $expectedFps) -le ($expectedFps * 0.05)
        $filterFailed = $output -match 'Script evaluation failed|Disabling filter|could not init VS|Failed to load VapourSynth'
        $vsrOk = -not $vsrScale -or [bool]($output -match 'NVIDIA RTX Super Resolution enabled')
        $stats | Add-Member -NotePropertyName bad_frame_count -NotePropertyValue $badFrames -Force
        $stats | Add-Member -NotePropertyName max_bad_frames -NotePropertyValue $maxBadFrames -Force
        $stats | Add-Member -NotePropertyName timed_out -NotePropertyValue $false -Force
        $stats | Add-Member -NotePropertyName timeout_seconds -NotePropertyValue $TimeoutSeconds -Force
        $stats | Add-Member -NotePropertyName interpolation_ok -NotePropertyValue $interpolationOk -Force
        $stats | Add-Member -NotePropertyName vsr_ok -NotePropertyValue $vsrOk -Force
        $stats | Add-Member -NotePropertyName passed -NotePropertyValue ($badFrames -le $maxBadFrames -and $interpolationOk -and $vsrOk -and -not $filterFailed) -Force
        $keepLogs = -not $stats.passed
        return $stats
    } finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
        if ($keepLogs) {
            Write-Warn "Render benchmark logs: $stdoutPath / $stderrPath"
        } else {
            Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Measure-RifeRuntimeCapability {
    if (-not $BenchmarkRifeRuntime) {
        return
    }

    Write-Step "Benchmarking local RIFE runtime capability ($SelectedRifeBackend / $SelectedRifePrecision)"
    $refreshInfo = Get-ConfiguredDisplayRefresh
    $refresh = [double]$refreshInfo.Refresh
    if ($refreshInfo.Width -and $refreshInfo.Height) {
        Write-Host ("Using display refresh {0:n2}Hz from {1} ({2}x{3})." -f $refresh, $refreshInfo.Source, $refreshInfo.Width, $refreshInfo.Height)
    } else {
        Write-Host ("Using display refresh {0:n2}Hz from {1}." -f $refresh, $refreshInfo.Source)
    }
    $tiers = @(
        @{ Key = "max_factor_720"; Label = "<=720p"; Width = 1280; Height = 720 },
        @{ Key = "max_factor_1080"; Label = "720p<video<=1080p"; Width = 1920; Height = 1080 },
        @{ Key = "max_factor_4k"; Label = "1080p<video<=4K"; Width = 3840; Height = 2160 }
    )
    $values = @{}
    $measurements = @()

    foreach ($tier in $tiers) {
        $best = 0
        $model = "4.26"
        $useDownsample4k = $EnableDownsampled4kVsr -and ($tier.Height -gt 1080)
        if ($useDownsample4k) {
            $model = "4.26-down1080"
        }
        $sourceBudgetMs = 1000.0 / 24.0
        foreach ($factor in @(4, 3, 2)) {
            if ((24 * $factor) -gt ($refresh + 0.01)) {
                continue
            }
            $result = Invoke-RifeRuntimeBenchmarkCase $tier.Width $tier.Height $factor "4.26" 1.0 -UseGpuYuv -DownsampleTo1080:$useDownsample4k -BudgetMs $sourceBudgetMs
            $measurement = @{ Compute = $result; Downsample = $useDownsample4k }
            $measurements += $measurement
            $labelModel = if ($useDownsample4k) { "4.26 down1080" } else { "4.26 gpu-yuv" }
            Write-Host ("{0} {1} x{2}: group-p99={3:n2}ms, source-budget={4:n2}ms" -f $tier.Label, $labelModel, $factor, [double]$result.group_p99_ms, $sourceBudgetMs)
            if ([double]$result.group_p99_ms -le $sourceBudgetMs) {
                $renderModel = if ($useDownsample4k) { "4.26-down1080" } else { "4.26" }
                $render = Invoke-RifeRenderBenchmarkCase $tier.Width $tier.Height $factor $renderModel -DownsampleTo1080:$useDownsample4k -RefreshInfo $refreshInfo
                $measurement.Render = $render
                $timeoutNote = if ($render.timed_out) { ", timeout>{0}s" -f [int]$render.timeout_seconds } else { "" }
                Write-Host ("{0} render {1} x{2}: bad-frames={3}/{4} (drop={5}, mistimed={6}, delayed={7}{8})" -f $tier.Label, $renderModel, $factor, [int]$render.bad_frame_count, [int]$render.max_bad_frames, [int]$render.frame_drop_count, [int]$render.mistimed_frame_count, [int]$render.vo_delayed_frame_count, $timeoutNote)
                if ($render.passed) {
                    $best = $factor
                    break
                }
                Write-Warn ("{0} {1} x{2} passed RIFE compute but failed real render; trying lower factor." -f $tier.Label, $renderModel, $factor)
            }
        }
        if ($best -lt 2) {
            if ($tier.Height -gt 1080 -and (24 * 2) -le ($refresh + 0.01)) {
                $result = Invoke-RifeRuntimeBenchmarkCase $tier.Width $tier.Height 2 "4.26" 0.5 -UseGpuYuv -BudgetMs $sourceBudgetMs
                $measurement = @{ Compute = $result; Downsample = $false }
                $measurements += $measurement
                Write-Host ("{0} 4.26 x2 scale=0.5 fallback: group-p99={1:n2}ms, source-budget={2:n2}ms" -f $tier.Label, [double]$result.group_p99_ms, $sourceBudgetMs)
                if ([double]$result.group_p99_ms -le $sourceBudgetMs) {
                    $render = Invoke-RifeRenderBenchmarkCase $tier.Width $tier.Height 2 "4.26-half" -RefreshInfo $refreshInfo
                    $measurement.Render = $render
                    $timeoutNote = if ($render.timed_out) { ", timeout>{0}s" -f [int]$render.timeout_seconds } else { "" }
                    Write-Host ("{0} render 4.26-half x2: bad-frames={1}/{2} (drop={3}, mistimed={4}, delayed={5}{6})" -f $tier.Label, [int]$render.bad_frame_count, [int]$render.max_bad_frames, [int]$render.frame_drop_count, [int]$render.mistimed_frame_count, [int]$render.vo_delayed_frame_count, $timeoutNote)
                    if ($render.passed) {
                        $best = 2
                        $model = "4.26-half"
                    } else {
                        Write-Warn ("{0} 4.26-half x2 passed RIFE compute but failed real render." -f $tier.Label)
                    }
                }
            }
            if ($best -lt 2) {
            $best = 0
            }
        }
        $values[$tier.Key] = $best
        $modelKey = $tier.Key -replace '^max_factor_', 'rife_model_'
        $values[$modelKey] = $model
        Write-Host ("{0}: default RIFE {1} x{2}" -f $tier.Label, $model, $best)
    }

    Set-RuntimeConfigValues $values
    if (-not $DryRun) {
        $profile = Read-RifeBackendProfile
        $report = @{ Profile = $profile; Display = $refreshInfo; Measurements = $measurements; RuntimeConfig = $values }
        Write-Utf8NoBom -Path (Join-Path $LogsDir ("rife-benchmark-" + $profile.namespace + ".json")) -Value ($report | ConvertTo-Json -Depth 10)
    }
}

function Set-PortablePythonEnvironment {
    $pythonExe = Join-Path $PythonDir "python.exe"
    if (Test-Path $pythonExe) {
        $env:PYTHONHOME = $PythonDir
        $env:PYTHONPATH = Join-Path $PythonDir "Lib\site-packages"
        $env:VSSCRIPT_PATH = Join-Path $PythonDir "Lib\site-packages\vapoursynth\vsscript.dll"
        $env:RIFE_TRT_CACHE_DIR = Join-Path $CacheDir "rife-trt"
        $env:PATH = "$PythonDir;$(Join-Path $PythonDir 'Scripts');$(Join-Path $PythonDir 'Lib\site-packages');$(Join-Path $PythonDir 'Lib\site-packages\vapoursynth');$(Join-Path $PythonDir 'Lib\site-packages\torch\lib');$(Join-Path $PythonDir 'Lib\site-packages\torch_tensorrt\lib');$(Join-Path $PythonDir 'Lib\site-packages\tensorrt_libs');$(Join-Path $PythonDir 'Lib\site-packages\tensorrt_rtx_libs');$OriginalPath"
    }
}

function Test-NvidiaVideoSuperResolution {
    Write-Step "Checking NVIDIA driver and RTX Video Super Resolution"
    $nvidiaSmi = Get-Command "nvidia-smi.exe" -ErrorAction SilentlyContinue
    if ($nvidiaSmi) {
        & $nvidiaSmi.Source --query-gpu=name,driver_version --format=csv,noheader
    } else {
        Write-Warn "nvidia-smi.exe was not found in PATH. NVIDIA driver may still be installed, but cannot be verified from this shell."
    }

    $matches = @()
    foreach ($root in @("HKCU:\Software\NVIDIA Corporation", "HKLM:\SOFTWARE\NVIDIA Corporation")) {
        if (-not (Test-Path $root)) {
            continue
        }
        try {
            Get-ChildItem -Path $root -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                $item = Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue
                foreach ($prop in $item.PSObject.Properties) {
                    if ($prop.Name -match "(VSR|Video.*Super|Super.*Resolution|RTX.*Video)") {
                        $matches += [PSCustomObject]@{
                            Path = $_.Name
                            Name = $prop.Name
                            Value = $prop.Value
                        }
                    }
                }
            }
        } catch {
            Write-Warn "Registry scan failed under ${root}: $($_.Exception.Message)"
        }
    }

    if ($matches.Count -eq 0) {
        Write-Warn "Could not confirm RTX Video Super Resolution registry state. Confirm it is enabled in NVIDIA App / NVIDIA Control Panel before relying on driver-level upscaling."
        Write-Warn "This installer will not silently enable another upscaling path."
    } else {
        $matches | Format-Table -AutoSize
        Write-Warn "Review the values above. If RTX Video Super Resolution is off, enable it in NVIDIA App / NVIDIA Control Panel."
    }
}

function Test-Mpv {
    $mpvCli = Join-Path $MpvDir "mpv.com"
    if (-not (Test-Path $mpvCli)) {
        throw "mpv.com is missing. Run install first."
    }
    $sample = Join-Path $ProjectRoot "sample-video\sample-20s.mp4"
    if (-not (Test-Path $sample)) {
        throw "Sample video missing: $sample"
    }
    Set-PortablePythonEnvironment
    Invoke-Logged $mpvCli @("--config-dir=$MpvConfigDir", "--load-scripts=no", "--frames=1", "--no-audio", "--msg-level=all=v", $sample)
}

function Test-Rife {
    $mpvCli = Join-Path $MpvDir "mpv.com"
    $sample = Join-Path $ProjectRoot "sample-video\sample-20s.mp4"
    if (-not (Test-Path $mpvCli)) {
        throw "mpv.com is missing. Run install first."
    }
    if (-not (Test-Path $sample)) {
        throw "Sample video missing: $sample"
    }
    Set-PortablePythonEnvironment
    Invoke-Logged $mpvCli @("--config-dir=$MpvConfigDir", "--load-scripts=no", "--vo=null", "--ao=null", "--frames=3", "--msg-level=all=v", "--vf=vapoursynth=file=~~/rife-4.26.vpy", $sample)
}

function Test-All {
    Test-Mpv
    Test-Rife
    $pythonExe = Join-Path $PythonDir "python.exe"
    Set-PortablePythonEnvironment
    Invoke-Logged $pythonExe @("-m", "pip", "check")
    $profile = Read-RifeBackendProfile
    $script:SelectedRifeBackend = $profile.backend
    $ok = (Test-TensorRtPackages $pythonExe -ShowOutput) -and (Test-CudaTorch $pythonExe -ShowOutput)
    if (-not $ok) {
        throw "Python CUDA/VapourSynth/RIFE import test failed."
    }
}

function Create-StartupShortcut {
    Write-Step "Creating current-user Startup shortcut for jellyfin-mpv-shim"
    $startup = [Environment]::GetFolderPath("Startup")
    $lnk = Join-Path $startup "Jellyfin MPV Shim Portable.lnk"
    $target = if (Test-Path $StartShimRootLauncherExe) { $StartShimRootLauncherExe } else { $StartShimRootLauncherBat }
    if ($DryRun) {
        Write-Host "DRY-RUN: create shortcut $lnk -> $target"
        return
    }
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($lnk)
    $shortcut.TargetPath = $target
    $shortcut.WorkingDirectory = $PortableDir
    $shortcut.WindowStyle = 7
    $shortcut.Description = "Start portable jellyfin-mpv-shim"
    if (Test-Path $target) {
        $shortcut.IconLocation = "$target,0"
    }
    $shortcut.Save()
}

function Remove-StartupShortcut {
    $startup = [Environment]::GetFolderPath("Startup")
    $lnk = Join-Path $startup "Jellyfin MPV Shim Portable.lnk"
    if (Test-Path $lnk) {
        if ($DryRun) {
            Write-Host "DRY-RUN: remove $lnk"
        } else {
            Remove-Item $lnk -Force
        }
    }
}

function Install-All {
    Migrate-LegacyLayout
    if (-not $DryRun) {
        $active = Get-Process mpv, python, pythonw, vspipe -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -and $_.Path.StartsWith("$PortableDir\", [StringComparison]::OrdinalIgnoreCase) }
        if ($active) { throw "Close portable mpv and run stop-shim before installing. Wait for any RIFE background build to finish." }
    }
    Initialize-Layout
    Select-RifeBackend
    Install-Python
    Install-PythonPackages
    Initialize-Config
    Update-MpvRuntimePolicyConfig
    Test-NvidiaVideoSuperResolution
    Install-Mpv
    Install-Ffmpeg
    Install-ShimFonts
    Install-KrigChromaExtension
    Ensure-RifeModels
    Install-Danmaku
    Update-DanmakuShim3Compatibility
    Sync-VcRuntimeDlls
    Remove-StaleMpvVapourSynthDlls
    Configure-VapourSynthPython
    Cleanup-ObsoleteConfig
    Precompile-RifeTensorRtEngines
    Measure-RifeRuntimeCapability
    Update-ShimPortablePaths
    Update-ShimPortableFonts
    Update-ShimExternalModalBridge
    Update-ShimConfig
    Remove-LegacyShimMpvCopies
    Write-LauncherScripts
    Create-RootLaunchers
    if (-not $KeepDownloads) {
        Cleanup-Downloads
    }
    Write-Step "Install complete"
    Write-Host "Run: .\$PortableName\MPV Portable.exe or .\$PortableName\MPV Portable.bat"
    Write-Host "Run: .\$PortableName\start-shim.exe or .\$PortableName\start-shim.bat"
}

function Show-Status {
    $profile = Read-RifeBackendProfile
    if ($profile) {
        Write-Host "RIFE backend: $($profile.backend) $($profile.version) / $($profile.precision) (Torch-TensorRT $($profile.bridge))"
    }
    Migrate-LegacyLayout
    Initialize-Layout
    Test-NvidiaVideoSuperResolution
    $mpvRootItem = if (Test-Path $MpvRootLauncherExe) { $MpvRootLauncherExe } else { $MpvRootLauncherBat }
    $startShimRootItem = if (Test-Path $StartShimRootLauncherExe) { $StartShimRootLauncherExe } else { $StartShimRootLauncherBat }
    $stopShimRootItem = if (Test-Path $StopShimRootLauncherExe) { $StopShimRootLauncherExe } else { $StopShimRootLauncherBat }
    $items = @(
        (Join-Path $PortableDir "mpv\mpv.exe"),
        (Join-Path $PortableDir "python\python.exe"),
        (Join-Path $FontsDir "NotoSansCJK-VF.ttf"),
        (Join-Path $ConfigDir "mpv\mpv.conf"),
        (Join-Path $ConfigDir "jellyfin-mpv-shim\conf.json"),
        $mpvRootItem,
        $startShimRootItem,
        $stopShimRootItem,
        (Join-Path $ScriptsDir "start-shim.ps1")
    )
    foreach ($item in $items) {
        if (Test-Path $item) {
            Write-Host "[ok] $item"
        } else {
            Write-Warn "Missing: $item"
        }
    }
}

function Uninstall-Portable {
    Migrate-LegacyLayout
    Write-Step "Removing generated portable runtime while preserving config"
    if (Test-Path $PortableDir) {
        $runtimePaths = @(
            (Join-Path $PortableDir "mpv"),
            (Join-Path $PortableDir "python"),
            (Join-Path $PortableDir "tools"),
            (Join-Path $PortableDir "fonts"),
            (Join-Path $PortableDir "scripts"),
            (Join-Path $PortableDir "_downloads"),
            (Join-Path $PortableDir "_mpv_extract"),
            (Join-Path $PortableDir "_ffmpeg_extract"),
            (Join-Path $PortableDir "_danmaku_extract"),
            (Join-Path $PortableDir "start-mpv.bat"),
            (Join-Path $PortableDir "start-mpv.vbs"),
            $MpvRootLauncherExe,
            $MpvRootLauncherBat,
            (Join-Path $PortableDir "MPV Portable.lnk"),
            $StartShimRootLauncherExe,
            $StartShimRootLauncherBat,
            $StopShimRootLauncherExe,
            $StopShimRootLauncherBat,
            (Join-Path $PortableDir "register-mpv-file-association.bat"),
            (Join-Path $PortableDir "register-mpv-file-association.ps1"),
            (Join-Path $PortableDir "unregister-mpv-file-association.bat"),
            (Join-Path $PortableDir "unregister-mpv-file-association.ps1"),
            (Join-Path $PortableDir "mpv-shim-wrapper.cmd"),
            (Join-Path $PortableDir "shim-entry.py"),
            (Join-Path $PortableDir "start-shim.bat"),
            (Join-Path $PortableDir "start-shim.ps1"),
            (Join-Path $PortableDir "add-server.bat"),
            (Join-Path $PortableDir "add-server.ps1"),
            (Join-Path $PortableDir "configure-server.bat"),
            (Join-Path $PortableDir "configure-server.ps1"),
            (Join-Path $PortableDir "stop-shim.bat"),
            (Join-Path $PortableDir "stop-shim.ps1")
        )
        foreach ($path in $runtimePaths) {
            if (Test-Path $path) {
                if ($DryRun) {
                    Write-Host "DRY-RUN: remove $path"
                } else {
                    Remove-Item -LiteralPath $path -Recurse -Force
                }
            }
        }
    }
    if ($PurgeConfig -and (Test-Path $ConfigDir)) {
        Write-Warn "Purging persistent config because -PurgeConfig was specified"
        if ($DryRun) {
            Write-Host "DRY-RUN: remove $ConfigDir"
        } else {
            Remove-Item -Path $ConfigDir -Recurse -Force
        }
    }
    if ((Test-Path $PortableDir) -and -not (Get-ChildItem -LiteralPath $PortableDir -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $PortableDir -Force -ErrorAction SilentlyContinue
    }
}

switch ($Command) {
    "install" { Install-All }
    "status" { Show-Status }
    "uninstall" { Uninstall-Portable }
    "cleanup" { Cleanup-Downloads; Cleanup-ObsoleteConfig; Remove-LegacyShimMpvCopies }
    "test-mpv" { Test-Mpv }
    "test-rife" { Test-Rife }
    "test-all" { Test-All }
    "start-shim" { & (Join-Path $ScriptsDir "start-shim.ps1") }
    "stop-shim" { & (Join-Path $ScriptsDir "stop-shim.ps1") }
    "create-startup" { Create-StartupShortcut }
    "remove-startup" { Remove-StartupShortcut }
}
