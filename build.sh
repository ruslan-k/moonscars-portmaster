#!/usr/bin/env bash
# Build and assemble a native ARM64 PortMaster package for Moonscars
# (Unity 2021.3.21f1 Mono) targeting 64-bit ARM Linux handhelds (e.g. Anbernic RG Vita PRO / ROCKNIX).
#
# Usage:
#   ./build.sh --game <path-to-gog-installer.exe-or-extracted-Moonscars-dir>
#              [--out <dir>] [--prebuilt <dir-with-arm64-runtimes>] [--pmunity <checkout-dir>] [--release [tag]]
set -euo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
GAME_SRC=""
OUT_DIR="$ROOT/out/portmaster"
PREBUILT_DIR="${MOONSCARS_PREBUILT:-$ROOT/prebuilt/arm64}"
PMUNITY_DIR="${PMUNITY:-$ROOT/vendor/portmaster-unity}"
MONO_WORK="${MONO_WORK:-$ROOT/.mono64}"
UNITY_VER="2021.3.21f1"
UNITYPY_URL="https://files.pythonhosted.org/packages/10/a4/5b1c786cae645d30c882eac7933ab7c8916e13f1a571bf7d0f2cdc942a52/unitypy-1.25.4.tar.gz"
TPK_SHA256="16f1f8b809d1cd3bc3aeebf0cd43ecd3690b326a7a88b2273e57bcd83f5df608"
MAKE_RELEASE=0
RELEASE_TAG="v1.0.0"

while [ $# -gt 0 ]; do
  case "$1" in
    --game)     GAME_SRC="$2"; shift 2 ;;
    --out)      OUT_DIR="$2"; shift 2 ;;
    --prebuilt) PREBUILT_DIR="$2"; shift 2 ;;
    --pmunity)  PMUNITY_DIR="$2"; shift 2 ;;
    --release)
      MAKE_RELEASE=1
      if [ $# -ge 2 ] && [[ "$2" != --* ]]; then
        RELEASE_TAG="$2"; shift 2
      else
        shift
      fi
      ;;
    -h|--help)  sed -n '2,8p' "$0"; exit 0 ;;
    *)          echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$GAME_SRC" ] && [ -f "$ROOT/work/gog/Moonscars_Data/globalgamemanagers" ]; then
  GAME_SRC="$ROOT/work/gog"
fi

if [ -z "$GAME_SRC" ] || [ ! -e "$GAME_SRC" ]; then
  echo "Error: specify --game <path-to-GOG-installer-or-game-folder>." >&2
  exit 2
fi
GAME_SRC="$(cd -P "$(dirname "$GAME_SRC")" && pwd -P)/$(basename "$GAME_SRC")"

DOTNET="${DOTNET:-$(command -v dotnet || echo "$HOME/.dotnet/dotnet")}"
[ -x "$DOTNET" ] || { echo "Error: .NET 8 SDK ('dotnet') is required." >&2; exit 1; }
if [ -z "${DOTNET_ROOT:-}" ]; then
  _dotnet_dir="$(dirname "$(readlink -f "$DOTNET")")"
  [ -d "$_dotnet_dir/host" ] && export DOTNET_ROOT="$_dotnet_dir"
fi

WORK="$ROOT/work"
mkdir -p "$WORK/players" "$WORK/winbcl" "$OUT_DIR"

if [ ! -d "$PMUNITY_DIR/.git" ]; then
  PMUNITY_DIR="$ROOT/vendor/portmaster-unity"
  if [ ! -d "$PMUNITY_DIR/.git" ]; then
    echo "==> Cloning wild1walker/portmaster-unity..."
    mkdir -p "$(dirname "$PMUNITY_DIR")"
    git clone --depth 1 --recurse-submodules --shallow-submodules \
      https://github.com/wild1walker/portmaster-unity "$PMUNITY_DIR"
  fi
fi

PMU_BIN="$PMUNITY_DIR/setup-rs/target/release/pmu"
[ -x "$PMU_BIN" ] || (cd "$PMUNITY_DIR/setup-rs" && cargo build --release --bin pmu)

PMHLSLCC_BIN="$PMUNITY_DIR/tools/hlslcc/out/pmhlslcc"
[ -x "$PMHLSLCC_BIN" ] || "$PMUNITY_DIR/tools/hlslcc/build.sh"

ASMPATCH_DLL="$PMUNITY_DIR/tools/asmpatch/out/any/asmpatch.dll"
[ -f "$ASMPATCH_DLL" ] || "$DOTNET" build "$PMUNITY_DIR/tools/asmpatch/asmpatch.csproj" \
  -c Release -o "$PMUNITY_DIR/tools/asmpatch/out/any" -v q -nologo

