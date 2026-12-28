# Fatal Frame: Mask of the Lunar Eclipse — Mod Suite & Manager

Non-destructive enhancement suite and native Windows toggle utility for the Steam x64 release of *Fatal Frame: Mask of the Lunar Eclipse* (`FATAL_FRAME_MOL.exe`).  Created with the assistance of Google Neon.

## Features
- **Automatic Game Detection:** Locates your installation via Steam Registry keys, `libraryfolders.vdf` across all drives, and mounted-drive fallback scanning.
- **Multiple Timestamped Backups:** Create, list, restore, and delete unlimited backup snapshots of your mod config, touched retail game assets, and `SAVEDATA` (with automatic safety backups on deploy and pre-restore).
- **Non-Destructive Virtual File System (VFS):** Leaves original game files untouched; all asset overrides live cleanly under `lunar_mods\vfs\`.
- **#2 Shadow Bias, Lighting & Bloom Tweaks:** Configurable XML scaling for `master.lad`, `local_light.xml`, `face_bloom_effect_data.fbe`, and `effect_light_data.eld`.
- **#3 Skip Intro / Logo Cutscenes:** Bypasses company and rating splash layouts across all languages.
- **#4 Button Prompt Overrides:** Built-in PlayStation DualSense/DualShock glyph pack generator plus DXT5 `.dds` extraction and custom glyph injection for `btn_tex.kslt`.
- **#5 Native 16-Bit scRGB HDR Remastering:** Upgrades the DXGI swapchain to `R16G16B16A16_FLOAT` scRGB with configurable peak nits and paper white.
- **#6 Replace FXAA + Force 16× Anisotropic Filtering:** Forces up to `16×` AF on linear samplers and supports FXAA shader hash replacement + Contrast Adaptive Sharpening (CAS).
- **#7 Depth-Aware AO & Black-Floor Calibration:** Reversed-depth screen-space ambient occlusion plus black-floor toe and contrast calibration.
- **Hybrid Overlay Yield Toggle:** Optionally yields DXGI HDR and post-processing passes to external overlays (such as ReShade or Special K) while keeping VFS, AF, FXAA replacement, and audio enhancements active.
- **#8 3D Binaural / Spatial Audio:** Forces discrete `5.1` or `7.1` XAudio2 mastering output for Windows Spatial Sound / Dolby Atmos / DTS:X / HeSuVi, or enables a built-in stereo binaural crossfeed processor.
- **#9 Room Acoustics / Reverb & Sub-Bass Presence:** Tunes XAudio2FX corridor reverb wet/decay scaling and adds a soft-limited low-shelf sub-bass boost (`30–120 Hz`, `0..+12 dB`).
- **#10 Enemy AI Enhancements:** Live-toggleable combat ghost AI overhaul across all 26 ghost and boss classes — configurable aggression/wait cadence (`100–300%`), stalk/chase movement speed (`100–200%`), warp/reappear pressure (`100–250%`), multi-ghost coordinated flanking, relentless camera counter-evasion, and independent Ghost HP (`50–250%`) & Fatal Frame window (`50–150%`) difficulty decoupling.
- **#11 In-Game Costume, Accessory & Clear Bonus Unlock:** Memory-only live toggle that unlocks all in-game progression costumes, accessories, glasses, lenses, and bonuses without modifying `SAVEDATA` (disabling restores vanilla progression; paid DLC ownership checks remain untouched).
- **#12 Character & Ghost Mesh / Texture Workshop (`.gmpk`):** Built-in Workshop modal and CLI (`lunar_ktgl.exe`) supporting all 241 character, costume, NPC, and ghost `.gmpk` models — hide individual `G1M` sub-meshes (e.g., accessories, hair, hats, overlays), extract embedded `G1T` textures to `.dds`, and repack 1:1 retextures or higher-resolution upscaled `BC1`/`BC3`/`BC7`/`RGBA8` `.dds` textures (up to `4096×4096` with mipmaps) non-destructively into `lunar_mods\vfs\`.
- **#13 Custom BGM, Voices & SFX Audio Swap Workshop (with Live Preview):** Built-in Audio Swap Workshop (in the `Audio` tab) and CLI (`lunar_ktgl.exe audio-list/audio-extract/audio-sync`) supporting all 7 sound banks (`SOUND_DDX` BGM, `SOUND_STREAM` Voices, and `SOUND_SFX1..5` resident SFX). Audition any retail or custom track directly inside the Workshop (**Play Preview / Stop** with built-in Ogg Vorbis & MS-ADPCM playback), dump individual tracks or whole banks to `.ogg`/`.wav`, customize seamless BGM loop points, and inject replacement `.ogg` streams via zero-duplication Virtual-Append (0 MB copy of the 960 MB stream archives) plus native MS-ADPCM `.wav` repacking for resident SFX.
- **#14 120+ FPS Unlock & Cloth Physics Stabilization:** Unlocks the 60 FPS cap with a configurable target framerate (`60–240 FPS`) using a high-precision monotonic QPC frame pacer and live fixed-timestep cloth/spring physics stabilization so hair, ribbons, and kimono physics stay smooth at high refresh rates.
- **#15 Hidden Console Gyro Aiming Unlock:** Restores motion aiming on PC by polling native Windows HID IMU reports directly from Sony DualSense, DualShock 4, and Nintendo Switch Pro controllers (with automatic stationary bias calibration, sensitivity `25–300%`, optional Y-axis inversion, and aim-trigger-only gating on `L2`/`ZL`/`RMB`).
- **#16 Immersive / Minimalist Horror HUD:** Non-destructive VFS `.kscl` HUD declutter across all 6 languages (`Minimalist Horror` hides life gauge, button legend overlay, and photo hint popups; `Immersive Zero HUD` additionally hides exploration meters, moon meter, and filament while keeping menus, subtitles, and Camera Obscura lens frames intact).
- **#17 Wii-Style "Spirit Radio / Telephone" Audio Filter:** Authentic Wii Remote speaker band-pass filter (`380 Hz – 2.8 kHz`) with two modes: **Voices & Radio (Wii Remote)** applies hardware XAudio2 band-pass filtering to mono voice/spirit radio channels while preserving full-range music/ambience, and **Full Mix Telephone** applies a warm lo-fi radio filter to the master mix.
- **#18 Unlock Nightmare Mode (Memory-Only):** Unlocks Nightmare difficulty immediately on both New Game and Chapter Select via memory-only runtime patches without modifying `SAVEDATA` (unchecking restores vanilla difficulty gates).

## Quick Start
1. Launch `lunar_manager.exe` (keep `dinput8.dll` in the same folder or `bin\`).
2. Confirm the auto-detected game folder (or click **Auto-Detect**).
3. Toggle the mods you want (or choose a preset) and click **1. Save Config & Build VFS Packs**.
4. Click **2. Deploy dinput8.dll to Game Folder**, then launch the game.
5. Click **Uninstall Mod (Remove dinput8.dll)** at any time to restore a completely vanilla installation.
