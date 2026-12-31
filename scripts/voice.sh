#!/bin/zsh
# Builds the program that turns voice notes into words, and fetches its models, into .build/voice. Needs Rust.
# Usage: scripts/voice.sh [arm64] [x86_64]   (without one: this Mac's own)
set -euo pipefail
cd "${0:A:h}/.."
out=$PWD/.build/voice
mkdir -p "$out/Voice"
command -v cargo >/dev/null || { print -u2 "Voice notes need Rust to build: https://rustup.rs"; exit 1; }
archs=("$@"); (( $# )) || archs=($(uname -m))
built=()
for a in $archs; do
  t=${${a/arm64/aarch64}}-apple-darwin
  MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --quiet --release --locked --offline --manifest-path voice/Cargo.toml --target $t --target-dir "$out/target"
  built+=("$out/target/$t/release/andthen-hear")
done
lipo -create $built -output "$out/andthen-hear"

# One fixed revision; the sums are of the files as they are used.
from=https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models
get() {
  local to="$out/Voice/$1"
  if [[ ! -f $to ]] || ! print "$2  $to" | shasum -a 256 -c --status; then
    curl -fsSL --retry 3 "$from/$1.gz" | gunzip > "$to.new"
    print "$2  $to.new" | shasum -a 256 -c --status || { rm -f "$to.new"; print -u2 "$1 is not the file it should be."; exit 1; }
    mv -f "$to.new" "$to"
  fi
}
get en-es-it-pt.tzf 93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3
get silero_vad.onnx f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31
cp voice/tinyasr/LICENSE "$out/Voice/TinyASR-LICENSE.txt"
cp voice/Silero-VAD-LICENSE.txt "$out/Voice/"
print "Built $out"
