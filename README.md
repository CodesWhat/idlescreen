<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/idlescreen-logo.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/idlescreen-logo.png">
    <img src="docs/assets/idlescreen-logo.png" width="200" height="200" alt="idlescreen logo: a silver low-poly CRT with luminous ASCII terrain on a dark slate background">
  </picture>
</p>

<h1 align="center">idlescreen</h1>

<p align="center"><strong>Turn procedural scenes or a live camera into a Metal-rendered field of animated characters.</strong></p>

<p align="center">
  <a href="https://github.com/CodesWhat/idlescreen/releases/latest"><strong>Download for Mac</strong></a>
  · <a href="https://idlescreen.codeswhat.com">Website</a>
  · <a href="https://idlescreen.codeswhat.com/docs/getting-started">Documentation</a>
  · <a href="https://github.com/CodesWhat/idlescreen">GitHub</a>
</p>

<p align="center">
  <a href="https://github.com/CodesWhat/idlescreen/releases/latest"><img src="https://img.shields.io/github/v/release/CodesWhat/idlescreen" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-26-111111?logo=apple" alt="macOS 26">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/CodesWhat/idlescreen" alt="License"></a>
  <br>
  <a href="https://github.com/CodesWhat/idlescreen/actions/workflows/ci-verify.yml"><img src="https://github.com/CodesWhat/idlescreen/actions/workflows/ci-verify.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://securityscorecards.dev/viewer/?uri=github.com/CodesWhat/idlescreen"><img src="https://api.scorecard.dev/projects/github.com/CodesWhat/idlescreen/badge" alt="OpenSSF Scorecard"></a>
  <a href="https://www.bestpractices.dev/projects/18129"><img src="https://www.bestpractices.dev/projects/18129/badge" alt="OpenSSF Best Practices"></a>
  <a href="https://codecov.io/gh/CodesWhat/idlescreen"><img src="https://codecov.io/gh/CodesWhat/idlescreen/graph/badge.svg" alt="Coverage"></a>
  <br>
  <a href="https://github.com/CodesWhat/idlescreen/releases"><img src="https://img.shields.io/github/downloads/CodesWhat/idlescreen/total?logo=github&logoColor=white&label=downloads" alt="Release downloads"></a>
  <a href="https://github.com/sponsors/scttbnsn"><img src="https://img.shields.io/github/sponsors/scttbnsn?logo=githubsponsors&label=sponsor" alt="Sponsor CodesWhat"></a>
</p>

idlescreen is a signed and notarized macOS Tahoe screen saver with a native
companion Studio. The companion controls the look, the embedded extension
renders it, and a separately signed camera agent owns the complete camera
lifecycle.

