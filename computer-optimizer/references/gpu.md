# GPU, display & local-AI guide (Windows + macOS)

Read this when the goals include gaming, creative work or local AI, or when the diagnostic flagged a GPU/display item.

## Contents
1. Universal checks (any GPU)
2. NVIDIA
3. AMD Radeon
4. Intel Arc / integrated
5. Laptops with two GPUs
6. Apple GPUs
7. Local AI (VRAM / unified memory)

---

## 1. Universal checks (do these first, they're the biggest real wins)

1. **Refresh rate**: a 120–240 Hz display running at 60 Hz is the most common free fix (guide:refresh-rate in windows.md).
   Check the cable (DisplayPort or HDMI 2.1 for high refresh at high resolution) and the monitor's own OSD settings.
2. **VRR on** (G-Sync / FreeSync / Adaptive Sync) when the display supports it. It smooths frame-time variance without V-Sync's lag.
3. **Game runs on the right GPU** (laptops): Windows `gpu-pref -Target <exe> -Value high`. NVIDIA Control Panel > Manage 3D settings >
   Program settings is the alternative.
4. **Driver current** (research:gpu-driver). Compare the installed version from the diagnostic with the vendor's latest. Driver
   *packages* bring game-specific fixes. Clean install (DDU) only when switching vendors or fixing corruption/crashes (TDR resets):
   Safe Mode, offline, then the fresh driver. DDU is a download, so ask first.
5. **Overlays**: each overlay (Discord, Steam, NVIDIA, Xbox Game Bar, RGB software) costs a little. Notably, the NVIDIA App's
   "Game filters and Photo mode" option measured up to ~15% loss in some titles (typically ~3%). Turn that option off.
6. **Thermals and power limits**: GPU hotspot >100 °C or laptop power limits cut in on battery. Measure with HWiNFO
   (Windows) or the Metal HUD / powermetrics (Mac) before blaming settings.
7. **Platform** (desktops): Resizable BAR on (BIOS: Above 4G Decoding + Re-Size BAR, CSM off). That's essential on Intel Arc
   (~24% loss without it) and helpful on many modern NVIDIA/AMD titles. RAM XMP/EXPO + dual-channel: see windows.md.

**Windows OS toggles** (scripted):
- `hags -Value on`: Hardware-accelerated GPU scheduling. Mixed FPS effect, but **required for DLSS Frame Generation (RTX 40/50)**. Keep it on there.
- `game-mode`: leave on. Average FPS barely moves; 1% lows sometimes improve; it suppresses update restarts mid-game.
- `windowed-opt -Value on`: flip-model presentation for DX10/11 borderless/windowed games, lower latency. If tearing appears, use VRR.
- **MPO** (multiplane overlay) only if the user has flicker, black screens or stutter on alt-tab. Use NVIDIA's official
  `mpo_disable.reg` / `mpo_restore.reg` from NVIDIA's support site (download with OK). Not as a general tweak.
- **Memory Integrity / VBS**: ~5–10% in games; a security trade-off the user decides (windows.md §7).

## 2. NVIDIA

- **App**: NVIDIA App (replaced GeForce Experience in late 2024). Game Ready driver for gaming, **Studio** driver for creative
  stability. Both support games.
- **Latency**: prefer in-game **NVIDIA Reflex** (On / On+Boost) over driver "Low Latency Mode = Ultra". The driver setting
  matters only in GPU-bound games without Reflex.
- **Shader cache**: NVIDIA Control Panel > Manage 3D settings > Shader Cache Size: 10 GB or 100 GB (avoids recompile stutter).
  "Unlimited" is not meaningfully better.
- **Power management mode**: leave at Normal globally. Per-game "Prefer maximum performance" only if clocks visibly drop in a game.
- **DLSS**: Quality/Balanced upscaling is usually the single biggest FPS lever on RTX cards. Frame Generation (40/50 series) needs
  HAGS on and a decent base FPS (~60+) to feel good.
- **CUDA – Sysmem Fallback Policy** (Control Panel > Manage 3D settings): "Prefer No Sysmem Fallback" for local AI, so the model
  fails loudly instead of silently spilling into slow system RAM. Revert if an app then fails to load.
- **Laptop**: Advanced Optimus / MUX in the vendor app (Lenovo Legion, ASUS Armoury Crate, MSI Center, HP Omen). dGPU-only mode while
  plugged in gives 0–15% depending on the model; switch back to hybrid for battery.
- `nvidia-smi` in the diagnostic shows driver, VRAM used, temperature, power draw, P-state and PCIe link gen. A PCIe link stuck at
  Gen1 under load can mean a riser/slot issue.

## 3. AMD Radeon