TPK_FILE="${PMU_TPK:-$WORK/lzma.tpk}"
if [ ! -f "$TPK_FILE" ]; then
  curl -fsSL "$UNITYPY_URL" | tar -xzO unitypy-1.25.4/UnityPy/resources/lzma.tpk > "$TPK_FILE"
  echo "$TPK_SHA256  $TPK_FILE" | sha256sum -c -
fi
export PMU_TPK="$TPK_FILE"
export PMHLSLCC="$PMHLSLCC_BIN"

echo "==> Building MoonscarsPatcher..."
"$DOTNET" build "$ROOT/tools/MoonscarsPatcher/MoonscarsPatcher.csproj" -c Release \
  -p:MonoCecilPath="$PMUNITY_DIR/tools/asmpatch/out/any/Mono.Cecil.dll" -v q -nologo
PATCHER_DLL="$ROOT/tools/MoonscarsPatcher/bin/Release/net8.0/MoonscarsPatcher.dll"

# Locate ARM64 open-source runtime components
UA_HOST="$PREBUILT_DIR/ua_host"
LIBIL2CPP_MONO="$PREBUILT_DIR/libil2cpp.so"
MONO_DIR="$PREBUILT_DIR/unity-2021.3-mbe"
[ -x "$UA_HOST" ] || UA_HOST="$PMUNITY_DIR/runtime/host/out/arm64/ua_host"
[ -f "$LIBIL2CPP_MONO" ] || LIBIL2CPP_MONO="$PMUNITY_DIR/runtime/mono64/out/arm64/libil2cpp_mono.so"
[ -f "$MONO_DIR/libmonobdwgc-2.0.so" ] || MONO_DIR="$MONO_WORK/out/unity-2021.3-mbe"

[ -x "$UA_HOST" ] || OPENH264=0 "$PMUNITY_DIR/runtime/build.sh"
[ -f "$LIBIL2CPP_MONO" ] || "$PMUNITY_DIR/runtime/mono64/build.sh"
[ -f "$MONO_DIR/libmonobdwgc-2.0.so" ] || "$PMUNITY_DIR/tools/mono64/build-mono.sh" "$UNITY_VER" "$MONO_WORK"

# Fetch official Unity 2021.3.21f1 Android ARM64 IL2CPP player
PLAYER_DIR="$WORK/players/$UNITY_VER"
if [ ! -f "$PLAYER_DIR/Variations/il2cpp/Release/Libs/arm64-v8a/libunity.so" ]; then
  echo "==> Fetching official Unity $UNITY_VER ARM64 Android player..."
  "$PMU_BIN" player fetch "$UNITY_VER" "$PLAYER_DIR" --backend il2cpp --abi arm64-v8a --managed
fi

# Extract GOG installer if needed
GAME_DIR=""
if [ -f "$GAME_SRC" ]; then
  GAME_DIR="$WORK/gog"
  if [ ! -f "$GAME_DIR/Moonscars_Data/globalgamemanagers" ]; then
    rm -rf "$GAME_DIR" && mkdir -p "$GAME_DIR"
    innoextract -s -d "$GAME_DIR" "$GAME_SRC"
  fi
else
  GAME_DIR="$GAME_SRC"
fi

DATA_DIR=""
for cand in "$GAME_DIR/Moonscars_Data" "$GAME_DIR/app/Moonscars_Data" "$GAME_DIR"; do
  if [ -f "$cand/globalgamemanagers" ] && [ -d "$cand/Managed" ]; then
    DATA_DIR="$cand"
    break
  fi
done
[ -n "$DATA_DIR" ] || { echo "Error: 'Moonscars_Data' not found in $GAME_DIR" >&2; exit 1; }

echo "==> Converting DX11 shaders (GLES 3.00), settings, audio, and textures (ASTC)..."
printf '{"shaders":{"from":["d3d11"]}}\n' > "$WORK/convert.json"
rm -rf "$WORK/converted"
"$PMU_BIN" convert "$DATA_DIR" "$WORK/converted" \
  --config "$WORK/convert.json" --steps shaders,settings,audio,textures

echo "==> Staging assets and applying MoonscarsPatcher + asmpatch..."
rm -rf "$WORK/staged_data" "$WORK/asmpatch_out"
cp -a "$DATA_DIR" "$WORK/staged_data"
(cd "$WORK/converted" && find . -type f ! -name '.pmunity.json' -print0) | while IFS= read -r -d '' rel; do
  mkdir -p "$WORK/staged_data/$(dirname "$rel")"
  cp -f "$WORK/converted/$rel" "$WORK/staged_data/$rel"
done

"$DOTNET" "$PATCHER_DLL" --main "$DATA_DIR/Managed/Assembly-CSharp.dll" "$WORK/staged_data/Managed/Assembly-CSharp.dll"
"$DOTNET" "$PATCHER_DLL" --firstpass "$DATA_DIR/Managed/Assembly-CSharp-firstpass.dll" "$WORK/staged_data/Managed/Assembly-CSharp-firstpass.dll"

