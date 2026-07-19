#!/usr/bin/env bash
# rebuild-crumble-dmux.sh — rebuild crumble's dmux at HEAD with Iroh truly disabled.
#
# RUN THIS FROM Terminal.app / iTerm — **NOT from inside dmux**. It terminates and
# relaunches crumble's dmux, which kills any Claude session hosted inside it (that
# session will auto-resume on the new build). A guard below refuses to run inside a
# cmux/dmux terminal.
#
# Why the extra steps: reload.sh injects LSEnvironment:CMUX_IROH_BROKER_BASE_URL=
# https://cmux-staging.vercel.app, which re-enables Iroh even on an a2cb51339 build.
# So we build via reload.sh, then strip that key + re-sign before launching.
# See DMUX-HOSTS.md gotcha #9.
set -euo pipefail

# --- safety: never run inside a cmux/dmux terminal (would self-destruct) ---
if [[ -n "${CMUX_SOCKET_PATH:-}" || -n "${CMUX_TAG:-}" || -n "${CMUX_WORKSPACE_ID:-}" ]]; then
  echo "REFUSING: this looks like a cmux/dmux terminal (CMUX_* env is set)." >&2
  echo "Run it from Terminal.app or iTerm — it restarts crumble's dmux and would kill this session." >&2
  exit 1
fi

REPO="${CMUX_REPO:-$HOME/Sites/dmux}"
cd "$REPO"
APP="$HOME/Library/Developer/Xcode/DerivedData/cmux-dmux/Build/Products/Debug/dmux.app"
SOCK="/tmp/cmux-debug-dmux.sock"

echo "==> HEAD: $(git rev-parse --short HEAD)  ($(git log -1 --format=%s | cut -c1-50))"
echo "==> Building crumble dmux (terminates the running instance; ~a few min)..."
# NO_GLOBAL_CLI_LINKS so it doesn't repoint the global \`cmux\`; no --launch (we launch after the plist fix).
CMUX_SKIP_ZIG_BUILD=1 CMUX_RELOAD_NO_GLOBAL_CLI_LINKS=1 \
  ./scripts/reload.sh --tag dmux --name dmux

[[ -d "$APP" ]] || { echo "error: built app not found at $APP" >&2; exit 1; }

echo "==> Stripping Iroh broker from plist (make it truly no-cloud)..."
/usr/libexec/PlistBuddy -c "Delete :LSEnvironment:CMUX_IROH_BROKER_BASE_URL" "$APP/Contents/Info.plist" 2>/dev/null \
  && echo "    removed CMUX_IROH_BROKER_BASE_URL" || echo "    (key already absent)"

echo "==> Re-signing (ad-hoc; plist edit invalidated the signature)..."
codesign --force --deep --sign - "$APP" >/dev/null 2>&1
codesign --verify --strict "$APP" && echo "    signature OK"

echo "==> Launching new build (clean env)..."
env -u CMUX_SOCKET -u CMUX_SOCKET_PASSWORD -u CMUX_SOCKET_PATH -u CMUX_WORKSPACE_ID -u CMUX_TAG \
  open "$APP"

echo "==> Waiting for it to come up..."
NP=""
for i in $(seq 1 25); do
  NP="$(pgrep -f "/dmux.app/Contents/MacOS/cmux DEV" || true)"
  [[ -n "$NP" && -S "$SOCK" ]] && { echo "    up (pid $NP) after ${i}s"; break; }
  sleep 1
done
sleep 4

echo
echo "======================= VERIFY ======================="
echo "version:        $("$APP/Contents/Resources/bin/cmux" --version 2>&1 | head -1)"
echo "iroh in plist:  $(/usr/libexec/PlistBuddy -c 'Print :LSEnvironment:CMUX_IROH_BROKER_BASE_URL' "$APP/Contents/Info.plist" 2>&1)"
NP="$(pgrep -f "/dmux.app/Contents/MacOS/cmux DEV" | head -1 || true)"
if [[ -n "$NP" ]]; then
  echo "UDP sockets:    $(lsof -nP -iUDP -a -p "$NP" 2>/dev/null | grep -c UDP)   (want ~0 = Iroh off)"
  PORT="$(lsof -nP -iTCP -sTCP:LISTEN -a -p "$NP" 2>/dev/null | grep LISTEN | grep -oE ':[0-9]+ ' | tr -d ': ' | head -1)"
  echo "listener port:  ${PORT:-?}   (phone stored crumble at 58465 — if this differs, re-pair)"
fi
echo "======================================================"
echo
echo "If your phone/iPad loses crumble, background+foreground the app; re-pair only if the port changed."
# best-effort notify
"$APP/Contents/Resources/bin/cmux" --socket "$SOCK" notify \
  --title "crumble dmux rebuilt" --body "a2cb51339, Iroh off. Check devices reconnect." >/dev/null 2>&1 || true
echo "Done."