- **Adrenalin**: keep it updated (optional vs recommended releases; recommended = WHQL).
- **Anti-Lag 2** is integrated per game and safe where the game supports it. The old driver-level **Anti-Lag+** caused VAC bans
  and was pulled. Avoid driver-level anti-lag injection in anti-cheat shooters.
- **HYPR-RX** is a one-click preset that enables several features (Anti-Lag, Boost, RSR/AFMF). Check what it turned on before
  assuming it helps. AFMF (driver frame generation) adds smoothness, but also latency and artifacts.
- **SAM** = AMD's Resizable BAR; enable it in BIOS on Ryzen + Radeon systems.
- **Ryzen X3D** (dual-CCD 7950X3D/9950X3D): Balanced power plan + current AMD chipset driver + Game Bar (it identifies games so the
  scheduler parks the non-V-Cache CCD). Never use Ultimate/High Performance plans on these.

## 4. Intel Arc / integrated graphics

- **Arc**: Resizable BAR is effectively mandatory. Keep the driver current; Arc driver updates have brought large per-game gains.
  DX9/older titles benefit most from newer drivers.
- **Integrated (Intel/AMD iGPU)**: performance scales with RAM speed and **dual-channel**. A single RAM stick can halve iGPU
  performance. Set games to the iGPU's native resolution with FSR/XeSS upscaling. Visual effects `lean` helps on weak iGPUs.

## 5. Laptops with two GPUs (Windows)

- Hybrid mode (default): dGPU wakes for games, iGPU for desktop. Apps that needlessly wake the dGPU (browsers with hardware
  acceleration, Discord, Teams, Electron) drain the battery. Set them to `gpu-pref -Value power`.
- Plugged-in gaming: vendor performance mode + MUX/dGPU-only where available.
- Refresh rate drops to 60 Hz on battery on many models by design (dynamic refresh). Check while plugged in.

## 6. Apple GPUs

- **Game Mode** (AS, Sonoma 14+): automatic in full screen. Nothing to tune.
- **Metal Performance HUD**: `metal-hud --value on` (global; AS only; it can crash GPU processes on Intel Tahoe). Per app:
  `MTL_HUD_ENABLED=1 /Applications/Game.app/Contents/MacOS/<binary>`. Turn it off when done.
- **Windows games**: CrossOver (Game Porting Toolkit based). Anti-cheat titles generally won't run. After macOS 27, Rosetta support
  is limited to a subset of older games.
- **Intel Macs with AMD dGPU**: `gpu-switch` (macos.md §6). External displays force the dGPU.
- **Displays**: scaled resolutions are cheap on AS. Lower in-game resolution + MetalFX upscaling beats lowering desktop scaling.

## 7. Local AI (VRAM / unified memory)

**Rule of thumb for model fit** (Q4 quantization): about 0.55–0.6 GB per billion parameters for weights, plus the KV cache, which grows
with context length. Roughly: 7–8B ≈ 5 GB, 14B ≈ 9 GB, 32B ≈ 20 GB, 70B ≈ 40 GB+. Leave headroom for the OS and display.

**Windows / NVIDIA / AMD**
- Check the split with `ollama ps`. Anything below "100% GPU" means layers spill to the CPU and generation slows sharply. `nvidia-smi` shows VRAM use.
- Fit more: a smaller quant, a lower context (`num_ctx`), and KV-cache quantization. Set **system** environment variables
  `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0` (roughly halves KV memory), then quit Ollama from the tray and reopen it.
  `OLLAMA_MAX_LOADED_MODELS=1` avoids two models fighting for VRAM.
- Move models off C: with `OLLAMA_MODELS=D:\ollama\models` (move the existing folder first).
- Close GPU-heavy apps (browsers with many tabs, games, video editors) while running inference. Stay plugged in on laptops.
- Sysmem fallback policy: see NVIDIA above.

**macOS (Apple silicon, unified memory)**
- Size models to about 60–70% of RAM. Metal's default GPU wired cap is roughly 65–75% of RAM (~48 GB on a 64 GB Mac).
- Use the MLX backend. Ollama uses MLX on Macs since 0.19 (Mar 2026); LM Studio has MLX models. Quantize the KV cache
  (`OLLAMA_FLASH_ATTENTION=1 OLLAMA_KV_CACHE_TYPE=q8_0`, or mlx-lm `--kv-bits` / `--max-kv-size`), and cap the context.
- Quit Electron apps and browsers during inference. Watch `memory_pressure` and thermals.
- **Last resort**: `llm-gpu-memory --value <MB>` (sudo) raises `iogpu.wired_limit_mb` until reboot. The script refuses values that
  leave under 8 GB for macOS. Risks: wired memory can't be swapped, so you can get freezes, app kills and reported kernel panics. The key is
  undocumented and some apps ignore it. Reset: reboot, or `sudo sysctl iogpu.wired_limit_mb=0`. Don't make it persistent.
