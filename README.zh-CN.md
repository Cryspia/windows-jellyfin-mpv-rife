# windows-jellyfin-mpv-rife

[English](./README.md)

面向 Windows + NVIDIA RTX 显卡的可重复 portable 安装器，用于生成一套自包含的 **mpv + jellyfin-mpv-shim + RIFE 实时插帧 + NVIDIA RTX Video Super Resolution + dandanplay 弹幕** 客户端。

安装完成后，运行时全部位于 `jellyfin-mpv-shim-portable/`。除 NVIDIA 驱动和系统图形栈外，不需要在主机上安装 Python、mpv、VapourSynth、TensorRT、Tk 或 Jellyfin 客户端组件。

## 需求

- Windows 10/11 x64。
- 支持 RTX Video Super Resolution 的 NVIDIA RTX 30 系及以上显卡，以及较新的 NVIDIA Release 驱动。
- NVIDIA App / NVIDIA Control Panel 中已启用 RTX Video Super Resolution。
- 本项目不支持 Intel 或 AMD 显卡。
- PowerShell 7 或 Windows PowerShell。
- 首次安装需要联网下载 Python、mpv、ffmpeg、Python wheels、RIFE 模型和弹幕脚本。

## 使用

如果项目是通过 ZIP 下载或从网络位置复制过来的，Windows 可能会给 `install.ps1` 加上远程文件标记，导致 PowerShell 拒绝直接运行。首次安装前先解除脚本锁定：

```powershell
Unblock-File .\install.ps1
```

`jellyfin-mpv-shim-portable/` 里的启动/停止脚本是 `install.ps1` 在本机生成的，正常安装流程下通常不需要额外 unlock。只有当你把已经生成好的 portable 文件夹从另一台电脑、网络共享或下载压缩包里复制过来时，才需要连 portable 里的 PowerShell 脚本一起解除锁定：

```powershell
Get-ChildItem .\jellyfin-mpv-shim-portable -Recurse -Filter *.ps1 | Unblock-File
```

```powershell
# 完整安装或更新
.\install.ps1 install

# 选择 portable 界面字体的 CJK 字形地区（默认 sc）
.\install.ps1 install -CjkFontLanguage jp

# 更快安装；未缓存的 RIFE 档位会在首次使用时用低优先级后台进程编译
.\install.ps1 install -SkipRifeTrtPrecompile

# 安装时测试本机 RIFE 能力，并把三档默认倍率写入 runtime.conf
.\install.ps1 install -BenchmarkRifeRuntime

# 可选：让 >1080p 视频走 4K -> 1080p GPU 下采样 -> RIFE -> NVIDIA VSR
# 默认关闭；开启后 4K real frame 会经过 1080p 中间流再超分回 4K
.\install.ps1 install -EnableDownsampled4kVsr -BenchmarkRifeRuntime

# 查看状态
.\install.ps1 status

# 启动/停止 jellyfin-mpv-shim
.\install.ps1 start-shim
.\install.ps1 stop-shim

# 本地 mpv 测试
.\install.ps1 test-mpv
.\install.ps1 test-rife
.\install.ps1 test-all

# 创建或移除当前用户开机启动快捷方式
.\install.ps1 create-startup
.\install.ps1 remove-startup

# 删除生成的运行时，默认保留 portable/config
.\install.ps1 uninstall

# 同时删除配置
.\install.ps1 uninstall -PurgeConfig
```

常用入口在安装后生成：

| 文件 | 用途 |
|---|---|
| `jellyfin-mpv-shim-portable/MPV Portable.exe` 或 `.bat` | 使用同一套 portable mpv 配置播放本地文件；有编译器时生成 `.exe`，否则回退 `.bat` |
| `jellyfin-mpv-shim-portable/start-shim.exe` 或 `.bat` | 启动托盘版 Jellyfin 客户端 |
| `jellyfin-mpv-shim-portable/stop-shim.exe` 或 `.bat` | 停止 shim、mpv 和 portable Python 子进程 |
| `jellyfin-mpv-shim-portable/scripts/register-mpv-file-association.bat` | 当前用户注册 MPV Portable 到视频文件的“打开方式”列表 |
| `jellyfin-mpv-shim-portable/scripts/unregister-mpv-file-association.bat` | 移除上述当前用户“打开方式”注册 |

