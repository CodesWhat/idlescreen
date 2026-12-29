# IdleScreen roadmap

Last updated: December 20, 2026

IdleScreen is a released macOS screen saver. The companion app, modern
screen-saver extension, Metal renderer, camera agent, multi-display planner,
Pixel Materials, Saved Looks, and optional local agent signals are implemented.
This roadmap tracks the current release and the compatibility work that remains
useful after it ships.

## Next release

Merged on the development branch and not released yet. The
[changelog](../CHANGELOG.md#unreleased) has the full list.

- Settings says when a change couldn't be saved, and undoes it. When the screen saver can't be started, set up or repaired, the app says so and links to Diagnostics.
- Choose a camera from the sample preview without turning one on.
- `idlescreenctl` has `--help` and explains failures in one line, and Claude and Codex hooks installed from now on do nothing if IdleScreen is deleted.
- Settings no longer offers Off-world. A saved Off-world setting shows as Drain.
- Dim at night darkens the screen saver during a daily window. It darkens the picture and doesn't change the display's brightness.
- Choose which patterns Auto Cycle steps through. All of them are on unless you turn some off.
- Show clock draws the time over the scene in the screen saver, and moves it every minute. It's off by default.

## v0.7.0

Build 73 shipped on December 20, 2026. See the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.7.0)
and its [verification record](PROJECT_STATUS.md#current-release-exit).

- Browse screen savers in a gallery, preview a draft and apply it explicitly.
- Move display settings, agent overlays and diagnostics into Settings.
- Preview Camera with a sample, choose a treatment and set a fallback.
- Set a room, shape, framing and scene per display group. Show Claude and Codex as tank residents.
- Follow a shrimp, switch tank views and manage the shared aquarium.

See the README's [device coverage](../README.md#not-verified-on-a-device)
for checks that still need physical hardware.

## v0.6.3

Build 72 shipped on December 16, 2026. See the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.6.3). The
[changelog](../CHANGELOG.md) has the user-facing detail.

- Return early on a nil address in a few buffer copies, and return nil from the
  app's executable-path lookup for a non-UTF-8 path.
- Remove force unwraps and fix every SwiftLint finding, so the baseline is empty.
- Gate `build-and-test` on the UI smoke tests, lint the pushed commits in the
  pre-push hook, and drop mutation testing and scheduled fuzzing.

## v0.6.2

Build 71 shipped on December 14, 2026. See the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.6.2). The
[changelog](../CHANGELOG.md) has the user-facing detail.

- Trim a Saved Look name after the 64-character cut as well as before it, so
  the stored name no longer changes on the next load.
- Add libFuzzer harnesses for the Core decoders, run manually, and an XCUITest
  smoke suite for the companion app.
- Add a strict SwiftLint gate with a baseline, a bit-for-bit repeatable-build
  check, a governance document and a security assurance case.

## v0.6.1

Build 70 shipped on December 6, 2026. See the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.6.1). The
[changelog](../CHANGELOG.md) has the user-facing detail.

- Hold the 3D tank still under Reduce Motion in the Scene tab preview and the
  Aquarium tab editor, and add an Aquarium page to the docs site.
- Make release verification replay the same in any shell locale, with the
  inventory order recorded in new manifests and older manifests replayed under
  their original order.
- Fix fractional cell drift in the Scroller, and make the CI aggregate check
  reject abandoned jobs.

## v0.6.0

Build 69 shipped on December 3, 2026. See the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.6.0). The
[changelog](../CHANGELOG.md) has the user-facing detail.

- Make the 3D planted tank on a table the aquarium everywhere, with four
  built-in layouts and add and remove animals. The flat pixel tank stays as the
  System Settings preview, the quiet display and the fallback.
- Carry the sandbox network client entitlement the 3D tank's WebKit needs
  through the release pipeline, and hold the tank still on Reduce Motion.
- Notarize with the App Store Connect API key by default, run release
  attestation with harden-runner in block mode, and scope the pre-push Debug
  build to commits that touch app sources.

## v0.5.0

Status: released as `0.5.0` build 68 on November 29, 2026, the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.5.0).

- Add the Scroller pattern, a demoscene-style text scroller in the 16 standard
  VGA colours.
- Add native stock editing, tank controls and premium equipment to the
  aquarium.
- Fix tank export after a feed pellet settles on the gravel, and rest lifted
  aquarium grazing stops on the surface.
- Reject a stale first camera mailbox read, take one locked health retention
  inspection, and clamp saved quiet hours on load.
