# dmux hosts — crumble ↔ dose

Tracking doc for the multi-Mac dmux setup: per-host facts and the **discrepancies/gotchas**
that differ between the two installs. Companion to `HANDOFF-dmux.md` and `DMUX.md`.
Feeds the future `dmux-sync` automation (roadmap #5). Last updated 2026-07-19.

## Host matrix

| | **crumble** (home) | **dose** (work) |
|---|---|---|
| Role | dev/build machine **+** dmux host | dmux host only |
| Tailscale IP | `100.104.158.102` | `100.124.243.42` |
| dmux install method | **built**: `CMUX_SKIP_ZIG_BUILD=1 ./scripts/reload.sh --tag dmux --name dmux` | **copied**: ad-hoc `dmux.app` scp+ditto from crumble, quarantine cleared |
| dmux app path | `~/Library/Developer/Xcode/DerivedData/cmux-dmux/Build/Products/Debug/dmux.app` | `/Applications/dmux.app` |
| dmux bundled CLI | `…/dmux.app/Contents/Resources/bin/cmux` | `/Applications/dmux.app/Contents/Resources/bin/cmux` |
| dmux version | `0.64.19 (99) [a2cb51339]` (✅ Iroh off) | `0.64.19 (99) [a2cb51339]` (✅ Iroh off) |
| dmux bundle id | `com.cmuxterm.app.debug.dmux` | same |
| dmux debug socket | `/tmp/cmux-debug-dmux.sock` (**passwordless**) | `/tmp/cmux-debug-dmux.sock` (**passwordless**) |
| Global `cmux` on PATH | **yes → PRODUCTION cmux** (`/Applications/cmux.app/Contents/Resources/bin/cmux`) | **none** |
| Production cmux | installed `/Applications/cmux.app` | installed + running `/Applications/cmux.app` |
| Repo checkout | `~/Sites/dmux` (full: scripts, helper) | **none** |
| Homebrew | `/opt/homebrew` (6.0.11) | `/opt/homebrew` (present) |
| tmux | `3.7b` (`/opt/homebrew/bin/tmux`) | `3.7b` (`/opt/homebrew/bin/tmux`) |
| `remoteTmux.beta.enabled` | `true` (in `cmux.json`) | `true` (in `cmux.json`) |
| dmux session file | `session-com.cmuxterm.app.debug.dmux.json` | migrated from dose's prod cmux session |

## Discrepancies & gotchas (the things that bite)

1. **dose has no repo and no global `cmux`.** Only the copied `/Applications/dmux.app` exists.
   Run the dmux CLI via the bundled binary (below) or from inside a dmux terminal.
2. **crumble's global `cmux` is PRODUCTION cmux, not dmux.** A bare `cmux …` in a normal
   crumble shell hits prod cmux's socket. To target dmux, use the bundled CLI + explicit socket.
3. **`scripts/cmux-debug-cli.sh` does NOT work for this build.** It resolves the CLI at
   `…/Debug/cmux DEV <tag>.app/…`, but we built with `--name dmux`, so the app is `dmux.app`.
   The helper errors "Tagged cmux CLI not found". Use the bundled CLI directly instead.
4. **Homebrew is not on the non-interactive ssh PATH.** `ssh dose 'brew …'` reports
   "brew not found" even though brew is installed. Prefix with `eval "$(/opt/homebrew/bin/brew shellenv)"`.
5. **The dmux debug socket is passwordless** (`/tmp/cmux-debug-dmux.sock`, both machines).
   The bundled CLI reaches it with `--socket /tmp/cmux-debug-dmux.sock` and no password.
6. **The app's executable is named `cmux DEV`** inside the bundle
   (`dmux.app/Contents/MacOS/cmux DEV`) even though the bundle/app is `dmux`. Affects `pgrep` patterns.
7. **The `remoteTmux` beta gate reads UserDefaults, NOT `cmux.json`.** `RemoteTmuxController.isEnabled`
   does `UserDefaults.standard.object(forKey: "remoteTmux.beta.enabled")` — the synchronous AppKit
   gate never consults the JSONC-managed value. So editing `cmux.json` (even with a restart) does
   nothing; `cmux config reload` doesn't help either. **Enable it with:**
   `defaults write com.cmuxterm.app.debug.dmux "remoteTmux.beta.enabled" -bool true` — the running
   app picks it up **live** (no restart), or use Settings → Beta Features → Remote tmux.
   Symptom if unset: `cmux ssh-tmux <host>` → `Error: disabled: remote tmux beta is disabled`.
   (We keep the `cmux.json` entry too so it survives, but the UserDefaults key is what actually gates.)
8. **Mobile-host port drifts → stale pairings die silently (no-broker fork).** The mobile-host
   listener defaults to **58465** but falls back to a random port if 58465 is taken (e.g. by the
   Mac's *production* cmux also hosting). The phone bakes in whatever port it saw at pairing;
   if dmux later rebinds to a different port, the phone keeps dialing the old one and shows
   "reachable over Tailscale, but cmux isn't running" — with **no broker to republish the new port**,
   it can't self-heal. **Fix: re-pair (fresh QR captures the current port).** Verify via the phone's
   `paired-macs.sqlite3` → `mac_routes` (pull with `devicectl device copy from`). See task #7.
9. **reload.sh RE-ENABLES Iroh via the plist, even on an `a2cb51339` build.** `AuthEnvironment.irohBrokerBaseURL`
   returns the `CMUX_IROH_BROKER_BASE_URL` env value when set+non-empty (else `nil` = Iroh off). reload.sh
   injects `LSEnvironment:CMUX_IROH_BROKER_BASE_URL = https://cmux-staging.vercel.app`, so the app calls the
   cloud broker regardless of the source default. **To be truly no-cloud you must DROP that plist key** (unset
   or empty → code returns nil). Verify Iroh is off at runtime: `lsof -nP -iUDP -a -p <dmux-pid> | grep -c UDP`
   should be ~0 (magicsock opens dozens when Iroh is active).
   - **dose: DONE (2026-07-19)** — rebuilt at `a2cb51339`, `CMUX_IROH_BROKER_BASE_URL` removed, verified 0 UDP sockets.
   - **crumble: DONE (2026-07-19)** — rebuilt at `a2cb51339` via `rebuild-crumble-dmux.sh` run from Terminal.app,
     `CMUX_IROH_BROKER_BASE_URL` stripped, verified 0 UDP sockets + port stayed 58465 (phone auto-reconnected, no
     re-pair). Note: reload.sh's `${CMUX_IROH_BROKER_BASE_URL:-staging}` uses `:-`, so an *empty* override still
     falls back to staging — the script strips the plist key post-build instead. Can't be rebuilt from inside
     crumble's dmux (`reload.sh --tag dmux` kills the tagged `cmuxd` + deletes the socket + terminates the app,
     which kills any Claude session hosted there — including the agent); the script guards against that.
   - **Session-safe rebuild recipe (used for dose):** plain `xcodebuild -project cmux.xcodeproj -scheme cmux
     -configuration Debug -destination platform=macOS -derivedDataPath <throwaway> PRODUCT_BUNDLE_IDENTIFIER=
     com.cmuxterm.app.debug.dmux CMUX_SIDEBAR_EXTENSION_POINT_ID=com.cmuxterm.app.debug.dmux.cmux.sidebar
     CMUX_SKIP_ZIG_BUILD=1 build` (does NOT touch cmuxd/sockets) → transplant `LSEnvironment` from the current
     `dmux.app` **minus** `CMUX_IROH_BROKER_BASE_URL`, set `CFBundleName=dmux`, point CLI/shell-integration paths
     at the target install → `codesign --force --deep -s -` → ditto → deploy.

## CLI targeting cheatsheet

Run a dmux CLI command against the running dmux instance:

```bash
# crumble (from any shell):
~/Library/Developer/Xcode/DerivedData/cmux-dmux/Build/Products/Debug/dmux.app/Contents/Resources/bin/cmux \
  --socket /tmp/cmux-debug-dmux.sock <cmd>

# dose (from any shell, e.g. over ssh):
/Applications/dmux.app/Contents/Resources/bin/cmux --socket /tmp/cmux-debug-dmux.sock <cmd>

# simplest anywhere: open a terminal INSIDE dmux, then
"$CMUX_BUNDLED_CLI_PATH" <cmd>       # socket + password auto-injected by dmux
```

## SSH topology (both directions passwordless)

- `crumble → dose`: crumble's `~/.ssh/id_ed25519` authorized on dose.
- `dose → crumble`: dose's `~/.ssh/id_ed25519` authorized on crumble (Remote Login enabled on crumble).
- Hostnames resolve via Tailscale MagicDNS: `ssh dose`, `ssh crumble`.

## Persistent remote workspaces (`cmux ssh-tmux`)

Mirrors a remote host's **tmux** sessions into dmux's native UI over `ssh … tmux -CC`
(control mode). The remote tmux server keeps running after you detach → persistence.
Beta feature (`remoteTmux.beta.enabled`), CLI/URL-driven (no UI button).

Prereqs (all met): tmux ≥ 3.2 on the mirrored host, beta enabled on the controlling host,
passwordless ssh into the mirrored host.

```bash
# on dose, mirror crumble's tmux sessions into dose's dmux:
cmux ssh-tmux crumble
# on crumble, mirror dose's tmux sessions into crumble's dmux:
cmux ssh-tmux dose
```

(Run inside a dmux terminal, or via the bundled-CLI + `--socket` form above.)
After first enabling the beta, `cmux config reload` the running dmux (or relaunch it).

## Tools

- **`rebuild-crumble-dmux.sh`** (repo root, crumble only) — one-shot to rebuild crumble's dmux at HEAD
  with Iroh disabled (reload.sh build → strip `CMUX_IROH_BROKER_BASE_URL` → re-sign → relaunch → verify).
  **Run from Terminal.app / iTerm, NOT inside dmux** — it restarts crumble's dmux (kills+resumes any Claude
  session hosted there). Has a `CMUX_*`-env guard that refuses to run inside a dmux terminal.
