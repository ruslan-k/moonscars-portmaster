# Moonscars — PortMaster ARM64 Port

Native 64-bit ARM Linux (PortMaster) port builder and runtime wrapper for **Moonscars** (`v1.6.009` GOG, Unity `2021.3.21f1` Mono), powered by [`wild1walker/portmaster-unity`](https://github.com/wild1walker/portmaster-unity) (`ua_host` + ARM64 Mono runtime).

> **Legal Notice:** This repository contains **only** open-source build scripts, C# IL patchers, and PortMaster launcher configs. **No copyrighted game assets** and **no proprietary Unity player binaries** (`libunity.so`, `libmain.so`) are included. You must own a legal copy of *Moonscars* (GOG `v1.6.009` tested); `build.sh` fetches the official Unity `2021.3.21f1` Android ARM64 player directly from Unity's servers during the build.

---

## Verified Target & Performance

Tested live on **Anbernic RG Vita PRO** (RK3576, Mali-G52, 1920×1080 60 Hz OLED, 4 GB RAM, ROCKNIX Wayland/Sway):

| Metric | Result |
|---|---|
| **Framerate** | **60.0 FPS locked** (`16.7 ms` avg / `17.3–19.2 ms` p99) at default `1280x720` GPU-scaled swapchain (`38 FPS` if forced to native `1080p`) |
| **GPU Thread** | `7.4–12.6 ms/frame` on Mali-G52 (`UA_GL_REC=thread` + `UA_PRESENT_THREAD=1`) |
| **Memory** | ~488 MB `VmRSS` (~491 MB peak `VmHWM`) |
| **Shaders & Textures** | 78/80 DX11 shaders converted to GLES 3.00 (347 programs); 619 textures converted to native ASTC (`352 → 243 MB`) |
| **Audio** | 48 kHz native Unity audio via PipeWire/PulseAudio |
| **Controls** | Native Unity Input System gamepad (left stick, D-pad, combat/dash/jump, menus, hold-to-confirm, Xbox ABXY UI prompts) |
| **Saves** | Persistent JSON slot saves (`moonscars/data/external/Slot*_Rel.json`) & `PlayerPrefs` verified across restarts |

---

## How It Works

`build.sh` automates the full Windows-to-ARM64 conversion pipeline:

1. **Asset Conversion (`pmu convert`)** — Transpiles DX11 shaders to OpenGL ES 3.00 (`pmhlslcc`), patches Unity settings/audio, and re-encodes 619 desktop DXT5/BC7/RGBA textures into native Mali ASTC.
2. **Managed IL Patching (`tools/MoonscarsPatcher`)** — Uses `Mono.Cecil` to apply three minimal patches:
   - `--main`: Stubs `AchievementsControllerBase.get_Instance()` to `null` so Moonscars runs cleanly offline without Windows `GalaxyCSharpGlue.dll`.
   - `--firstpass`: Stubs `GogGalaxyManager.{Awake,Update,OnDestroy}` and `get_IsSignedIn()` (`false`).
   - `--inputsystem`: Upgrades `asmpatch`'s `AndroidGamepadForPlayer` layout in `Unity.InputSystem.dll` from `"extend":"Gamepad"` to `"extend":"XInputController"`. Because Moonscars binds `<XInputController>` in both C# and serialized `InputActionAsset`s (`PlayerActionsAsset`, `UIActionsAsset`, `KeysUI`), this makes handhelds with any USB VID/PID work out of the box with native Xbox glyphs.
3. **Android Input & BCL (`asmpatch` + `pmu winbcl`)** — Applies `inputsystem-android` + `streaming-assets` patches and swaps Windows-only BCL assemblies for Unity `2021.3.21f1` Unix BCL assemblies.
4. **APK Packaging (`pmu android-data --mono64 --pack apk`)** — Bundles game assets and patched assemblies into `moonscars.apk` executed by `ua_host` + `libil2cpp.so` (Mono bridge) + ARM64 `unity-2021.3-mbe` Mono + official Unity `2021.3.21f1` ARM64 `libunity.so`/`libmain.so`.

---

## Controls

| Button | Action |
|---|---|
| **Left Stick / D-Pad** | Move / Navigate menus |
| **A** | Jump / Confirm / Hold to Confirm or Skip |
| **B** | Dash / Back |
| **X** | Sword Attack |
| **Y** | Special Weapon / Delete Slot |
| **LB / RB** | Parry / Heal / Inventory subtabs |
| **LT / RT** | Witchery / Inventory tabs |
| **Start** | Character, Witchery, Map & Options menu |
| **Select** | Map |
| **Select + Start** | Exit to EmulationStation (`gptokeyb2`) |

---

## Building the Port

### Prerequisites (Linux x86_64 host)
- `.NET 8 SDK` (`dotnet`)
- `innoextract` (for GOG `.exe` installers), `curl`, `tar`, `zip`, `git`
- `cargo` / Rust & `cmake` / `clang` (only if building `pmu`/`pmhlslcc` or open-source ARM64 runtimes from scratch)

### Option A — Using the Prebuilt Open-Source ARM64 Runtime (Recommended)

Download `Moonscars-ARM64-Runtime-v1.0.0.zip` from [GitHub Releases](https://github.com/ruslan-k/moonscars-portmaster/releases) (contains only open-source `ua_host`, `libil2cpp.so` Mono shim, and ARM64 `unity-2021.3-mbe` Mono libraries) and unpack it into `prebuilt/`:

```bash
unzip Moonscars-ARM64-Runtime-v1.0.0.zip -d prebuilt/
./build.sh --game "/path/to/setup_moonscars_1.6.009_(64bit)_(65684).exe"
```

You can also pass an already-extracted `Moonscars/` folder containing `Moonscars_Data/` to `--game`.

### Option B — Building Everything from Source

Simply run `./build.sh` without `prebuilt/` (requires an `aarch64-linux-gnu` cross-toolchain for `portmaster-unity` and Mono):

```bash
./build.sh --game "/path/to/setup_moonscars_1.6.009_(64bit)_(65684).exe"
```

### Installing on Your Handheld

Copy the generated `out/portmaster/Moonscars.sh` and `out/portmaster/moonscars/` folder to your PortMaster ports directory (e.g. `/storage/roms/ports/` on ROCKNIX):

```
ports/
├── Moonscars.sh
└── moonscars/
    ├── moonscars.apk
    ├── ua_host
    ├── port.env
    ├── gamepad.ini
    ├── port.json
    ├── data/
    └── lib/
        ├── libil2cpp.so
        ├── libmain.so
        ├── libmonobdwgc-2.0.so
        ├── libmono-native.so
        ├── libMonoPosixHelper.so
        └── libunity.so
```

---

## Runtime Configuration (`moonscars/port.env`)

`Moonscars.sh` sources `moonscars/port.env` before launch:

```bash
export UA_PAD_NAME="${UA_PAD_NAME:-Xbox Wireless Controller}"
export UA_FRAME_RATE="${UA_FRAME_RATE:-60}"
export UA_RENDER_SIZE="${UA_RENDER_SIZE:-1280x720}"
export UA_PRESENT_THREAD="${UA_PRESENT_THREAD:-1}"
export UA_GL_REC="${UA_GL_REC:-thread}"
```

- On 1080p handhelds (like RG Vita PRO), `UA_RENDER_SIZE=1280x720` renders the swapchain at 720p and GPU-scales it to 1080p for a locked 60 FPS with identical pixel-art sharpness. On ≤720p displays, `ua_host` automatically renders at the native panel size.
- Set `UA_RENDER_SIZE=1920x1080` in `port.env` to force native 1080p output, or `UA_FPS=1` to log frame-time statistics into `moonscars/log.txt`.

---

## Credits & Licenses

- **Moonscars** © Black Mermaid / Humble Games — all game assets and IP belong to their respective owners.
- **[`portmaster-unity`](https://github.com/wild1walker/portmaster-unity)** — native ARM64 Unity runtime (`ua_host`, `libil2cpp_mono`, `pmu`, `pmhlslcc`, `asmpatch`).
- **Mono (`unity-2021.3-mbe`)** — MIT / LGPL-2.1.
- **Port scripts & `MoonscarsPatcher`** — MIT License (see [LICENSE](LICENSE)).
