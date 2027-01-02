# Changelog

All notable changes to idlescreen are documented here. The project follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- The keyboard game has 254 first-letter pictures. Free Play starts with familiar examples and adds more as children recognize each letter. Choose First sounds in Settings → General to practice hearing the start of a word. Settings suggests the next level after repeated correct answers without help. Missing one letter or quantity keeps the others intact. Levels never switch automatically.
- Settings → Displays has Show clock, off by default, which draws the time over the scene in the screen saver and moves it every minute.
- Settings → Displays has Dim at night, off by default, which darkens the whole screen saver during a daily window. It darkens the picture and doesn't change the display's brightness.
- Auto Cycle lets you choose which patterns it steps through. All of them are on unless you turn some off, and the choice is saved with the look.

### Removed

- Settings → Displays no longer offers Off-world, which did the same thing as Drain. A saved Off-world setting shows as Drain.
- The source no longer includes the fuzzing harnesses, their workflow or their scripts. The unit tests stay.

### Changed

- Updated 20 keyboard game pictures. The apple is red with a green leaf, the knee has a pointer, and zero has the same diagonal stroke as the keyboard key.
- The website and docs footers now say what their PostHog analytics records and how daily visitors are counted.
- The screen saver's Auto Cycle now starts at a different pattern depending on the time of day, and all displays agree on it.
- The Scroller clock now follows the Mac's 12- or 24-hour setting.

### Fixed

- The docs no longer say the System Settings preview shows the flat tank. On macOS 26 it shows the 3D tank.
- A change that can't be saved is now undone, and Settings says it couldn't be saved or that your saved settings couldn't be read. A saved look that can't be renamed or deleted says so too.
- When the screen saver can't be started, set up or repaired, the gallery and the menu bar menu say so and link to Diagnostics, which keeps showing the reason. The menu's repair item now reads Repair IdleScreen, as Diagnostics does.
- A status check that finishes without an answer now reads "Couldn't check" instead of checking forever.
- Finishing setup now opens the screen saver gallery.
- Errors from agent hooks and the tank now say what to do next, and tank text is easier to read.
- `idlescreenctl` now has `--help` and prints one line explaining any failure.
- The screen saver options sheet now stays open and says so when it can't open IdleScreen.
- Choose a camera from the sample preview. Studio lists your cameras without turning one on.
- Agent characters are now the same size across side by side displays of different heights.
- Coming back from Camera Privacy with Settings open no longer cuts the camera helper's restart short.
- Studio's list of Auto Cycle patterns no longer includes Pixel Materials, which Auto Cycle skips.
- The `idlescreenctl` examples in the docs now include the `--app-group` option every command needs.
- The docs and website fit 320px phones, docs search leaves out the changelog, missing pages have a 404 page and the build guide includes SwiftLint.
- The menu bar menu no longer shows two divider lines above Quit when setup is finished.
- First-run setup no longer gets stuck on "Checking camera…". The camera step offers Allow camera, or says when Login Items or Diagnostics is needed.
- The screen saver no longer shows an "IdleScreen / modern extension" label on your displays.
- A preview that can't start is readable in light mode and says what to do.
- Settings and the gallery no longer say setup is unfinished while the check is running or after it fails, and Finish Mac Setup in the gallery opens setup directly.
- A saved tank that can't be read or is too big now offers Show in Finder and says how to start a new one.
- The menu bar menu offers Choose IdleScreen in Settings when another screen saver is selected.
- VoiceOver now names the animal on the tank's buttons, and the camera card says Open Diagnostics.
- Setup now keeps showing why registering or opening Screen Saver Settings failed after you switch back to the app.
- Clicking Register or Repair while IdleScreen is already registering or starting no longer runs it twice.
- Claude and Codex hooks installed from now on do nothing, instead of failing on every event, if IdleScreen is deleted. Hooks you already have need Uninstall hooks, then Install hooks.
- Inspect Cells in Studio now matches the scene under it, including the horizon and accent color, and turns off with its button.

## [0.7.0] - 2026-12-20

### Added

- Choose a room, tank shape, framing and scene for the main display or other displays. Switch back to My layout to see the tank you built.
- When agent overlays are enabled, Claude appears as a crab and Codex as a moon jelly. They move quietly between tasks.

### Changed

