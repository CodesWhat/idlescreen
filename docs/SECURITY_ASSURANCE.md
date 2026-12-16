# Security assurance case

This document argues that idlescreen meets its security requirements, and says
where it doesn't. Each claim points at the code, test or document behind it. To
report a vulnerability, see [SECURITY.md](../SECURITY.md).

## What it protects

idlescreen is a single-user local desktop app. It runs as the logged-in user on
one Mac and has no server component.

| Asset | Why it matters |
| --- | --- |
| Camera frames | Private. They must not leave the machine or end up in logs. |
| Agent signal content | Codex and Claude hook data can hold prompts and code. Only a reduced, provider-neutral status leaves the hook. |
| The user's Mac and session | The app registers a background agent and a screen saver. It must not widen what the user already allows. |
| Release integrity | Someone installing the DMG or the Homebrew cask must get the bytes the maintainer built and notarized. |

Security requirements that follow:

1. The camera opens only after explicit consent, only in one process, and
   frames stay local.
2. No process listens on the network.
3. Any process that talks to the camera agent proves who it is.
4. Input from other processes and from disk is bounded and validated before
   use. The one gap: `configuration.json` is read whole, with no size cap,
   before it's decoded.
5. Released binaries are signed, hardened, notarized and verifiable.

## Threat model

Attackers that matter:

- Another process running as the same user that tries to talk to the camera
  agent, read camera frames, or plant files (including symlinks) in the shared
  App Group container.
- Malformed or oversized input: hook payloads, saved configuration, tank
  checkpoints, shared snapshots.
- Someone tampering with a download in transit or on a mirror.
- Content in the aquarium web view that tries to reach the network.

Out of scope:

- An attacker with root, or one who already controls the user's account. They
  can read the camera and the user's files without idlescreen.
- Physical access to an unlocked Mac.
- A compromised macOS, Xcode, or Apple framework.
- Remote and multi-user attackers. The app has no network listener and no
  remote surface.

## Trust boundaries

| Boundary | What crosses it | Control |
| --- | --- | --- |
| Companion app to camera agent (XPC) | Lease requests, device list, diagnostics | The client sets a code-signing requirement on the connection (Team ID and bundle identifier), and the agent applies a reciprocal listener requirement with live-code validation. Caller identity is never taken from the request body. See [CameraAgentXPCClient.swift](../Sources/IdleScreenCamera/CameraAgentXPCClient.swift) and [CameraXPCProtocol.swift](../Sources/IdleScreenCamera/CameraXPCProtocol.swift). |
| Camera agent to saver and app (App Group mailbox) | Camera frames | A fixed-size, generation-fenced mailbox. Raw frames don't go through XPC. Mailbox files are mode `0600`, which keeps other users out but doesn't stop a process running as the same user. On macOS 15 and later (the deployment target), the system also prompts before an app outside the App Group reads the container, and the user can allow it. Mailbox files are validated without following symlinks ([CameraFrameMailboxWriter.swift](../Sources/IdleScreenCameraAgent/CameraFrameMailboxWriter.swift), [CameraFrameSource.swift](../Sources/IdleScreenCamera/CameraFrameSource.swift)). |
| Screen saver to camera demand | A request for frames | The saver may ask only after the checked-in activation decision and shipping policy accept the observed host surface. |
| Agent hooks to `idlescreenctl` | JSON on standard input | Payload capped at 65,536 bytes, reduced to an `AgentSignal`, written as an atomic private snapshot with a TTL ([HookAdapter.swift](../Sources/IdleScreenAgent/HookAdapter.swift), [AgentSignalStore.swift](../Sources/IdleScreenCore/AgentSignalStore.swift)). No network listener. |
| Aquarium web view in the saver | HTML and JavaScript loaded from the app bundle | Content-Security-Policy `default-src 'none'; script-src 'self'; connect-src 'none'` in [index.html](../Sources/IdleScreenRenderer/Resources/AquariumRuntime/index.html). |
| Distribution | The DMG, manifest, SBOM and Homebrew cask | Developer ID signature, notarization and stapling, GitHub build provenance attestations, and a manifest replay that checks every nested signature and entitlement. |

## Secure design principles

**Least privilege.** The camera entitlement is on the companion and the camera
agent, and only the agent links AVFoundation
([ARCHITECTURE.md](ARCHITECTURE.md), "Security invariants"). The screen saver
extension has no camera entitlement. The camera agent, the screen saver and the
control tool run in the App Sandbox
([agent](../Sources/IdleScreenCameraAgent/IdleScreenCameraAgent.entitlements),
[saver](../Products/IdleScreenScreenSaver/IdleScreenScreenSaver.entitlements),
[control tool](../Products/IdleScreenAgentExecutable/idlescreenctl.entitlements)).

**Hardened runtime, no debuggable release builds.** The shipping targets set
`ENABLE_HARDENED_RUNTIME: YES` in [project.yml](../project.yml). Release builds
reject `get-task-allow` and require hardened runtime.