[Download the latest release](https://github.com/CodesWhat/idlescreen/releases/latest)
for Apple silicon Macs running macOS 26 (Tahoe). macOS 27 is untested.

## Contents

- [Quick Start](#quick-start)
- [Not verified on a device](#not-verified-on-a-device)
- [Recent Updates](#recent-updates)
- [Screenshot](#screenshot)
- [Why idlescreen](#why-idlescreen)
- [Features](#features)
- [Supported Integrations](#supported-integrations)
- [Star History](#star-history)
- [Roadmap](#roadmap)
- [Built With](#built-with)
- [Community and Support](#community-and-support)

## Quick Start

Install the official Homebrew cask:

```sh
brew install --cask codeswhat/tap/idlescreen
```

Open IdleScreen and click **Finish Mac Setup** in the gallery. In **General**,
click **Finish Mac Setup** again to open the guided setup. Click
**Register IdleScreen**, then **Open Screen Saver settings** and select
IdleScreen in System Settings under Wallpaper and Screen Saver. Camera setup is optional.
Gatekeeper and System Integrity Protection stay enabled.

Upgrade with `brew upgrade --cask idlescreen`.

If you installed Claude or Codex hooks, open **Settings → Agent Overlays** and
click **Uninstall hooks** for each one before you remove IdleScreen. Homebrew
leaves them in place. Then run `brew uninstall --cask idlescreen`.

macOS lists the app, the screen saver and the camera agent as IdleScreen in
System Settings. The installed path is `/Applications/IdleScreen.app`. Earlier
Homebrew installs used `/Applications/idlescreen.app`; `brew upgrade` removes
that copy and installs the new one.

## Not verified on a device

Not verified on a device for 0.7.0:

- Sleep and wake.
- Reboot and login.
- Turning Background Items off and back on.
- Replacing the app with a newer copy while the old one is running.
- Granting and revoking camera permission.
- Camera contention with another app.
- Disconnecting and reconnecting the selected camera.
- Multiple screen saver views, displays, Spaces and users at once.
- Helper and extension crash recovery.
- A long soak run.
- Mixed-scale multi-display hot-plug beyond the maintainer's own setup.

These paths have automated or fixture coverage only. If one of them breaks for
you, please open an issue. Report security or privacy concerns through the
[security policy](SECURITY.md) using private reporting.

## Recent Updates

Choose a saver in the gallery to preview it, then use the button beside Looks
to apply it. Back keeps your draft. Displays, Agent Overlays and Diagnostics
live in Settings.

Choose a rectangular, square or shallow tank and try six aquarium scenes.
Manage Tank opens the editor for the shared layout and animals. Choose My
layout to see your own arrangement. If you enable agent overlays, a crab
represents Claude and a moon jelly represents Codex.

The aquarium is now a 3D planted tank on a table. The tank editor has four
built-in layouts and lets you add and remove animals, and the screen saver
restores your tank. The flat pixel tank is only the System Settings preview, the
quiet displays and the fallback when the 3D tank can't start. The screen saver
extension now carries the sandbox outgoing-connections entitlement because
WebKit's GPU process won't start without it. Nothing connects out: the
aquarium page loads from the app bundle and its Content-Security-Policy blocks
every connection.

See the [changelog](CHANGELOG.md) for the complete release notes.

## Screenshot

<p align="center">
  <img src="website/dist/assets/shots/warp-phosphor.webp" width="720" alt="Warp pattern in the Phosphor palette: green characters swirling into a spiral">
</p>

## Why idlescreen

Traditional screen savers often split preview, full-screen rendering, and
camera capture into unrelated paths. idlescreen uses one renderer and one
versioned configuration across the companion and saver. Camera capture belongs
to one authenticated helper with bounded leases and a fixed-size local mailbox,
so ownership and teardown remain inspectable.

## Features

- 20 procedural patterns, including Topograph and the 16-colour Scroller, plus the 3D planted-tank Aquarium, Pixel Materials and live camera
- Pixel Materials sand and water simulations with deterministic scene state
- Panorama, Per Display, and Focus Display multi-screen layouts
- Saved Looks and native controls for color, scale, contrast, motion, terrain,
  materials, camera choice, and mirroring
- Automatic camera fallback and recovery after permission or device changes
- Optional expiring Codex and Claude status overlays with no prompt,
  transcript, command, or response ingestion
- Apple silicon build (M1 or later) for macOS 26 (Tahoe). macOS 27 has not been tested yet. Reports are welcome as [GitHub issues](https://github.com/CodesWhat/idlescreen/issues).

Camera frames stay inside the local App Group mailbox. They are not sent over
the network, written to logs, or retained as test evidence. The mailbox is one
fixed-size file (`camera-frames-v1.mailbox`, about 25 MB, mode 0600) holding at
most the three newest frames. Capture stops after the last valid consumer lease
ends, and the agent then zeroes the header and every slot. The emptied file
stays in the container and is reused on the next start.

## Supported Integrations

| Integration | Behavior |
| --- | --- |
| Homebrew | Cask from `codeswhat/tap` installing the signed, notarized DMG |
| Codex | Optional local lifecycle status through bundled `idlescreenctl` |
| Claude | Optional local lifecycle status through bundled `idlescreenctl` |
| macOS ScreenSaverEngine | Embedded modern screen-saver extension |

## Star History

<a href="https://www.star-history.com/#CodesWhat/idlescreen&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=codeswhat/idlescreen&type=date&legend=top-left&theme=dark">
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=codeswhat/idlescreen&type=date&legend=top-left">
    <img alt="Star history chart for CodesWhat/idlescreen" src="https://api.star-history.com/chart?repos=codeswhat/idlescreen&type=date&legend=top-left">
  </picture>
</a>

## Roadmap

The [roadmap](https://github.com/CodesWhat/idlescreen/blob/dev/v0.1/docs/ROADMAP.md)
tracks upcoming changes and compatibility work. The
[project status](https://github.com/CodesWhat/idlescreen/blob/dev/v0.1/docs/PROJECT_STATUS.md)
records releases and verification results. Both links follow the development
branch so they include updates made after a release.

## Built With

- Swift 6, SwiftUI, and AppKit
- Metal and Metal compute shaders
- ScreenSaver, ServiceManagement, AVFoundation, and XPC
- XcodeGen 2.46.0

The [architecture guide](docs/ARCHITECTURE.md) describes product boundaries,
camera leases, shared state, display planning, and release security.

## Community and Support

Use [GitHub Issues](https://github.com/CodesWhat/idlescreen/issues) for durable
bug reports and concrete feature requests, [GitHub Discussions](https://github.com/CodesWhat/idlescreen/discussions)
for open-ended questions and ideas, and the [CodesWhat Discord](https://discord.gg/mWHCPJRzSx)
for chat. Report vulnerabilities privately through the
[security policy](SECURITY.md), never through a public issue.

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before
changing product topology, camera lifecycle, signing, or release tooling.

Project governance is in [GOVERNANCE.md](GOVERNANCE.md), and the threat model
and security design are in the [security assurance case](docs/SECURITY_ASSURANCE.md).

## CodesWhat Ecosystem

- [dilated](https://dilated.app) keeps your Mac awake from the menu bar.
- [mouthtype](https://mouthtype.app) is local dictation for Mac.
- [drydock](https://github.com/CodesWhat/drydock) manages containerized app
  updates.
- [sockguard](https://github.com/CodesWhat/sockguard) protects Docker sockets.
- [portwing](https://github.com/CodesWhat/portwing) exposes local services
  through secure tunnels.

[CodesWhat](https://codeswhat.com): small, sharp tools from one developer and
a lot of agents.

idlescreen is available under the [MIT License](LICENSE). Third-party notices
are recorded in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