- Choose a screen saver in the gallery. Preview and save drafts before applying them. Find Displays, Agent Overlays and Diagnostics in Settings.
- Try Camera on a sample before starting Live Preview. Choose Classic, Contour, Relief or Negative and a fallback saver.
- Switch aquarium views, follow individual shrimp and manage the shared tank. Fish coast through turns and glass grazers pivot more slowly.
- Preview the updated agent characters in Settings. New setups hide message text by default.

### Fixed

- After an interrupted save, Studio recovers the matching gallery library before a Settings change can replace its revision.
- Studio opens the aquarium preview with the selected view and hides agent residents during quiet hours without reopening the preview.

## [0.6.3] - 2026-12-16

### Changed

- Mutation testing and scheduled fuzzing are gone. The Muter setup and the
  `Mutation Testing` workflow are removed, and the `Fuzz` workflow now runs only
  on demand. The `Fuzz/` harnesses and `scripts/run-fuzz.sh` stay for manual runs.
- The UI smoke tests now run as the `ui-smoke` job inside `ci-verify.yml`, so
  the required `build-and-test` check covers them on every pull request. The
  standalone UI Smoke workflow is manual-only.
- The pre-push swift-format and SwiftLint checks now lint the commits being
  pushed, as pushed, instead of HEAD. `git push origin other-branch` from a
  checkout on a different branch used to lint the wrong code and skip the
  pushed branch.
- Tests now pin the SHA-256 hex digit boundaries and the scene library
  partition, killing mutation survivors found earlier.
- Core tests now kill the remaining mutation survivors in agent signals, health
  and display topology.
- Force unwraps are gone from the sources and tests, and the SwiftLint baseline
  no longer carries any `force_unwrapping` entries.
- The remaining SwiftLint findings are fixed and `.swiftlint-baseline.json` is
  empty, so every SwiftLint finding now fails the gate.

### Fixed

- A few buffer copies now return early on a nil address instead of crashing.
- The app's executable-path lookup returns nil for a path that isn't valid
  UTF-8, instead of a path with the bad bytes replaced.

## [0.6.2] - 2026-12-14

### Added

