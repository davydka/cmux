# dmux — a self-hosted personal fork of cmux

`dmux` is a private fork of [cmux](https://github.com/manaflow-ai/cmux) that runs
**fully self-hosted**: your own auth, your own devices, **no cmux cloud and no
server to run**. The macOS app hosts your terminals; your iPhone/iPad view and
control them, connecting **directly over your Tailscale tailnet**.

## What it proves / how it works

| Concern | dmux approach |
|---|---|
| **Auth** | Your own hosted [Stack Auth / Hexclave](https://app.stack-auth.com) project. Both apps sign in against it directly (`api.stack-auth.com`). |
| **Data path** | Phone/iPad ↔ Mac **directly over Tailscale** (`.tailscale` transport). |
| **Discovery / pairing** | The Mac shows a QR (or you type its Tailscale IP:port). No broker. |
| **Backend** | **None.** No web server, no Postgres, no Iroh broker/relay. The Mac validates the phone's token against Stack directly. |

The only always-on dependencies are **hosted Stack** (free, nothing to run) and
**Tailscale** on each device.

## Changes from upstream (the "thin fork")

Kept intentionally small so upstream merges stay clean:

- **Auth for modern Hexclave** (which issues *no* publishable client key):
  - Empty-publishable sign-in (server treats an empty key as absent).
  - Keyless token refresh via `/api/v1/auth/sessions/current/refresh`
    (`vendor/stack-auth-swift-sdk-prerelease/.../APIClient.swift`), instead of the
    legacy OAuth `client_secret = publishable key` flow.
- **Tailscale-direct** (Option 1) — three guards relaxed so the session can ride
  the private tailnet's plaintext TCP:
  - `CmxNetworkByteTransportFactory` (both seams)
  - `MobileShellRouteAuthPolicy.routeAllowsStackAuth` → allow `.tailscale`
- **Iroh disabled** (true no-cloud + reliable reconnect). Upstream defaults
  `AuthEnvironment.irohBrokerBaseURL` to cmux's cloud broker
  (`cmux-staging.vercel.app` / `cmux.com`), so a self-host Mac was still quietly
  contacting cmux's cloud and advertising an Iroh route. iOS then *pins*
  reconnect to that route and drops the Tailscale fallback
  (`storedReconnectRoutes`), so auto-reconnect could never succeed without a
  broker (cmux #8005). The fork turns Iroh off end-to-end:
  - `AuthEnvironment.irohBrokerBaseURL` → `nil` (no broker ⇒ no Iroh; honors an
    explicit `CMUX_IROH_BROKER_BASE_URL` to re-enable).
  - `MobileHostIrohRuntime.setDesiredActive` no-ops when the broker is `nil`
    (Mac never activates Iroh; publishes only Tailscale routes).
  - `ios/cmux/cmuxApp.swift` drops the `.iroh` transport registration, so
    `supportedRouteKinds = [.tailscale, .debugLoopback]` and reconnect dials the
    tailnet directly. (Iroh event-stream/terminal-lane providers are gated on
    `route.kind == .iroh`, so they simply never fire.)
- **Native macOS password sign-in** — command palette entry
  *"Sign In with Password"* (`Sources/ContentView+AuthCommandPalette.swift`),
  bypassing the browser/web handler flow.
- **Config** — your Stack project id (`AuthConfig.swift` / `AuthEnvironment.swift`),
  signing team + bundle id (xcconfig / pbxproj). These are personal; this repo is
  **private** for that reason.

> Security posture: your machines are gated by **Tailscale** (only devices you
> admit to your tailnet can reach them). Stack account users are *not* project
> admins. The Stack **secret server key** lives only in `~/.secrets/`, never here.

## Build & run

Prereqs (macOS): Xcode, a **paid** Apple Developer team (for real-device install),
`zig 0.15.2`, `rust 1.88`, submodules initialised (`git submodule update --init
ghostty vendor/bonsplit`), Tailscale on every device, and a Stack/Hexclave project.

**macOS app** (tag must match the iOS `CMUX_DEV_TAG`):
```bash
CMUX_SKIP_ZIG_BUILD=1 ./scripts/reload.sh --tag dmux --name dmux --launch
```

**iOS app** (phone + iPad; sign with your team, install per device):
```bash
xcodebuild build -workspace ios/cmux.xcworkspace -scheme cmux-ios \
  -destination 'platform=iOS,id=<DEVICE_UDID>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  CMUX_DEV_TAG=dmux PRODUCT_DISPLAY_NAME=dmux \
  -derivedDataPath /tmp/dmux-ios
xcrun devicectl device install app --device <DEVICE_UDID> \
  /tmp/dmux-ios/Build/Products/Debug-iphoneos/cmux.app
```

**Pair:** sign in on all devices (Mac: *Sign In with Password*; iOS: email code or
the `42` dev shortcut) → Mac *Connect iPhone/iPad* for a QR → on iOS *Add Computer*
→ scan the QR (or type the Mac's Tailscale IP + port `58465`).

## Tracking upstream

This is a standalone private repo, not a GitHub fork, so pull cmux updates via git:
```bash
git remote add upstream https://github.com/manaflow-ai/cmux.git   # once
git fetch upstream && git merge upstream/main
```