- **`dmux`** (`~/.local/bin/dmux`, on both machines) — shim that runs the tagged dmux bundled CLI
  against the dmux debug socket (`--socket /tmp/cmux-debug-dmux.sock`). Picks the right CLI path per
  machine automatically. Use `dmux <cmd>` anywhere instead of the long bundled-CLI path or the
  broken `cmux-debug-cli.sh`. e.g. `dmux workspace list`, `dmux ssh-tmux dose`, `dmux config reload`.
- **`dmux-sessions`** (`~/.local/bin/dmux-sessions`) — unified view of agent (Claude/Codex)
  sessions across all hosts in its `HOSTS` list. Runs `cmux sessions --json` locally + over SSH
  (no socket needed), prints **needs-input first**, `★`=active, `--all` shows idle/ended,
  `--json` for scripting, `--agent <name>`. Add a Mac by appending to `HOSTS`.
  Note: `cmux sessions` reads `~/.cmuxterm/*-hook-sessions.json` (machine-global, both apps).

## Cleanup candidates (as of 2026-07-19)

Safe (abandoned `selfhost`-tag era + build caches):
- crumble `~/Library/Developer/Xcode/DerivedData/cmux-selfhost` (**6.4 GB**), `/tmp/dmux-ios` (**4.2 GB**),
  `/tmp/cmux-selfhost` (empty), `~/Library/Application Support/cmux/com.cmuxterm.app.debug.selfhost`
  + its `session-*selfhost*.json` files.
- both: my `~/.config/cmux/cmux.json.bak-dmux*` backups (kept during this session; safe to drop now).
Careful (Xcode may be using one — close Xcode first): the 3 default-hash DerivedData dirs on crumble
  `cmux-danls…` (1.5 GB), `cmux-emsg…` (3.6 GB), `cmux-ezsx…` (4.5 GB) — Xcode default derived data.
Structural (not disk):
- Rebuild Mac dmux at HEAD (`a2cb51339`) + redeploy to dose → disables Iroh Mac-side, kills the
  `iroh-debug` churn, makes both current (currently `57c40ccaf`). See gotcha #9.
- Install a consistent `dmux` CLI shim on both (`~/.local/bin/dmux` → bundled CLI + `--socket …`)
  so there's one command that targets the dmux instance on either machine (fixes gotchas #1–3).
- Optional: drop the (inert) `remoteTmux` entry from `cmux.json` since the gate reads UserDefaults (gotcha #7).

## Open items

- Confirm the running dmux honors `remoteTmux.beta.enabled` after `config reload` (else relaunch).
- Keep this table updated when either host's install method, paths, or versions change
  (esp. once `dmux-sync` rebuilds/redeploys).