- Add [GOVERNANCE.md](https://github.com/CodesWhat/idlescreen/blob/main/GOVERNANCE.md), which describes the lead-maintainer
  model, how decisions, review and releases work, and the project's roles, and
  a [security assurance case](https://github.com/CodesWhat/idlescreen/blob/main/docs/SECURITY_ASSURANCE.md) covering the threat
  model, trust boundaries, design principles and known residual risks.
- Add mutation testing for `IdleScreenCore` with Muter 17. `muter.conf.yml` runs
  the `IdleScreenCore` scheme per mutant, and a weekly `Mutation Testing`
  workflow mutates all of Core in eight shards, then posts the combined score and
  the surviving mutants per file to the run summary. The score is advisory.
- Fuzz the `IdleScreenCore` decoders with libFuzzer. A new `Fuzz/` package builds
  one harness per decoder (shared configuration and its legacy import, agent
  signals and inbox, agent integration, camera, creative settings, Saved Looks,
  Pixel Materials, display topology and health reports) against the real Core
  sources. `scripts/run-fuzz.sh` runs them, and a nightly `Fuzz` workflow does
  the same with a pinned swift.org toolchain.
- Add `scripts/check-build-repeatable.sh`, which builds the unsigned Release
  app twice from a clean export of one commit and compares the SHA-256 of every
  file in the two `IdleScreen.app` bundles. It exits non-zero on any difference
  and needs no signing credentials. Every file matches except `Assets.car`,
  where actool embeds a timestamp and random AppIcon rendition names; the
  script reports that as `ACTOOL-ONLY`. See `docs/BUILDING.md`.
- Add a UI smoke test suite for the companion app. It launches the app under
  XCUITest with isolated preferences, then checks the main window and each
  top-level section. It runs in CI only, in the new UI Smoke workflow.
- Add SwiftLint 0.65.1 as a strict lint gate. `.swiftlint.yml` keeps the default
  correctness rules and a few opt-ins, leaves layout to swift-format, and
  `.swiftlint-baseline.json` records existing findings so only new ones fail.
  `scripts/check-swiftlint.sh` runs in the pre-commit and pre-push hooks and in
  CI, and the release is installed with a sha256 check by
  `scripts/install-swiftlint.sh`.

### Changed

- Add property-based tests (fast-check) for the aquarium tank checkpoint codec. They
  check that valid checkpoints round-trip unchanged and that malformed input
  either loads or fails with the codec's own errors, never an uncaught one.
  They run with the website unit tests.

### Fixed

- A Saved Look name cut at the 64-character cap could end in a space, which the
  next load trimmed, so the stored name changed. The name is now trimmed after
  the cut as well as before it.
- A manual `Fuzz` run with a large `seconds` input could run into the 60 minute
  job timeout and be killed with no output. The workflow now rejects anything
  that is not a whole number from 1 to 240 before it builds, and a blank input
  uses 120.

## [0.6.1] - 2026-12-06

### Added

- Add an Aquarium page to the docs site. It covers the four layouts, adding and
  removing animals, where the flat pixel tank still appears, Reduce Motion, and
  the saver's network-client entitlement. The Aquarium detail moved there from
  the Scene and looks page.

### Changed

- With Reduce Motion on, the 3D tank holds one still frame in the screen saver,
  the Scene tab preview and the Aquarium tab editor, and animates again as soon
  as you turn the setting off. The Scene tab preview used to fall back to the
  flat Metal frame under Reduce Motion.

### Fixed

- Release verification replays the same in any shell locale. The C3 archive
  inventory and the R1 distribution tree inventory were hashed in `find -s`
  order, which follows the caller's collation, so the same v0.6.0 archive gave
  a different `archive_tree_sha256` under `LC_ALL=C.UTF-8` than under
  `en_US.UTF-8`. Inventories are now bytewise, and new C3 and R1 manifests
  record `archive_inventory_order=bytewise-v1` and `tree_inventory_order=bytewise-v1`.
  Manifests from v0.4.0 through v0.6.0 have no such field and replay under
  `en_US.UTF-8` collation, set explicitly, so they still match from any shell.
  The C4 gate tree inventories, the SBOM symlink scan and the C3 profile
  lookup use bytewise order too, so a C4 binding prepared before this change
  needs to be prepared again.
- The Scroller's cells are now a whole number of device pixels at any screen
  width and backing scale. Before, the grid was stretched to fill the display,
  so a cell could be a fraction of a pixel off and letter spacing drifted by up
  to 0.5% across the screen. Cell size stays within one pixel of what it was.
  The cell size and sprite halo follow the same whole-pixel cells, and rows use
  the drawable's own height scale. The cell size applies to the grid; the
  centred Reduce Motion text can sit up to half a cell off true centre.

## [0.6.0] - 2026-12-03

### Changed

- The aquarium is now the 3D planted tank on a table. The Aquarium tab has four
  built-in layouts and lets you add and remove animals. The flat pixel tank is
  only the System Settings preview, the Subdued quiet display and the fallback when the
  3D tank can't start.
- The Scene tab previews the 3D tank when the Aquarium scene is selected.
- The saver holds the 3D tank still when Reduce Motion is on, as the pixel
  tank did in 0.5.0.
- The screen saver extension now carries the sandbox outgoing-connections
  entitlement (`com.apple.security.network.client`). WebKit's GPU process won't
  start in the sandbox without it, and the 3D aquarium needs WebKit. Nothing
  connects out: the aquarium page loads from the app bundle and its
  Content-Security-Policy is `default-src 'none'` with `connect-src 'none'`.
- The iwagumi layout is stones only, with no driftwood.
- The saver shows the 3D tank when the Camera scene has no camera frame and
  falls back to the aquarium. Before, that fallback drew the pixel tank.
- `release-attest.yml` runs harden-runner in block mode with an egress allowlist
  for GitHub and Sigstore, instead of audit mode.
- The release builder uses the App Store Connect API key by default when it's
  configured, and falls back to the notarytool Keychain profile only when it
  isn't.
- The pre-push Debug build runs when the pushed commits touch or delete
  files in `Sources`, `Products`, `Support` or `Tests`, `project.yml` or the
  Xcode project. It also runs when no base branch is found or the merge-base
  or diff lookup fails. CI still builds every PR that changes them.

### Removed

- The old pixel tank editor is gone, along with its decorations, world size,
  substrate and lighting pickers, saved tank layouts, the aquarium window and
  the desktop aquarium. Saved pixel tanks aren't carried over, since their
  species don't exist in the 3D tank. The files stay on disk untouched and
  nothing reads them.

## [0.5.0] - 2026-11-29

### Added

- Add the Scroller pattern, a demoscene-style text scroller in the 16 standard VGA
  colours. It scrolls the time of day, or your own text, right to left on a sine
  wave with a rotating per-letter palette, and Reduce Motion holds it still and
  centred. The Studio Text field takes A-Z, 0-9, space and `: . ! -`, up to 32
  characters, and an empty field shows the time. Across several displays every
  display draws its slice of one shared scene, and Framing doesn't apply to it.
- Add GitHub provenance and SBOM attestations for the DMG, the candidate
  manifest and the SPDX SBOM of each release published from now on, through
  `release-attest.yml`. v0.4.0 predates it and has none.
- Add `scripts/check-release-reproducibility.sh <tag>`, which needs no signing
  credentials and checks a tag's source, project files and bundle version
  against the published candidate manifest. v0.4.0 matches on all six
  comparable fields.
- Add `scripts/check-promotion-codeql.sh <pr-number>`, which checks a promotion
  PR's merge ref for open code-scanning alerts that are high or critical (or
  error severity when an alert has no security severity), after confirming
  every CodeQL category has a completed analysis of the current merge commit
  and that the merge commit didn't move during the check.
- Add a fixed 80% line-coverage floor to CI (`scripts/check_coverage_floor.py`
  and `codecov.yml`), and tests that bring line coverage above it.
- Add native stock editing for the aquarium: add supported adults and remove
  living animals through staged, validated edits, with undo and a live animal
  inspector, plus new tank controls and premium equipment.
- Add the Maintainability badge and enable shellcheck, zizmor and osv-scanner
  in Qlty.

### Changed

- CI skips the macOS build and the website browser checks on pull requests that
  only touch docs, Markdown or the other half of the repo, and records a tree
  receipt on pushes so an identical-tree promotion PR can reuse the result. The
  layout, accessibility-label, coverage-floor, reproducibility and promotion
  CodeQL script checks now run in an always-on Linux job, so docs-only pull
  requests still get them.
- State that macOS 26 (Tahoe) is supported and macOS 27 is untested.
- The release builder falls back to an App Store Connect API key when the
  notarytool Keychain profile is missing.
- CI installs XcodeGen 2.46.0 from a checksum-pinned release instead of
  Homebrew, and the shared CodesWhat workflows are pinned to a newer commit.
- Split the Pixel Materials terrain generation and sand movement code, with
  characterization tests that pin the output.

### Fixed

- The agent hook helper no longer gets killed at launch. The Developer ID build
  of `idlescreenctl` carried entitlements that need a provisioning profile, which
  a bare binary can't hold, so macOS refused to run it and Codex and Claude hooks
  silently did nothing. The real tool now lives in a helper bundle with the
  profile, and `Contents/Helpers/idlescreenctl` is a small launcher, so hooks
  you already installed keep working.
  The product verifier launch-tests only that layout. Apple Development Release
  builds still ship the bare entitled tool, which macOS kills, so they aren't
  launch-tested and remain unlaunchable.
- Exporting an aquarium tank no longer fails after a feed pellet has settled
  on the gravel.
- Aquarium animals grazing at a lifted stop rest on the surface instead of
  hovering, and the frame cache drops an oversized donated raster so a
  narrower scene doesn't keep the wide capacity.
- A first camera mailbox read older than the frame age limit is rejected.
- Health report retention takes one locked inspection to classify and prune.
- Setup no longer skips the camera step and the all-set card on a Mac you
  finished by hand after a failed first refresh.
- A saved quiet-hours window outside the valid range is clamped when the agent
  configuration loads.
- Serialize the WebGL surface test suites and release leaked contexts, skip
  the WebGL suites and stress tests on runners without WebGL, fix flaky
  aquarium, camera and notary tests, and time the renderer budget in thread
  CPU time.

## [0.4.0] - 2026-11-21

### Added

- Add the Aquarium pattern, a planted pixel-art tank with shrimp, fish and crabs.
  You can edit the tank natively (plants, hardscape, equipment, specimens and
  saved layouts), run it on the desktop or in a window, and it honors reduced
  motion.

### Changed

- IdleScreen now supports Apple silicon Macs only.
- The desktop aquarium caps itself at 30 fps on battery and reuses unchanged
  layers between frames, so it costs less to run.
- Camera sampling reads frames in place instead of copying each one whole.

### Fixed

- Toggling Low Power Mode no longer crashes the app while the aquarium runs.
- A malformed or newer configuration.json is no longer overwritten by the first
  Studio edit.
- Hooks installed from an app that was later moved are now found and removed,
  and a symlinked `~/.claude/settings.json` or `~/.codex/hooks.json` is written
  through instead of being replaced.
- Clear all repairs an unreadable agent inbox, agent sprites come back after a
  failed inbox read, and a second permission request in the same Codex turn is
  no longer dropped.
- Health reports are capped instead of accumulating forever.
- Saved tanks reopen with their saved layout.
- Remove failed C8 plan output entries after poisoning so a retry can use the
  same path, while retaining inode ownership checks and refusal errors.
- Distinguish renderer failures from allowed GPU back-pressure in the
  three-renderer submission benchmark.
- Correct the shipped 0.3.0 roadmap, current app install paths and private
  security-reporting guidance.
- Correct the procedural pattern count to 19 (Topograph was missing), add the
  current release to the README, refresh the project status record, and document
  how the camera frame mailbox is stored and cleared.

## [0.3.0] - 2026-11-04

### Added

- Added a docs site at `idlescreen.codeswhat.com/docs` (Fumadocs) next to the
  marketing website, with browser checks in the required build-and-test job.

- Added a Topograph scene, agent status sprites in the saver and the Agents
  preview, and a one-signal-per-agent feed that drives them.
- Added real saver thumbnails and a plain status pill to Studio.
- Added `scripts/test-release-sbom-symlinks.sh`, and CI plus `scripts/verify.sh`
  now run every offline release fixture.

### Changed

- Gave the companion a large display-shaped preview with compact bottom controls,
  a visible scene library, and an inspector available through More.
- Added top navigation for Scene, Displays, Agents and Settings, consistent
  Instrument typography, and simpler settings rows.
- Remembered inspector visibility, the library tab and the selected display;
  added keyboard shortcuts for navigation, the library and the inspector.
- Let the app window resize freely while previews keep each display's proportions,
  and fitted oversized restored windows to the available screen.
- Replaced the flat pixel CRT logo with CRT Silver across the app and website.
- Made Topograph honor Full Bleed and Horizon framing, and made Full Bleed the
  default for new configurations.


- Added optional horizon framing, with Cobalt as the default palette, a sprite
  lattice, Departure Mono glyphs, per-seed variation, aspect handling, a
  crossfade and steadier pacing.
- Brought Studio into the shared design language, with VoiceOver names for its
  fields.
- Setup now fills the window in two columns, pages use wider columns, and
  registration errors are plain with a note on development builds.
- Installed the app at `/Applications/IdleScreen.app` instead of
  `/Applications/idlescreen.app`. `brew upgrade --cask idlescreen` removes the
  old copy first; the camera agent re-registers from the new path on launch.

### Fixed

- Remembered an Allow camera access click made before the camera helper is
  ready, and fired it once when the helper verifies.
- Made the SBOM snapshot root canonical under `/tmp`.
- The accessibility-label check now catches empty control titles on their own
  line.

## [0.2.0] - 2026-11-03

### Added

- Added a CRT menu bar icon with setup, attention, camera preview, running and
  idle states. Reduce Motion pins a single frame.
- Added a first-run setup flow: register the saver, choose it in Screen Saver
  settings, then optionally set up a camera.
- Added a plain-language Status page. It says in a sentence or two whether the
  saver, the screen saver choice and the camera are working, and keeps the raw
  diagnostics under Details. The System page is now Status and the Integrations
  page is now Agents in the sidebar.
- Added a pixel CRT logo and app icon, replacing the earlier icon.
- Added `scripts/check-tool-versions.sh`, reporting where locally installed gate
  tools disagree with the versions `docs/BUILDING.md` declares.
- Added `scripts/verify.sh` and a stall and zero-test guard on the scheme runner.

### Changed

- Switched the app to Departure Mono for headings and Inter for body text, with
  a cobalt accent. Both fonts are bundled under the OFL.
- Rebuilt the Displays, Agents and Status settings pages on a shared
  design language. They follow the system light and dark appearance and
  Increase Contrast, Studio stays dark, copy is in plain language, raw
  diagnostics sit under Details, and controls have accessibility labels.
- Showed "IdleScreen" as the app, screen saver and camera agent name in the
  Camera privacy list, Login Items and the screen saver picker. The installed
  path stays `/Applications/idlescreen.app`.
- Slimmed the pre-push hook down to `scripts/verify.sh`.
- Ran syntax checks per file, and let the CI contract accept Renovate action pin
  bumps.
- Kept the companion in the menu bar and dropped its Dock tile when the main
  window closes, so the tile no longer outlives the window it belongs to.
- Pointed the Codecov upload at the coverage reports the preceding job writes,
  so a failed upload can no longer pass silently.
- Described the Homebrew integration as installing the signed, notarized DMG
  rather than calling the generated cask itself signed.
- Documented the exact SBOM attachment name the published download URL depends
  on, and stopped recommending that the Qlty installer be piped into a shell.

- Scoped the renderer zero-drop budget to the named benchmark host, matching the
  camera duplicate-copy benchmark.
- Bound the candidate verifier and SBOM generator to one descriptor-held
  immutable snapshot, closing a time-of-check/time-of-use gap in release
  verification.
- Added a consent-gated attended runner that consumes short-lived signed
  candidate plans, bounds camera lifecycle soaks, and records process-scoped
  energy samples.

### Fixed

- Staged the generated SBOM through a temporary file so an interrupted run
  cannot leave a short `.spdx.json` that blocks every later generation.

## [0.1.2] - 2026-08-29

### Added

- Added a manifest-bound SPDX 2.3 SBOM for the signed release DMG and adapted
  third-party declarations.

### Changed

- Moved procedural glyph generation to a bounded Metal compute pass while
  preserving the CPU renderer as the deterministic fallback and test oracle.
- Reduced live-camera mailbox work by rejecting duplicate frames before copying
  their pixel payloads.

### Fixed

- Enforced the generated fail-closed camera activation policy in the shipping
  screen-saver host instead of starting capture from an unverified preview
  hint.
- Preserved the last valid camera frame through short read gaps, cleared it on
  lease loss, and stopped the shared frame pump after its final consumer exits.
- Strengthened screen-saver registration repair and WallpaperAgent refresh
  checks against stale, multiple, or identity-mismatched host processes.
- Rendered the initial fallback frame synchronously so the saver never starts
  with an empty view while Metal initializes.
- Released the Studio camera preview lease when a display-plan change alone
  quiets the previewed display, so the camera indicator no longer stays lit
  after a scene-policy or display-topology change.
- Aligned the bundled camera agent's bundle and marketing versions with the
  shipping app so upgrade staleness checks can distinguish one release's
  helper from another's.

## [0.1.1] - 2026-08-13

### Fixed

- Restored the original CRT artwork as the installed app icon.
- Allowed fresh Developer ID installs to request camera access through the
  responsible companion while keeping all capture APIs inside the camera agent.

## [0.1.0] - 2026-08-12

Initial public release.

### Added

- A signed and notarized universal macOS app with 19 Metal-rendered procedural
  patterns, live camera effects, multi-display layouts, and saved looks.
- Distribution through the official `codeswhat/tap/idlescreen` Homebrew cask.
- Public repository documentation, contribution guidance, security reporting,
  and project governance files.

### Changed

- Private planning, raw evidence, design exports, and legacy recovery material
  are no longer part of the public source tree.

[Unreleased]: https://github.com/CodesWhat/idlescreen/compare/v0.7.0...HEAD
[0.7.0]: https://github.com/CodesWhat/idlescreen/compare/v0.6.3...v0.7.0
[0.6.3]: https://github.com/CodesWhat/idlescreen/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/CodesWhat/idlescreen/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/CodesWhat/idlescreen/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/CodesWhat/idlescreen/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/CodesWhat/idlescreen/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/CodesWhat/idlescreen/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/CodesWhat/idlescreen/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/CodesWhat/idlescreen/compare/v0.1.2...v0.2.0
[0.1.2]: https://github.com/CodesWhat/idlescreen/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/CodesWhat/idlescreen/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/CodesWhat/idlescreen/releases/tag/v0.1.0
