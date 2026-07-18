# Handoff: Building the cmux iOS app from source (free path)

**Question being answered:** The iOS version of cmux is normally gated behind the paid
**Founders Edition** ($30/month). Is the iOS source actually in this repo, and can we
build a working app ourselves without paying?

**Short answer: Yes — the app builds and runs from source. Verified end-to-end below.**
What the $30/month actually buys is *convenience + hosted backend + the AI feature*,
**not** access to secret source. There is **no payment / StoreKit / receipt / "Founders"
gate anywhere in the iOS code.**

---

## Verified results (on the origin machine)

- Toolchain: **Xcode 26.6 / Swift 6.3.3**, macOS (Apple Silicon).
- `** BUILD SUCCEEDED **` — a real `cmux.app` compiled from source, **zero errors**.
- Installed + launched in the iOS 26.5 Simulator; it renders the native cmux
  **sign-in screen** (Apple / Google / GitHub + email code).
- All dependencies resolve from **public** sources (details below).
- The sign-in wall is the **backend** boundary, not a build/licensing one.

### Exact build command that worked

```bash
# 1) One-time: fetch the GhosttyKit binary (see below) — it ships as an empty placeholder.
GHOSTTY_SHA=$(git -C ghostty rev-parse HEAD 2>/dev/null || echo bb30526cdab8f5fb08ae43e404e3aacc40d3ffc3) \
  bash scripts/download-prebuilt-ghosttykit.sh

# 2) Build for a concrete iOS 18+ simulator (signing off — not needed for simulator).
xcodebuild build \
  -workspace ios/cmux.xcworkspace \
  -scheme cmux-ios \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath /tmp/cmux-dd \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

# 3) Boot + install + launch
xcrun simctl boot 'iPhone 17 Pro'; open -a Simulator
xcrun simctl install booted /tmp/cmux-dd/Build/Products/Debug-iphonesimulator/cmux.app
xcrun simctl launch booted dev.cmux.ios
```

---

## Dependency map (what's "secret" vs. present)