根目录只保留双击入口；其他维护脚本在 `jellyfin-mpv-shim-portable/scripts/`。安装器会优先用系统自带的 .NET C# 编译器生成可固定到开始菜单/任务栏的 `.exe` 启动器；如果目标电脑没有编译器，则自动保留 `.bat` 启动器。Windows 10/11 会保护默认应用选择，安装器不会静默抢占视频文件关联。需要把本项目 MPV 设为默认播放器时，先运行 `scripts/register-mpv-file-association.bat`，再在“设置 > 应用 > 默认应用”里选择 `MPV Portable`，或右键视频文件选择“打开方式 > 选择其他应用”。

安装器固定使用 mpv 0.42.0-228（zhongfly 构建 `2026-11-23-35efcf53d5`）、Jellyfin MPV Shim 3.3.0、Jellyfin API Client 1.21.0、python-mpv-jsonipc 1.5.0、VapourSynth R82、PyTorch 2.15.0 CUDA 13.4 和 vsrife 5.7.0。标准 RIFE 后端使用 Torch-TensorRT 2.15.0 和 TensorRT 11.4.0.106；TRT 11.5 超出该桥接库支持的依赖范围。NumPy 固定为 2.5.5、certifi 为 2026.11.20、ffmpeg 为 9.1。重新运行安装器会升级已有的旧 mpv 和 ffmpeg。CUDA wheel 改用 PyTorch 官方正式发布源。Python 保留 3.12.10，以兼容附带的 CPython 3.12 Krig 扩展。

Shim 默认使用其 `large` 网络缓冲预设（20 秒、最多 400 MiB），以减少远程 Jellyfin 或反向代理短时抖动造成的停顿；健康检查间隔使用上游 3.3 默认的 300 秒，避免服务端持续返回 502/503 时陷入高频失败请求。两项都可以在 Shim 设置中修改。

Shim 3 已用 mpv 内绘制的媒体库和设置界面替代旧 Tk 配置窗口。`start-shim` 默认最小化到托盘；通过托盘图标的“Show Library Browser”或“Configure Servers”打开界面。升级时会保留现有 `cred.json` 服务器凭据。

生成的 portable 会附带按地区选择的 Noto Sans CJK，供 Shim 3 使用 Pillow 预渲染媒体库标题和说明文字。`-CjkFontLanguage sc|tc|hk|jp|kr` 分别选择简体中文、繁体中文、香港中文、日文或韩文字形，默认是 `sc`。在 `sc` 模式下，Shim 会优先使用 Windows 自带的微软雅黑常规/粗体，以提高中文界面的清晰度；系统缺少雅黑时回退到 portable 内的 Noto Sans SC。其他模式优先使用所选地区的 portable Noto 字体。用不同参数重新运行安装器会替换回退字体并更新优先级。附带字体使用 SIL Open Font License，许可证文件与字体放在同一目录。

## 默认播放管线

| 条件 | RIFE 插帧 | NVIDIA VSR |
|---|---|---|
| 源帧率 <= 60 fps | 按刷新率和本机能力选择 x2/x3/x4，默认 RIFE 4.26 scale=1.0 | 独立判断 |
| 源帧率 > 60 fps | 关闭 | 独立判断 |
| 源分辨率 <= 1920x1080 | 独立判断 | 开启 NVIDIA d3d11vpp VSR |
| 源分辨率 > 1920x1080 | 默认测试全分辨率 4.26 x4/x3/x2，失败后 4K 档可回退到 4.26 scale=0.5 x2；启用 `-EnableDownsampled4kVsr` 时测试下采样后 x4/x3/x2 | 默认关闭；启用下采样路径时用于把 1080p 中间流升回显示尺寸 |

