# dmux handoff

Bridge doc for resuming work after renaming `~/Sites/cmux` → `~/Sites/dmux` and starting
a fresh Claude session in the new dir. Companion to the auto-memory
`ios-selfhost-project.md` (has the deep debugging history).

---

## What this repo is

`dmux` = a private, self-hosted **Tailscale-direct, no-cmux-cloud, no-Iroh** fork of cmux.
macOS app hosts terminals; iPhone/iPad view them directly over the tailnet. Auth = the
user's own hosted Stack/Hexclave project. See `DMUX.md` for the fork's intent + changes.

- Branch: **`handoff/ios-self-build`** (this is the fork's line of work)
- Remotes: `origin` = `davydka/cmux`, **`dmux` = `davydka/dmux`** (fork's home),
  `upstream` = `manaflow-ai/cmux`
  - After the rename we repoint `origin` → the dmux remote (see "Dir rename" below).
- Stack/Hexclave project id: `f577d5bf-d6d6-421e-a837-759b021c726d` (empty publishable key)
- Secret server key lives only in `~/.secrets/cmuxterm-dev.env` (NEVER in the repo)

## Devices / build facts

- **iPhone** `djw-air` — UDID `C84354A5-197A-57B0-A8C0-EABF0628F237` (Tailscale `100.96.4.21`)
- **iPad 10g** — UDID `93549584-8174-518B-820D-0157508780D4`
- **Mac** `crumble` — Tailscale `100.104.158.102`, listener port `58465`
- iOS app: bundle `com.davydka.cmuxselfhost`, `CMUXDevTag=dmux`
- Mac app: `com.cmuxterm.app.debug.dmux`, DerivedData tag `cmux-dmux`
- Toolchain: `zig 0.15.2` (`~/.local/bin`), `rust 1.88` (rustup default), submodules
  `ghostty` + `vendor/bonsplit` inited, always `CMUX_SKIP_ZIG_BUILD=1`

### Build commands
```bash
# Mac (Debug, tagged, replaces running app):
CMUX_SKIP_ZIG_BUILD=1 ./scripts/reload.sh --tag dmux --name dmux
# App path: ~/Library/Developer/Xcode/DerivedData/cmux-dmux/Build/Products/Debug/dmux.app

# iOS (per device; same tag+bundle so pairings persist):
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"; export CMUX_SKIP_ZIG_BUILD=1
xcodebuild build -workspace ios/cmux.xcworkspace -scheme cmux-ios \
  -destination 'platform=iOS,id=<UDID>' -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration CMUX_DEV_TAG=dmux PRODUCT_DISPLAY_NAME=dmux \
  -derivedDataPath /tmp/dmux-ios
xcrun devicectl device install app --device <UDID> \
  /tmp/dmux-ios/Build/Products/Debug-iphoneos/cmux.app
```

---

## DONE this session: reconnect fix (cmux #8005) — CONFIRMED on real iPhone (~2.8s)

Two-part root cause (full detail in the memory file):
1. **Iroh disabled** so pairings are Tailscale-only and the Mac stops calling cmux's cloud
   broker (`AuthEnvironment.irohBrokerBaseURL` silently defaulted to `cmux-staging.vercel.app`).
2. **The actual bug:** the reconnect candidate loop's `localCanConnectSecurely` gate trusted
   only `.iroh`/`.debugLoopback` for direct dialing — **`.tailscale` was excluded** — so a
   Tailscale-only pairing deferred to the (nonexistent) Iroh registry and dead-ended
   ("flashing reconnect → disconnected"). Existed in TWO seams (auto-reconnect **and**
   `switchToMac`); now both use one shared helper `routesAreDirectlyDialable(_:)`.

Files (uncommitted → being committed this session):
- `Sources/Auth/AuthEnvironment.swift` — `irohBrokerBaseURL` → nil (fork)
- `Sources/Mobile/MobileHostIrohRuntime+Lifecycle.swift` — `setDesiredActive` no-op when broker nil
- `ios/cmux/cmuxApp.swift` — drop `.iroh` transport registration
- `Packages/iOS/CmuxMobileShell/.../MobileShellComposite+ReconnectRoutes.swift` — new shared helper
- `Packages/iOS/CmuxMobileShell/.../MobileShellComposite.swift` — both gates use the helper
- `Packages/iOS/CmuxMobileShell/.../MobileShellComposite+ConnectionRecovery.swift` + `CMUXMobileRootView.swift` — retry/backoff (defensive)
- `DMUX.md` — documents Iroh-disable
- Tests: `IrohReconnectRouteSelectionTests.swift` + `MobileShellRouteAuthPolicyTests.swift`
  updated to the fork's invariant + new regression test
  `tailscaleOnlyPairingReconnectsDirectlyOverTrustedTailnet`

All reversible via env `CMUX_IROH_BROKER_BASE_URL` (points Iroh back at a broker).

### Known-failing tests (deliberately left upstream-identical to ease merges)
6 tests in `IrohReconnectRouteSelectionTests.swift` test the Tailscale→Iroh **registry-upgrade**
flow the fork supersedes with direct Tailscale dialing. Left unmodified to minimize
merge-conflict surface. Revisit (redesign or `.disabled`) if/when the fork gets CI:
- `reconnectUsesSingleRegistrySnapshotToRescueNonActiveMacWithNoLocalRoutes` (attemptedKinds seq)
- `reconnectManyLegacyMacsReadsOnePostRegistryStoreSnapshot` (attemptedKinds seq)
- `concurrentPresenceUpgradeIsUsedWhenRegistryReturnsTheSameIrohRoutes`
- `concurrentPresenceUpgradeWinsWhenRegistrySnapshotHasNoMatchingDevice`
- `switchToLegacySavedMacUpgradesFromRegistryWithoutRescan`
- `switchUpgradesLegacyTargetWhileAnotherMacStaysConnected`

---

## Immediate follow-ups

### 1. GitHub push (retry tomorrow)
`davydka/dmux` `main` is at `974c9ee6a` (bulk of history up). Remaining ~313 commits are
0.9 MB but spread over ~12.7k objects (upstream's committed-then-removed `node_modules/` +
`mux/target/` baggage — NOT ours; do NOT `filter-repo`, it'd diverge from upstream). Pushes
died at GitHub's server-side sideband step, worsened by secondary-rate-limit from many rapid
retries. **Fix = wait for the limit to reset, then one clean push:**
```bash
git push origin <branch>   # from ~/Sites/dmux after the rename (origin = dmux)
```
If it still dies cold, it's the object-count ceiling — accept partial or revisit.

### 2. iPad — already on the latest build (`00:25:47`, the switchToMac fix). No action.

### 3. Workspace migration (dmux Mac app inherits production cmux's open workspaces)
Session state is `~/Library/Application Support/cmux/session-<bundleid>.json` (portable,
same schema, no embedded bundle id). To have dmux show production cmux's workspaces:
```bash
# quit BOTH cmux and dmux first, then:
cp ~/Library/Application\ Support/cmux/session-com.cmuxterm.app.json \
   ~/Library/Application\ Support/cmux/session-com.cmuxterm.app.debug.dmux.json
# relaunch dmux -> restores layout + working dirs (NOT live processes; terminals re-spawn)
```
`~/.config/cmux/cmux.json` settings are already shared across all instances.

### Dir rename (the last action of the old session)
```bash
cd ~ && mv ~/Sites/cmux ~/Sites/dmux && cd ~/Sites/dmux
git remote rename origin cmux-fork      # davydka/cmux, keep for reference
git remote rename dmux origin           # davydka/dmux becomes origin
# upstream (manaflow-ai/cmux) unchanged
```
Derived data (`cmux-dmux`), submodules, Xcode project are all path-independent — unaffected.

---

## Roadmap / brainstorm topics (best tackled in the fresh session)

**Theme: keep the fork current + get fresh builds onto all my devices with minimal effort.**

- **Regular upstream merges.** `git fetch upstream && git merge upstream/main`. Fork changes
  are ~8 files, well-commented → conflicts stay localized. Levers: `git rerere` to auto-replay
  recurring resolutions; consider refactoring fork changes to be *additive behind an env flag*
  (`CMUX_SELFHOST=1`) so they touch fewer upstream lines.
- **Automated build + distribute (`dmux-sync`).** Script: fetch upstream → merge → on clean,
  rebuild Mac + iOS → reinstall to connected devices → `cmux notify`; on conflict, stop +
  notify. Schedule via launchd/cron (nightly) or on-demand. iOS auto-install only when devices
  are plugged in + cert valid (paid team = 1-yr). A `make deploy` could fan out to all devices.
- **dmux on the work machine.** If it's a **Mac** → runs the dmux Mac app → **multi-Mac** (phone
  pairs with home OR work Mac). Install via Release+notarized DMG (reuse `/release` flow under
  the dmux identity, no rebuild needed on the target) or repo+build. Needs same Stack project +
  Tailscale. If not a Mac → SSH target only (below), not a host.
- **Add Windows / Linux to the tailnet.** No cmux client for those. Once on Tailscale, **SSH
  into them from a cmux terminal** on the Mac; explore cmux's remote-workspace / SSH-URL support
  (`Sources/CmuxSSHURLRequest.swift`, `RemoteTmuxHost.swift`) for a first-class remote workspace.
  Windows: OpenSSH server or WSL.

---

## Resume checklist for the new session
1. `cd ~/Sites/dmux`, confirm `git status` clean, `git log --oneline -3`.
2. Recall the memory `ios-selfhost-project.md` for deep context.
3. Pick a roadmap item (likely: the push retry, then `dmux-sync` design).