- Attest provenance and an SBOM for each published release with
  `release-attest.yml`, add a credential-free reproducibility check from a tag,
  fall back to an App Store Connect API key for notarization, and gate
  promotions on code-scanning alerts for the PR merge ref.
- Enforce an 80% line-coverage floor in CI.
- State that macOS 27 is untested.

## v0.4.0

Status: released as `0.4.0` build 67 on November 21, 2026, the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.4.0).

- Add the Aquarium pattern, a planted pixel-art tank with shrimp, fish and
  crabs, with native tank editing and saved layouts.
- Support Apple silicon Macs only.

## v0.3.0

Status: released as `0.3.0` build 66 on November 5, 2026.
The signed tag identifies `c7095365badf5cfbc3e3b6a05f777110bde517b2`.
The DMG, immutable candidate manifest and SPDX SBOM are published in the
[GitHub release](https://github.com/CodesWhat/idlescreen/releases/tag/v0.3.0);
the manifest-derived cask landed in CodesWhat/homebrew-tap#30.

- Frame the saver on a horizon with a Cobalt default palette, a sprite lattice,
  Departure Mono glyphs, per-seed variation, aspect handling and a crossfade.
- Add a Topograph scene, agent status sprites in the saver and the Agents
  preview, and a one-signal-per-agent feed that drives them.
- Add real saver thumbnails and a plain status pill to Studio, and bring Studio
  into the shared design language.
- Add a docs site (Fumadocs) next to the marketing website.
- Run every offline release fixture from CI and `scripts/verify.sh`.

## v0.2.0

Status: released as `0.2.0` build 65 on November 3, 2026.

- Add a CRT menu bar icon with setup, attention, camera preview, running and
  idle states, and pin a frame under Reduce Motion.
- Add a first-run setup flow: register the saver, choose it in Screen Saver
  settings, then optionally set up a camera.
- Rebuild the Displays, Integrations and System settings pages on a shared
  design language that follows the system appearance and Increase Contrast.
- Show "IdleScreen" as the app, saver and camera agent name in macOS. The
  installed path is now `/Applications/IdleScreen.app`.
- Keep the companion in the menu bar and drop its Dock tile when the main
  window closes.
- Give the app icon a phosphor background so the CRT chassis reads at Dock size.
- Fix the Codecov upload, run syntax checks per file, let the CI contract accept
  Renovate action pin bumps, and slim the pre-push hook down to
  `scripts/verify.sh` with a stall and zero-test guard on the scheme runner.
- Stage the generated SBOM through a temporary file so an interrupted run
  cannot strand a partial `.spdx.json`.
- Scope the renderer zero-drop budget to the named benchmark host, matching the
  camera duplicate-copy benchmark.
- Bind the candidate verifier and SBOM generator to one descriptor-held
  immutable snapshot, closing the X48 TOCTOU finding from the v0.1.2 promotion
  review.
- Add a consent-gated attended runner that consumes short-lived
  signed-candidate plans, bounds camera lifecycle soaks, and records
  process-scoped energy samples.

The physical lifecycle matrix does not gate this release. The README lists what
was not verified on a device instead.

## Completed product foundation

- One native companion containing the extension, renderer framework, camera
  agent, and local integration command
- 20 procedural patterns (including Topograph and Scroller) plus live camera glyph rendering
- Panorama, Per Display, and Focus Display scene planning
- Deterministic Pixel Materials sand and water scenes
- Saved Looks, camera selection, mirroring, and native Studio controls
- Expiring privacy-minimal Codex and Claude lifecycle signals
- Developer ID signing, notarization, Gatekeeper, mounted-byte verification,
  and generated Homebrew distribution

## Compatibility and product follow-up

These are not required to withhold a release from existing users, but remain
useful coverage and product work:

- Run the physical lifecycle matrix (sleep/wake, reboot, Background Items,
  app replacement, camera permission, contention and device changes, multiple
  views, displays, Spaces and users, crash recovery, soak) on a device and move
  each row out of the README's not-verified list.
- Repeat the full mixed-scale multi-display, hot-plug, Spaces, and sleep/wake
  matrix on additional physical Mac configurations.
- Smoke-test macOS 27 on Apple silicon hardware. It is untested today.
- Consider the optional custom-pet importer only with explicit user-owned art
  and provenance-safe inputs.
- Consider a local MCP surface only if it remains content-minimal and does not
  duplicate the bundled command integration.

Detailed local execution evidence and consent-gated physical procedures stay
under the git-ignored `.planning/` tree.