**Notarization and verifiable releases.** The release builder signs nested code
from the inside out, notarizes, staples, and never signs after notarization.
The verifier replays signatures, CodeDirectory hashes, entitlements, profiles
and the mounted DMG ([BUILDING.md](BUILDING.md)). Attestations cover the DMG,
the manifest and the SBOM
([release-attest.yml](../.github/workflows/release-attest.yml)). Release tags
are signed and protected by a ruleset.

**Input validation and bounds.** Wire limits are named constants in
`IdleScreenCameraWire` (frame size, FPS, lease count, string lengths). Hook
payloads are capped. Legacy configuration values are clamped when they migrate
in [Configuration.swift](../Sources/IdleScreenCore/Configuration.swift). The
modern `appearance.glyphScale` and `contrast` decode without clamping.

**Fall back, don't fail open.** A stale or missing camera frame makes the
renderer use a procedural source. Capture stops when the last lease expires or
its connection closes.

**No private content in diagnostics.** No camera pixels or private agent
content enter diagnostics or retained evidence. The signal schema has no field
for prompt text, transcripts, commands or tool payloads. It does have a free-text
`message`. The hook adapter always sets it to `nil`, but a manual
`idlescreenctl` status call can fill it.

## Countering common weaknesses

| Weakness | Counter | Evidence |
| --- | --- | --- |
| Spoofed XPC peer | Live Team ID and signing identifier check on the connection | `CameraAgentXPCClientTests`, `CameraAgentXPCListenerTests` |
| Symlink and path attacks in the shared container | Validation without following symlinks, private creation, atomic publish | `CameraFrameMailboxWriterTests`, `CameraFrameAtomicLoaderTests`, `AgentSignalInboxTests` |
| Oversized or malformed input | Byte and count limits, schema versions, secure coding on XPC types | `CameraXPCProtocolTests`, `HookAdapterTests`, `CameraFrameContractTests` |
| Stale frame shown as live | Generation fencing | `CameraAgentStateMachineTests`, `CameraFrameSourceTests` |
| Malformed saved tank state | Property-based tests on the checkpoint codec | [tank-checkpoint.property.test.js](../website/tests/tank-checkpoint.property.test.js) (fast-check) |
| Data races | Swift 6 with `SWIFT_STRICT_CONCURRENCY: complete` in [project.yml](../project.yml), Swift warnings treated as errors in CI | `build-and-test` check |
| Common code weaknesses | CodeQL on pull requests, pushes and a weekly schedule. Pull requests into and pushes to `dev/*` skip the Swift scan and reuse a base analysis. On `main` it runs when Swift-related files change, and the weekly schedule always runs it. Other languages still scan on every pull request. | [security-codeql.yml](../.github/workflows/security-codeql.yml) |
| Secrets in the repository | gitleaks as a required check | branch rulesets |
| Unsafe CI and dependencies | zizmor, actionlint, dependency-review and Scorecard | [workflows](../.github/workflows) |
| Web content reaching the network | `connect-src 'none'` CSP and no networking code in the saver | CSP in `index.html` (no automated test asserts it today) |

The Swift suites live under [Tests](../Tests) and run in CI. The required
`build-and-test` check fails if any of them fail.

## Known residual risks

- **The saver has an outgoing-connections entitlement.** The screen saver
  extension carries `com.apple.security.network.client` because WebKit's GPU
  process won't start without it. Only the page CSP and the absence of
  networking code stop a connection. A bug that bypassed the CSP in the bundled
  three.js page would be the route.
- **Library validation is off in the saver.** The extension sets
  `com.apple.security.cs.disable-library-validation` and uses sandbox
  mach-lookup exceptions for rendering services, both needed to host inside
  ScreenSaverEngine.
- **The companion app isn't sandboxed.** Its entitlements are the camera and
  the App Group. The camera work happens in the sandboxed agent.
- **Private Apple declarations.** The saver uses private screen-saver extension
  declarations (`Products/IdleScreenScreenSaver/Private`). A macOS update can
  break them. That's a compatibility risk, not a vulnerability by itself.
- **Vendored three.js.** The aquarium bundles three.js r160
  ([THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)). No update bot tracks
  it, so a new advisory needs a manual bump.
- **Signing happens on one workstation.** The Developer ID signature and
  notarization run on the lead maintainer's Mac, not in Actions. The
  attestations bind each release after v0.4.0 to its workflow run, and
  [GOVERNANCE.md](../GOVERNANCE.md) covers access continuity.
- **Builds aren't verified bit-for-bit.**
  `scripts/check-release-reproducibility.sh` compares source and project
  digests and reports binaries as not comparable.
- **Limited fuzzing.** Property tests cover the tank checkpoint codec. The
  `Fuzz/` libFuzzer harnesses cover the Core decoders, but they run only when
  someone starts the `Fuzz` workflow or `scripts/run-fuzz.sh` by hand. CI
  doesn't fuzz on a schedule or on pull requests, and doesn't run sanitizers.
  There is no mutation testing.
- **Some physical paths are untested on a device.** The README lists them under
  "Not verified on a device".

Fixes for these go on the [roadmap](ROADMAP.md).
