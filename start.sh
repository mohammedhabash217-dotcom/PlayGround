#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
STATIC_DIR="$PROJECT_DIR/dist"
META_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
export PROJECT_DIR STATIC_DIR

run() {
  /usr/bin/time -p "$@"
}

[[ "$PORT" =~ ^[0-9]+$ ]] && (( PORT > 0 && PORT < 65536 )) || { echo "Invalid PORT: $PORT" >&2; exit 1; }
run mkdir -p "$STATIC_DIR" "$META_DIR"

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --no-audit --no-fund
  else
    run npm install --no-audit --no-fund
  fi
  if run node -e 'const p=require(process.argv[1]); process.exit(p.scripts?.build ? 0 : 1)' "$PROJECT_DIR/package.json"; then
    run npm run build
  fi
fi

# Use an existing static build, or stage the project's plain HTML entrypoint.
if [[ ! -f "$STATIC_DIR/index.html" && -f "$PROJECT_DIR/index.html" ]]; then
  run cp "$PROJECT_DIR/index.html" "$STATIC_DIR/index.html"
fi
if [[ ! -f "$STATIC_DIR/index.html" ]]; then
  run bash -c 'cat > "$1/index.html" <<"HTML"
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>PlayGround</title>
<style>*,*:before,*:after{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;background:radial-gradient(ellipse at 50% 0,#24324e,#10131d 62%);color:#f4f6ff;font:16px/1.55 system-ui,sans-serif}.card{width:min(90vw,680px);padding:clamp(28px,7vw,64px);border:1px solid #ffffff24;border-radius:24px;background:#ffffff0b;box-shadow:0 24px 90px #0006}small{color:#9ba8ca;text-transform:uppercase;letter-spacing:.18em}h1{font-size:clamp(38px,8vw,68px);line-height:1.02;margin:18px 0}p{color:#b9c1d7;max-width:48ch}.dot{display:inline-block;width:9px;height:9px;border-radius:50%;background:#79e2b2;margin-right:9px;box-shadow:0 0 16px #79e2b2}</style></head>
<body><main class="card"><small><span class="dot"></span>Static preview ready</small><h1>PlayGround</h1><p>The project preview server is running. Add a built <code>dist/index.html</code> or a root <code>index.html</code> to publish the application here.</p></main></body></html>
HTML' _ "$STATIC_DIR"
fi

run node -e 'const fs=require("node:fs"); fs.writeFileSync(process.argv[1], JSON.stringify({project:process.env.PROJECT_DIR,directory:process.env.STATIC_DIR}, null, 2)+"\n")' "$META_DIR/deployment-output.json"
echo "Serving $STATIC_DIR on 0.0.0.0:$PORT"
run python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$STATIC_DIR"
