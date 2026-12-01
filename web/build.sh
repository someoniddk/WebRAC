#!/usr/bin/env bash
# Build the ReRAC browser build: wasm32 release + wasm-bindgen glue in web/pkg/.
set -euo pipefail
cd "$(dirname "$0")/.."

# Keep the build machine's account name out of published WASM source locations and compiler strings.
local_home_path="$(python3 -c 'import os; print(os.path.realpath(os.path.expanduser("~")))')"
path_remap_flag="--remap-path-prefix=${local_home_path}=/usr/src"
if [[ -n "${CARGO_ENCODED_RUSTFLAGS:-}" ]]; then
  export CARGO_ENCODED_RUSTFLAGS="${CARGO_ENCODED_RUSTFLAGS}"$'\x1f'"${path_remap_flag}"
else
  export RUSTFLAGS="${RUSTFLAGS:+${RUSTFLAGS} }${path_remap_flag}"
fi

export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/target-wasm}"
cargo build -p rc-engine --target wasm32-unknown-unknown --release --features bevy/webgpu
cargo build -p rc-web-indexer --target wasm32-unknown-unknown --release

mkdir -p web/pkg
wasm-bindgen --target web --out-dir web/pkg --out-name rerac --no-typescript \
  "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/rerac.wasm"
wasm-bindgen --target web --out-dir web/pkg --out-name webrac_iso --no-typescript \
  "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/rc_web_indexer.wasm"

node --input-type=module <<'NODE'
import fs from "node:fs";
import path from "node:path";

function cleanGeneratedJavaScript(directory) {
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    const file = path.join(directory, entry.name);
    if (entry.isDirectory()) {
      cleanGeneratedJavaScript(file);
    } else if (file.endsWith(".js")) {
      const source = fs.readFileSync(file, "utf8");
      const clean = source.replace(/[ \t]+$/gm, "").replace(/\n*$/, "\n");
      if (clean !== source) fs.writeFileSync(file, clean);
    }
  }
}

cleanGeneratedJavaScript("web/pkg");
NODE

mkdir -p web/assets
cp -a crates/rc-engine/assets/. web/assets/

node --input-type=module - web/pkg/rerac_bg.wasm web/pkg/rerac_bg.wasm.gz <<'NODE'
import fs from "node:fs";
import zlib from "node:zlib";

const [, , inputPath, outputPath] = process.argv;
fs.writeFileSync(outputPath, zlib.gzipSync(fs.readFileSync(inputPath), { level: 9 }));
NODE

echo "built web/pkg/rerac_bg.wasm ($(du -h web/pkg/rerac_bg.wasm | cut -f1))"
echo "built web/pkg/rerac_bg.wasm.gz ($(du -h web/pkg/rerac_bg.wasm.gz | cut -f1))"
echo "built web/pkg/webrac_iso_bg.wasm ($(du -h web/pkg/webrac_iso_bg.wasm | cut -f1))"
echo "serve: node web/serve.mjs   (then open http://127.0.0.1:8091/)"
