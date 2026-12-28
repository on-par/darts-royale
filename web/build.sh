#!/bin/bash
# Builds the browser version. Nothing big lands in the repo: everything goes to $OUT on the T7.
#   ./web/build.sh          the game (WebAssembly) and the page
#   ./web/build.sh assets   also repack people and sounds (needs $DARTS_T7/assets/bundle, Node and ffmpeg)
#   ./web/build.sh page     only the page, when no Swift has changed
#   DEBUG=1 ./web/build.sh  faster build, slower game
# One-time setup: brew install swift binaryen, then
#   /opt/homebrew/opt/swift/bin/swift sdk install --swift-sdks-path $OUT/sdk <the matching wasm SDK from swift.org/install>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${DARTS_WEB:-/Volumes/UnrealT7/darts-web}"; T7="${DARTS_T7:-/Volumes/DartsT7}"
SWIFT="${SWIFT:-/opt/homebrew/opt/swift}"
SDK=$(ls -d "$OUT"/sdk/*_wasm.artifactbundle/*/wasm32-unknown-wasip1 | tail -1)
B="$OUT/build"; DIST="$OUT/dist"; mkdir -p "$B/stubs" "$DIST"
WASM=(-target wasm32-unknown-wasip1 -sdk "$SDK/WASI.sdk" -resource-dir "$SDK/swift.xctoolchain/usr/lib/swift_static" -static-stdlib)
SWIFTC="${SWIFTC:-$(ls -d "$SWIFT"/Swift-*.xctoolchain/usr/bin/swiftc)}"     # this one has a WebAssembly linker beside it
# clang looks for its runtime under a different name than the SDK uses
mkdir -p "$B/clang/lib/wasm32-unknown-wasip1"; ln -sf "$SDK/swift.xctoolchain/usr/lib/swift_static/clang/lib/wasip1/libclang_rt.builtins-wasm32.a" "$B/clang/lib/wasm32-unknown-wasip1/libclang_rt.builtins.a"
export TMPDIR="$B"

if [ "${1:-}" != page ]; then
# `import SceneKit` and friends must resolve to something. The names they stand for are in web/Sources.
if [ ! -f "$B/stubs/done" ] || [ web/Stubs/Foundation.swift -nt "$B/stubs/done" ]; then
  for m in Foundation simd SceneKit UIKit AVFoundation GameController Combine; do
    src="web/Stubs/$m.swift"; [ -f "$src" ] || src=web/Stubs/Empty.swift
    case $m in SceneKit|UIKit|AVFoundation) src=web/Stubs/UsesFoundation.swift ;; esac      # on Apple platforms these bring Foundation along
    "$SWIFTC" "${WASM[@]}" -I "$B/stubs" -module-name "$m" -emit-module -emit-module-path "$B/stubs/$m.swiftmodule" -parse-as-library -O "$src"
  done
  touch "$B/stubs/done"
fi

APP=(Mesh MeshParts Materials MatchRenderer BlasterModel BargeModel YardModels YardRenderer Character People GameSession MenuStage HUDModels TouchState Sounds Profile WorldRenderer Render/PipelineSource)
OPT=(-O -wmo); [ -n "${DEBUG:-}" ] && OPT=(-Onone)
"$SWIFTC" "${WASM[@]}" "${OPT[@]}" -swift-version 5 -module-name DartsWeb -parse-as-library -I "$B/stubs" -enable-experimental-feature Extern -num-threads 8 \
  -Xcc -D_WASI_EMULATED_SIGNAL -Xcc -D_WASI_EMULATED_MMAN -suppress-warnings \
  $(ls Sources/Core/*.swift | grep -v Link.swift) $(printf 'Sources/App/%s.swift ' "${APP[@]}") web/Sources/*.swift \
  -emit-executable -o "$B/game.wasm" \
  -use-ld=lld -Xclang-linker -mexec-model=reactor -Xclang-linker -resource-dir -Xclang-linker "$B/clang" -Xlinker --gc-sections -Xlinker --strip-debug -Xlinker -z -Xlinker stack-size=4194304 -Xlinker --initial-memory=134217728 -Xlinker --max-memory=2147483648 \
  -lwasi-emulated-mman -lwasi-emulated-signal -lwasi-emulated-process-clocks -lwasi-emulated-getpid
if [ -z "${DEBUG:-}" ]; then wasm-opt -O3 --strip-debug --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext --enable-mutable-globals --enable-simd "$B/game.wasm" -o "$DIST/game.wasm"
else cp "$B/game.wasm" "$DIST/game.wasm"; fi
fi

if [ "${1:-}" = assets ]; then
  node web/tools/pack.mjs "$T7/assets/bundle" "$DIST" "$B"
  # GitHub takes these files from the live site and checks them against this list. See README.
  (cd "$DIST" && find people sounds.flac sounds.json music.mp3 -type f | LC_ALL=C sort | xargs shasum -a 256) > web/assets.sha256
fi
rsync -a web/site/ "$DIST/"
# The surface maps have one source, the Metal one
node web/tools/surfaces.mjs Sources/App/Render/Forge.metal "$DIST/surfaces.js"
# Clients cache by content: the page names every file with its hash.
node web/tools/stamp.mjs "$DIST"
ls -la "$DIST"