mkdir -p "$WORK/asmpatch_out"
"$DOTNET" "$ASMPATCH_DLL" --with=inputsystem-android,streaming-assets "$WORK/staged_data/Managed" "$WORK/asmpatch_out"
cp -f "$WORK/asmpatch_out"/*.dll "$WORK/staged_data/Managed/"

"$DOTNET" "$PATCHER_DLL" --inputsystem "$WORK/staged_data/Managed/Unity.InputSystem.dll" "$WORK/staged_data/Managed/Unity.InputSystem.dll.patched"
mv -f "$WORK/staged_data/Managed/Unity.InputSystem.dll.patched" "$WORK/staged_data/Managed/Unity.InputSystem.dll"

echo "==> Fetching Unity $UNITY_VER Unix BCL (winbcl)..."
mkdir -p "$WORK/winbcl"
"$PMU_BIN" winbcl "$WORK/staged_data" "$WORK/winbcl" --player "$PLAYER_DIR" >/dev/null
BCL_ARGS=()
for dll in "$WORK/winbcl"/*.dll; do
  [ -f "$dll" ] && BCL_ARGS+=(--managed-file "$dll")
done

echo "==> Packing Android ARM64 APK..."
rm -rf "$WORK/android"
"$PMU_BIN" android-data \
  --src "$WORK/staged_data" \
  --pkg "$PLAYER_DIR" \
  --name "moonscars" \
  --mono64 \
  --streaming-assets both \
  "${BCL_ARGS[@]}" \
  --out "$WORK/android" \
  --pack apk \
  --package "com.blackmermaid.moonscars" \
  --zip-dir "$WORK/android/zip"

DEST="$OUT_DIR/moonscars"
rm -rf "$DEST" && mkdir -p "$DEST/lib" "$DEST/data"
cp -f "$ROOT/portmaster/Moonscars.sh" "$OUT_DIR/Moonscars.sh"
chmod 755 "$OUT_DIR/Moonscars.sh"
cp -f "$ROOT/portmaster/moonscars/port.env" "$DEST/port.env"
cp -f "$ROOT/portmaster/moonscars/gamepad.ini" "$DEST/gamepad.ini"
cp -f "$ROOT/portmaster/moonscars/port.json" "$DEST/port.json"
cp -a "$WORK/android/zip/." "$DEST/"
cp -f "$UA_HOST" "$DEST/ua_host" && chmod 755 "$DEST/ua_host"
cp -f "$PLAYER_DIR/Variations/il2cpp/Release/Libs/arm64-v8a/libmain.so" "$DEST/lib/libmain.so"
cp -f "$PLAYER_DIR/Variations/il2cpp/Release/Libs/arm64-v8a/libunity.so" "$DEST/lib/libunity.so"
cp -f "$LIBIL2CPP_MONO" "$DEST/lib/libil2cpp.so"
cp -f "$MONO_DIR/libmonobdwgc-2.0.so" "$DEST/lib/libmonobdwgc-2.0.so"
[ -f "$MONO_DIR/libMonoPosixHelper.so" ] && cp -f "$MONO_DIR/libMonoPosixHelper.so" "$DEST/lib/libMonoPosixHelper.so"
[ -f "$MONO_DIR/libmono-native.so" ] && cp -f "$MONO_DIR/libmono-native.so" "$DEST/lib/libmono-native.so"

if [ "$MAKE_RELEASE" -eq 1 ]; then
  REL_ZIP="$ROOT/out/Moonscars-ARM64-Runtime-${RELEASE_TAG}.zip"
  REL_STAGE="$WORK/rel_stage"
  rm -rf "$REL_STAGE" "$REL_ZIP"
  mkdir -p "$REL_STAGE/arm64/unity-2021.3-mbe"
  cp -f "$UA_HOST" "$REL_STAGE/arm64/ua_host"
  cp -f "$LIBIL2CPP_MONO" "$REL_STAGE/arm64/libil2cpp.so"
  cp -f "$MONO_DIR/libmonobdwgc-2.0.so" "$REL_STAGE/arm64/unity-2021.3-mbe/"
  [ -f "$MONO_DIR/libMonoPosixHelper.so" ] && cp -f "$MONO_DIR/libMonoPosixHelper.so" "$REL_STAGE/arm64/unity-2021.3-mbe/"
  [ -f "$MONO_DIR/libmono-native.so" ] && cp -f "$MONO_DIR/libmono-native.so" "$REL_STAGE/arm64/unity-2021.3-mbe/"
  (cd "$REL_STAGE" && zip -q -r -9 "$REL_ZIP" arm64)
  rm -rf "$REL_STAGE"
  echo "==> Built clean open-source runtime archive: $REL_ZIP ($(du -h "$REL_ZIP" | awk '{print $1}'))"
fi

echo "==> Done! PortMaster package ready in $OUT_DIR (Moonscars.sh + moonscars/)"
du -sh "$DEST"