mpv 的实际滤镜顺序是：

```text
vapoursynth(RIFE) -> d3d11vpp(NVIDIA VSR)
```

也就是说，低帧率 1080p 内容会先插帧再交给 NVIDIA 驱动级超分；高帧率 1080p 内容只做超分；高于 1080p 的低帧率内容默认保留原始 4K real frames，安装 benchmark 会尝试全分辨率 `4.26 x4/x3/x2`；如果 4K 档都无法通过，可用 `4.26 scale=0.5 x2` 作为最后兜底。RIFE 会在“不超过显示器刷新率”的前提下选择最高倍率，最高 x4；例如 24fps 在 60Hz 下最多 x2，在 120Hz 下最多 x4。

RIFE 的普通路径优先使用 `vs_gpu_helpers.rife_yuv`，把 YUV/RGB 色彩转换和 RIFE 输入/输出放到 CUDA/TensorRT 管线里。GPU 路径只对白名单矩阵和 `limited/full` range 启用；YUV420P10/YUV422P10 源默认使用随项目提供的预编译 CUDA KrigBilateral chroma 扩展，在进 RIFE 前重建 RGB444；YUV444P10 源不需要 chroma upsample。`rife_output_subsampling=auto` 时，启用 VSR 或 RTX Video HDR 会把插帧结果写成 YUV420P10，因为 NVIDIA `d3d11vpp` 对 YUV444P10 可能无法创建 video-processor output view；两者都关闭时，Krig 可用则仍保留 YUV444P10，Krig 不可用则保留源 subsampling。`runtime.conf` 可以用 `rife_output_subsampling=auto|420|422|444|source` 和 `rife_chroma_upsample=krig|bilinear` 手动覆盖，但同时强制 444 与 VSR 是否可用取决于驱动。其他位深或异常 subsampling 会先规范化到 YUV420P10。可选的 4K 下采样 + VSR 路径在下采样后也遵守同一策略。如果 GPU helper 不可用，会回退到标准 `vsrife + core.resize.Bicubic` CPU 色转路径，而不是直接关闭插帧；如果逐帧颜色元数据不在白名单内，helper 会拒绝处理，避免静默产生错误颜色。HDR10 常见的 YUV420P10 / BT.2020 NCL frame props 会保留，但 RIFE 本身不是线性光 HDR-aware 插帧算法。

`-EnableDownsampled4kVsr` 是性能优先的 4K 可选路径：

```text
4K source -> GPU downsample to 1080p -> RIFE 4.26 -> NVIDIA VSR -> display size
```

这条路径可以让 4K 24fps 在本机 4080 上跑到 x4，但 real frames 也会经过 1080p 中间流，原始 4K 高频信息会丢失。默认关闭。

### RIFE 后端

`auto` 在检测到 RTX 50 系时默认选 TensorRT-RTX 混合精度，其他显卡默认用标准 TRT 混合精度；已安装的可用配置会保留。50 系日常回退请用标准 TRT FP32，也可以用纯 PyTorch CUDA 排查。

本次更新已在本机 RTX 4080 上分别完成标准 TRT 和 RTX 配置的安装与播放测试；1080p RIFE 4.26 x3 的计算均值约为每组源帧间隔 18.32 ms 和 18.82 ms（不是包含渲染的总耗时），因此 4080 仍默认使用标准 TRT。下游此前在 RTX 5090 D 上确认过旧版 RTX 组合正常，但该结果不能替代本次新版本在 50 系上的硬件验证。

切换前请关闭 mpv 并退出 Shim：

```powershell
.\install.ps1 install -RifeTrtBackend rtx -RifePrecision mixed
.\install.ps1 install -RifeTrtBackend standard -RifePrecision fp32
.\install.ps1 install -RifeTrtBackend torch
```

`rtx` 使用 Torch-TensorRT-RTX 2.15.0 和 TensorRT-RTX 1.7.1.116。标准 TRT 的混合精度在 Blackwell 上仍可能导致插值帧花屏。第二条命令切回标准 TRT，使用 FP32 输入并禁用 TF32；第三条命令使用纯 PyTorch CUDA 推理，不安装 TRT。`mixed` 使用 FP16 输入并允许部分层以 FP32 执行，不代表所有引擎都不会溢出。