The public README implies a runtime is missing ("No Rust, Iroh, or Zig dependency is
linked into this shell"). In the actual source, everything needed is present or public:

| Component | Where | Status |
|---|---|---|
| iOS app + Xcode project | `ios/` (`cmux.xcworkspace`, scheme `cmux-ios`) | ✅ in repo, GPL-3.0 |
| `CMUXMobileCore` (pairing, attach-ticket, transport model) | `Packages/Shared/CMUXMobileCore` | ✅ ~13k LOC of real Swift |
| `CmuxIrohTransport` (networking) | `Packages/Shared/CmuxIrohTransport` | ✅ 226 Swift files |
| `IrohLib` (Rust FFI networking core) | fork `manaflow-ai/iroh-ffi` @ `v1.0.2-cmux.2` | ✅ **public, Apache-2.0**; ships `IrohLib.xcframework` release asset |
| Sentry, swift-crypto, Highlightr | SwiftPM | ✅ public |
| Payment / StoreKit / receipt / Founders gate | — | ❌ **does not exist** in iOS source |

### The one real build blocker: `GhosttyKit.xcframework`

Ships as an **empty placeholder** (the terminal rendering engine, from submodule
`manaflow-ai/ghostty`). Two ways to populate it:

- **Fast (no zig):** `scripts/download-prebuilt-ghosttykit.sh` — downloads a
  checksum-verified prebuilt xcframework from the **public** `manaflow-ai/ghostty`
  GitHub releases, keyed by the pinned ghostty commit SHA. (~131 MB tar, ~539 MB extracted.)
- **From source:** `scripts/ensure-ghosttykit.sh` — requires `brew install zig`.

`GhosttyKit.xcframework` is gitignored, so it is **not** committed here — re-run the
download on the new machine.

---

## Gotchas / environment notes

- **`swift test --package-path ios/cmuxPackage` fails on the command line** with a macOS
  host-platform floor mismatch (`requires macos 10.13, but depends on ... macos 14.0`).
  That's a *host-build* quirk of the CLI path, **not** an iOS build problem. Build the
  iOS app via `xcodebuild` against a simulator destination instead.
- **Simulator runtime:** the app's deployment target is **iOS 18.4** (`.iOS(.v18)`).
  You need an **iOS 18+ simulator runtime** installed (`xcodebuild -downloadPlatform iOS`
  or Xcode ▸ Settings ▸ Components). An iOS 17.x-only machine has no eligible
  destination and every build fails at destination resolution (misleading — looks like
  a code error but isn't).
- **Signing:** for **simulator** builds, none needed (`CODE_SIGNING_ALLOWED=NO`). For a
  **physical iPhone** you need your own Apple account + to change bundle id / team
  (repo uses `dev.cmux.ios`, team `7WLXT3NR37`) and strip entitlements you can't
  provision (push `aps-environment`, app-groups, keychain-groups, wifi-info).

---

## The auth wall (why a built app still can't pair to your Mac)

The built app boots to a **Stack Auth** sign-in gate. Getting past it:

- **Legit:** sign in with your own Google/GitHub/Apple (the buttons create a real cmux
  account on their server). Gets you into the app UI.
- **`42` dev shortcut — DO NOT USE:** typing `42` in the email field
  (`AuthCoordinator.sendCode`, active only on `CMUX_DEV_AUTH` debug + `.development`)
  is **not** a local bypass — it calls `requireOnline()` and logs into a **shared
  hardcoded maintainer dogfood account** on manaflow's **live** Stack Auth dev project.
  Using it means authenticating as *someone else's* account on a third party's
  production server. Left untried on purpose. (The literal credentials live in
  `Packages/Shared/CmuxAuthRuntime/.../AuthCoordinator.swift` if you ever need to audit
  the mechanism — no need to copy them anywhere.)
- **Clean local-only path (TODO / not yet investigated):** point the app at a mock/stub
  auth so nothing touches their servers or shared account. This is the right
  "fully self-contained" next step.

---

## Self-hosting the backend — it's NOT just auth

`web/` in this repo **is** the cmux.com server (Next.js 16). Most backend source is
present. The phone↔Mac path leans on several services:

| Service | Role | Source |
|---|---|---|
| **Stack Auth** (`@stackframe/stack`) | Sign-in; all pairing scoped to `user.id` | 3rd-party SaaS — run your own Stack project |
| **Iroh trust broker / registry** (`web/services/iroh/`) | **Core of pairing** — peers publish signed EndpointID + discover each other. No pairing without it. | ✅ in repo; needs Postgres/Neon |
| **Relay fleet** (`web/services/relay/`, `*.relay.cmux.dev`) | Iroh NAT-traversal relays for bootstrap | ✅ catalog/minter in repo |
| **Presence** (`workers/presence/`, `presence.cmux.dev`) | Live device online/offline | ✅ Cloudflare DO worker, full source (optional) |
| **Subrouter** (`web/services/subrouter/`) | Multi-tenant AI-account API (paid AI feature) | ✅ in repo; off unless secrets set |
| **Billing** (`web/services/billing/`) | Stripe checkout for Founders Edition | ✅ (irrelevant to self-host) |

**Minimum viable self-host to pair phone↔Mac without cmux's cloud:**
(1) a Stack Auth project, (2) the Iroh trust broker/registry + a DB, (3) ≥1 Iroh relay.
Presence is optional polish. This is exactly what **open issue #8003 ("first-class BYO
VPS backend with fully direct data path")** wants to make turnkey — today it's DIY.

---

## Next steps for the other machine

1. Install Xcode + an **iOS 18+ simulator runtime** (`xcodebuild -downloadPlatform iOS`).
2. Clone this fork; `git submodule update --init` if you want ghostty source.
3. Run `scripts/download-prebuilt-ghosttykit.sh` (needs the pinned `GHOSTTY_SHA`).
4. Run the `xcodebuild` command above → expect `** BUILD SUCCEEDED **`.
5. To see the app UI: sign in with **your own** Google/GitHub/Apple account.
6. Optional deep dive: investigate a **local/mock auth** path (see auth-wall section)
   and/or stand up the self-host backend stack (see table).

## Relevant open issues (manaflow-ai/cmux)

- **#8003** — first-class BYO VPS backend, no cloud proxy (the self-host ask)
- **#8233** — (closed) iOS 17.5 vs `CMUXMobileCore` 18.0 mismatch (confirms the 18+ floor)
- **#8005** — iOS connection-lost over Tailscale
- **#542** — Founders Edition announcement ($30/mo; thread debates lifetime vs monthly)