切换时安装器会在临时 Python 副本中安装并测试，成功才替换当前运行时，不会把标准和 RTX 两套 bindings 装在一起。用 `install.ps1 status` 查看实际后端和精度，不要编辑生成的 `config/mpv/rife-backend.json` 来切换。`config/cache/rife-trt/` 按后端、版本、精度和 GPU 隔离引擎及验证标记，旧版未分目录的缓存不再使用。安装测速会在 `config/logs/` 为各配置分别保存 JSON 报告，切换后可重新测速以调整插帧倍率上限。

仅在 Blackwell 上做对照实验时，才显式运行 `install.ps1 install -RifeTrtBackend standard -RifePrecision mixed -AllowExperimentalBlackwellStandardMixed`。若安装自检失败或播放出现花帧，请停止该组测试。与 RTX 混合精度、标准 TRT FP32 对照时，用同一片段、同一插帧倍率，每组重新编译自己的引擎。实验结束后，不带后端参数重新安装会恢复 RTX。

安装时脚本还会用内置的全分辨率和兜底 RIFE 配置预编译常见 720p、1080p 和 4K TensorRT engine；如果启用 `-EnableDownsampled4kVsr`，也会预编译 4K 下采样 profile。这样可以避免播放时触发耗时很长的 TensorRT engine 编译。4K engine 即使在高端显卡上也可能需要数分钟编译；只有在需要快速安装时才建议使用 `-SkipRifeTrtPrecompile`，并接受未缓存的 RIFE 档位会先不插帧播放，同时独立的低优先级后台 Python 进程编译缺失 cache。如果触发时已经有另一个 RIFE 滤镜在运行，autorife 会先卸掉它，避免 TensorRT 编译和实时 RIFE 推理同时抢 GPU。编译完成后，再按一次 `F9` 启用请求的 RIFE 模式。当前播放中的 VapourSynth 滤镜内 inline 编译仍然被禁止，因为这在 Windows 上可能直接卡死或退出 mpv。RIFE 到 RIFE 的直接热切换也会被保护：当前视频已经挂着 RIFE 滤镜时，如果按 `F9` 切到另一个启用 RIFE 的档位，第一次会先卸掉当前 RIFE 并保持播放，第二次再启用记录下来的目标档位。这样避免在 Windows 上原地替换运行中的 VapourSynth TensorRT 滤镜导致 mpv/Python 崩溃。

`config/mpv/runtime.conf` 控制运行时策略。可在其中手动设置 `display_refresh`、`vsr_target_w`、`vsr_target_h`，用于多显示器和 VRR 环境下固定刷新率和 VSR 目标尺寸。默认三档能力上限是 `max_factor_720`、`max_factor_1080`、`max_factor_4k`；默认 profile 字段是 `rife_model_720`、`rife_model_1080`、`rife_model_4k`，通常保持 `4.26`。使用 `-BenchmarkRifeRuntime` 安装时，脚本会先用 720p/1080p/4K 的 24fps 合成样片测试 4.26 的 x4/x3/x2，并按一个源帧间隔内所有插帧的合计耗时计算 group p99；group p99 不超过 24fps 源帧预算 41.67ms 时，该倍率进入真实渲染验证。真实渲染验证会启动 mpv 的 `gpu-next`/D3D11 输出并串上 RIFE 与 NVIDIA VSR，按 dropped/mistimed/delayed frame 计数决定是否降档；如果实际渲染墙钟时间超过测试片长度的 2 倍加启动余量，安装器会直接杀掉该 mpv 进程并把该倍率判为失败。如果 4K 档连 4.26 x2 都无法通过，安装器可以回退到 `4.26-half`，也就是 RIFE 4.26 x2 + `scale=0.5` 光流。运行时切换会先检查对应 TensorRT cache；缺失时由独立低优先级进程后台编译，播放继续但暂时不启用 RIFE。benchmark 会优先使用 `runtime.conf` 中的 `display_refresh`；为空时会枚举 Windows 当前分辨率下的最高显示模式刷新率，再失败才回退到当前模式或 60Hz。运行时 mpv 仍无法可靠读取完整 VRR range，VRR 用户建议在 `runtime.conf` 明确写入面板上限，例如 `display_refresh=160`。

RIFE 的 VapourSynth 队列默认使用 `rife_buffered_frames=12` 和 `rife_concurrent_frames=4`，用于减少 TensorRT 插帧的帧时间尖峰。显存紧张或想降低延迟时可以手动调低。缺失的运行时 TensorRT engine 默认使用 `trt_cache_build=background`：autorife 会保持视频继续播放但暂不启用 RIFE，启动一个独立低优先级 portable Python 进程编译或验证 cache，完成后提示再次按 `F9` 启用。可改成 `trt_cache_build=skip` 禁止运行时编译；`trt_cache_build=inline` 只建议调试旧的滤镜内编译路径。

## 按键

- `F9`：循环 RIFE 模式 自动默认 x4 -> 4.26 x3 -> 4.26 x2 -> 启用时 4K 下采样+VSR，否则 >1080p 使用 4.26 x2 scale=0.5 -> 关闭；实际倍率仍受显示刷新率和 `runtime.conf` 能力上限限制。从一个启用中的 RIFE 档位切到另一个启用中的 RIFE 档位时需要按两次：第一次关闭当前 RIFE 并记录目标，第二次在滤镜卸载后启用目标档。
- `F8`：切换当前 mpv 会话的 NVIDIA VSR。默认由 `enable_vsr=yes` 开启。
- `F10`：弹幕显示开关。
- `Shift+F10`：弹幕设置面板。
- `Ctrl+F10`：手动搜索弹幕。
- 其它 mpv 默认按键保持不变，`q` 和窗口关闭按钮仍然退出 mpv。

## NVIDIA Video Super Resolution

Windows 下使用 NVIDIA 驱动级 D3D11 Video Processor 超分：

```text
d3d11vpp=scale=...:scaling-mode=nvidia
```

`config/mpv/scripts/autovsr.lua` 使用同一个 `@vsr:d3d11vpp` 滤镜管理超分和 HDR。`runtime.conf` 默认 `enable_rtx_hdr=yes`，对兼容的 SDR 输入（NV12、P010、YUV420P、YUV420P10）请求 NVIDIA RTX Video HDR。请开启 Windows HDR 和 NVIDIA App 的视频 HDR；不需要增强时设为 `no`。原生 PQ/HLG 跳过 HDR 增强。`F8` 只切换超分，关闭超分或播放原生 4K SDR 时仍以 1 倍处理 HDR。

VSR 倍率按实际显示区域计算：使用 `min(display_width/source_width, display_height/source_height)`，因此在 21:9、16:10、竖屏等异形屏上会按视频实际能填满的限制轴选择倍率，而不会把黑边区域也算进超分目标。多屏环境检测到错误显示器时，可在 `config/mpv/runtime.conf` 里设置 `vsr_target_w` 和 `vsr_target_h` 覆盖目标尺寸。请在 NVIDIA App 分别确认超分与 HDR 的激活状态。

本机 VSR 格式测试显示，mpv 的 D3D11 路径可以接受当前项目使用的 YUV 输出（`NV12`、`P010`，以及经过 mpv 上传/转换路径的 10-bit 420/422/444）。不会默认把 RIFE 输出改成 `RGBA/BGRA` 直送 `d3d11vpp`，因为测试中这条路径会产生 D3D11 texture view 错误。

如果安装器不能确认系统 VSR 注册表状态，只会提示你检查 NVIDIA App / Control Panel，不会静默 fallback 到其他超分路径。

### HDR 输出模式

在 `config/mpv/runtime.conf` 设置 `playback_trc=auto|pq|scrgb`（三选一），重启 mpv 生效。默认 `auto` 保留 mpv 原有选择；`pq` 指定 PQ；若全屏时画面发白、移动鼠标后对比度变化，可试 `scrgb`。该模式使用线性 RGBA16F 输出，额外占用显存和带宽，不改变 RIFE 模型、推理精度或 RTX Video HDR、VSR 开关。上述现象的具体成因尚未确认。

仅视频播放和暂停使用所选模式；Shim 主界面、纯音频和静态封面使用 `auto`。升级时自动迁移旧的 `hdr_output_mode`。

安装并按该输出模式测速：`./install.ps1 install -PlaybackTrc scrgb -BenchmarkRifeRuntime`。省略 `-PlaybackTrc` 会保留已有选择。切回自动模式用 `-PlaybackTrc auto`。

## 弹幕

弹幕由 [Cryspia/mpv-dandanplay-danmaku](https://github.com/Cryspia/mpv-dandanplay-danmaku) 提供。安装器会固定并安装经过验证的上游版本到：

```text
jellyfin-mpv-shim-portable/config/mpv/scripts/dandanplay/
```

弹幕配置保存在：

```text
jellyfin-mpv-shim-portable/config/mpv/danmaku-config.json
jellyfin-mpv-shim-portable/config/mpv/danmaku-settings.json
jellyfin-mpv-shim-portable/config/cache/danmaku/
```

它支持 Jellyfin metadata 自动匹配、文件名匹配、手动搜索、别名记忆、密度/透明度/字号/速度/显示区域/繁简转换/去重/时间偏移等面板设置。

上游安装包初始化 `danmaku-config.json` 时提供两条线路，不覆盖已有设置：[Kaloscope](https://github.com/kaloscope/danmaku)（`api_base`，`https://danmaku.kaloscope.org`）和 [Izumiko/Jellyfin-Danmaku](https://github.com/Izumiko/Jellyfin-Danmaku/tree/HEAD/worker)（`cors_proxy`，`https://ddplay-api.930524.xyz/cors/`）。感谢两个项目提供弹弹 Play 的代签和缓存。没有官方凭据时优先用 Kaloscope，遇到临时故障才回退到 CORS；正常返回空结果不会换线路。有官方凭据时，自动模式只用官方直连。

启动前可在 PowerShell 设置 `$env:DANMAKU_API_ROUTE = 'cors'` 固定原代理。其余选项为 `kaloscope`、`api`（配置的 API 地址）、`direct` 或默认的 `auto`。从同一个窗口启动 mpv 或 Shim；已运行的 Shim 需要重启才能继承变量。将 `api_base` 设为 `""`，自动模式下就只保留 CORS 这一条代理线路。其他自定义 API 地址使用独立分集匹配缓存，不跨库回退。

针对 Shim 3 的 `mpvtk` 播放界面，安装器会加入外部模态界面桥接。`Shift+F10` 和 `Ctrl+F10` 使用项目专用的强制绑定；弹幕设置面板、搜索输入框或结果选择器打开期间，mpvtk 位图 HUD 会临时让出显示层，确保 ASS/console 界面可见；关闭后自动恢复正常的 HUD 唤醒控制。

## 目录结构

```text
windows-jellyfin-mpv-rife/
├── install.ps1
├── README.md
├── README.zh-CN.md
├── assets/
│   ├── examples/
│   │   ├── mpv.conf.example
│   │   ├── input.conf.example
│   │   ├── runtime.conf.example
│   │   ├── rife-4.26.vpy.example
│   │   ├── rife-4.26-half-x2.vpy.example
│   │   ├── rife-4.26-down1080-x{2,3,4}.vpy.example
│   │   ├── rife_vpy_common.py.example
│   │   ├── vs_gpu_helpers.py.example
│   │   ├── autorife.lua.example
│   │   ├── autovsr.lua.example
│   │   ├── playback_trc.lua.example
│   │   └── shim-conf.json.example
│   └── python/        # 预编译 KrigBilateral chroma CUDA 扩展和源码
└── jellyfin-mpv-shim-portable/   # install.ps1 生成，已 gitignore
```

生成的 portable 目录内部：

| 路径 | 用途 |
|---|---|
| `python/` | portable CPython、pip 包、VapourSynth、Torch、TensorRT、RIFE、Jellyfin MPV Shim |
| `mpv/` | portable mpv |
| `tools/` | ffmpeg / ffprobe |
| `fonts/` | 按地区选择的 portable Noto Sans CJK 界面字体、语言标记及 OFL 许可证 |
| `config/mpv/` | mpv 配置、runtime.conf、RIFE vpy、autorife/autovsr、弹幕脚本 |
| `config/jellyfin-mpv-shim/` | shim 配置和服务器凭据 |
| `config/logs/` | shim 和 mpv 日志 |
| `config/cache/` | PID、弹幕缓存和临时检测脚本 |

## Portable 边界

portable 目录由安装器生成，不应把需要持久维护的依赖手工放进去。卸载默认保留 `jellyfin-mpv-shim-portable/config/`，其中包含 Jellyfin 服务器凭据、mpv 设置和弹幕设置。使用 `-PurgeConfig` 才会删除配置。

主机侧必须已有 NVIDIA 驱动和启用的 RTX Video Super Resolution；这些不属于 portable 安装范围。

## 维护说明

- `install.ps1 install` 可重复运行，用于更新或修补 portable。
- PyTorch 和对应的 TensorRT 后端会在临时目录中成套安装，GPU 自检通过后才替换正式 Python 运行时；优先显式复用 `_downloads` 中版本和 ABI 匹配的 wheel。升级 PyTorch、CUDA 或 TensorRT 会启用新的引擎缓存命名空间，默认预编译常见分辨率；使用 `-SkipRifeTrtPrecompile` 才跳过。不要把旧命名空间中的引擎复制到新目录。
- `warpvec1` 补丁将 RIFE 光流坐标归一化中的切片和拼接改为广播除法，保留 FP32 光流和采样网格。使用 `v2-` 缓存命名空间隔离新图与旧引擎及验证标记。补丁可重复执行，上游布局不匹配时会停止安装；不会因此放宽 50 系的后端和精度策略。
- 本机 RTX 4080 上，新旧引擎在已测 720p/1080p/4K 运动和暗场片段的 x2/x3/x4 对照 PSNR 约为 73-106 dB；1080p x3 两轮交替计算测速都约为每组 18 ms，未复现 Linux 上的明显提速。这些结果不代表所有视频和显卡都相同。RTX 首次冷启动初始化 GPU 库可能需要约 8-16 秒；已测 4K 档位切换约在 4.5 秒内恢复。
- 系统没有启用 Windows 长路径时，建议放在较短的目录，例如 `D:\Apps\jellyfin`。新 PyTorch wheel 含有较深的许可证目录；安装器采用短暂存目录名和支持长路径的运行时复制，不修改主机注册表。
- 默认安装结束会清理 `_downloads` 和临时解压目录。用 `-KeepDownloads` 保留完整 wheel，便于之后用 `-SkipDownloads` 切换后端。新版通过播放测试、确认不需要回退后，可以删除 `config/cache/rife-trt/` 下未分目录的旧缓存和 `v1-*` 目录。仍会用到的 `v2-*` 配置目录应保留，即使目前没有选用。
- 更新本项目后重新运行 `install.ps1 install`，即可安装本项目最新验证过的弹幕版本。
- 当前固定的弹幕版本包含 Shim 3 mpvtk 兼容修复：右侧弹幕图标仅在鼠标悬停时抢占强制左键绑定，因此按钮可以点击，同时不会阻断其他区域的 Shim HUD 操作。
- RTX 50 系出现插值帧花屏时，先用 `install.ps1 status` 核对后端，切到 `-RifeTrtBackend rtx -RifePrecision mixed`。仍有异常可用 `-RifePrecision fp32` 或 `-RifeTrtBackend torch` 排查。

