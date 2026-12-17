# IdleScreen Studio handoff

17 December 2026 · Local development branch `feat/studio-camera-aquarium` · Based on `dev/v0.1` at `eb72b1e838c979567efbb663b6f9a994d78c3b36` (0.6.3).

## Native follow-up, 17 December

The original checkout now has the five bundle commits and the local fixes below. Its origin is GitHub. The bundle ends at `9450c4a` and predates this follow-up.

- `fabc770` makes the Camera pill and preview use the same confirmed frame state. One late poll keeps the last good frame. A confirmed stall shows the fallback until a fresh frame arrives. The loupe uses the renderer’s point grid, typeface, glyph ramp and brightness curve.
- `2353289` keeps display lighting separate from the tank’s own light. The restored WebGL fixture switches views and checks the paused checkpoint stays byte-for-byte identical under moonlight.
- `fccb429` compares mirrored Relief with a reversed low-contrast input on Metal.

The stock unsigned app built with warnings as errors on Xcode 27.3. All 11 modern schemes passed, as did the 201-test companion gate. A separate renderer run with WebGL required passed 236 tests with zero skips, including the 50-surface teardown. The subsequent 13-test sprite run covered mirrored Relief and Negative with Camera Color. The offscreen Camera layout passed at 900 × 600 with More open and closed. These runs overlap. Repository layout, project contracts, Swift formatting, SwiftLint and local Qlty passed.

Still open are physical camera and signed saver checks, live multi-display and full-screen interaction, and extended performance measurements. Keep the existing consent gates. No PR or release was made.

## Original transfer instructions

Continue the implemented branch. **Camera is the first review priority.** Get a normal macOS build running, compare Scene and the saver, and fix issues you can reproduce. Keep the new pixel art and the distinct movement of each species. Read [AGENTS.md](../AGENTS.md) before running gates. Nothing was installed, registered, pushed, or released in this session.

1. Run `git status -sb`, `git log -6 --oneline`, `git remote -v` and `git diff --stat eb72b1e...HEAD`. Verify `git merge-base --is-ancestor d8caeff HEAD` succeeds. A clean checkout at `eb72b1e` alone is missing the work.
2. If the feature branch is already checked out, start with [native validation](#native-validation). In the original working session the writable clone's `origin` points to another **local checkout**. Check the remote before any future publication.
3. For a fresh checkout with the base commit, use the bundle instructions below. Preserve unrelated local work. The feature branch and bundle contain the same commits.

## Transfer to another checkout

The original checkout was read-only in the authoring session. The feature branch is local to the writable clone. The companion file `IdleScreen-Handoff.bundle` includes the feature commits and this document. It requires the base commit or its descendants in the destination repository.

With a clean destination checkout and the bundle path set in `BUNDLE`, run the following once. Use an unused branch name if a branch with that name already exists.

```sh
git status -sb
git cat-file -e 'eb72b1e838c979567efbb663b6f9a994d78c3b36^{commit}'
git bundle verify "$BUNDLE"
git fetch --no-tags "$BUNDLE" refs/heads/feat/studio-camera-aquarium
git switch -c feat/studio-camera-aquarium FETCH_HEAD
git merge-base --is-ancestor d8caeff HEAD
git diff --check eb72b1e...HEAD
```

The same fetch works with the path of the feature clone in place of the bundle. Use one source only. Earlier patch exports overlap and predate the final provenance correction. Do not stack them. If the destination has moved on from the base, inspect the divergence before integrating. Normal review targets `dev/v0.1`.

## Decisions to preserve

- **Camera** is a first-class scene. Keep treatment, mirror, status and preview pause readily accessible. Preserve camera selection, setup guidance, loupe, palette and fallback. Pausing releases Studio's request. A separate active saver may still consume frames. Quiet displays must never acquire a preview lease.
- **Aquarium** has five views. Tank stays wide. Follow crops the real projection at 5×. Macro draws an animated portrait of the selected shrimp. Glyphs uses that portrait as the character source. Cinematic watches the existing simulation for visible molts, egg carrying, feeding or grazing. A missing individual falls back to the wide tank. The director must never force a life event.
- **Visual direction** is chunky 16-bit pixel art with subtle atmospheric lighting. Keep the 96-pixel body from tail fan to rostrum, 8–12 animal colors, stepped edges and clustered highlights. Macro uses 3× integer pixels for adults and 2× for juveniles. Keep fine noise and smooth gradients off the animal. The full tank retains the small authored sprites.
- **Movement** should distinguish species. Fish swim in loose schools, coast and turn. Otocinclus scoot and pivot around an attached mouth while grazing. Snails glide with foot waves and slight shell motion. Shrimp use distance-driven steps, alternating claws, feelers, egg fanning and a molt flick. Preserve the ground-step cap and reversal threshold that prevent jumps and rapid flipping.
- **Saved Looks** retain treatment, fallback pattern, tank view, optional secondary view, shrimp ID and light. Mirror and device choice remain separate. Pause is local to the companion session. The aquarium checkpoint owns the animals and layout. Each active display runs its own simulation from the checkpoint, so animation can drift between screens.

## Change map

| Commit | Main change | Files to inspect |
| --- | --- | --- |
| `7853aae` | Scene layout, Camera, persisted choices, tank views, editor and saver | `Products/IdleScreenApp/IdleScreenStudio.swift`, `IdleScreenAppModel.swift`, `StudioCameraPreviewReconciliation.swift`, `StudioAquariumPreview.swift`, `PlantedTankView.swift`, `PlantedTankEditor.swift` |
| `80b06b2` | Species-specific movement, ground contact and turning | `fish-motion.js`, `surface-motion.js`, `scene.js`, `AquariumBehaviorTests.swift` |
| `a835103` | Final low-resolution portrait and grid test | `shrimp-portrait.js`, `AquariumRuntimeBundleTests.swift` |
| `d8caeff` | Restore the original asset import hashes | `PROVENANCE.json` and [aquarium runtime policy](AQUARIUM_RUNTIME.md) |

### Camera and configuration

`Sources/IdleScreenCore/CreativeConfiguration.swift` owns the persisted choices. Missing fields decode to Classic and Tank. `Sources/IdleScreenProduct/RendererConfigurationBridge.swift` maps them for both hosts. Under `Sources/IdleScreenRenderer/`, keep the camera uniforms in `IdleScreenRenderer.swift` and `IdleScreenRendererShaders.metal` aligned. Preserve matching sample math in the loupe. Negative inverts Camera Color channels as well as brightness. Relief accounts for mirrored horizontal gradients.

Only `IdleScreenCameraAgent` opens the device. Keep the generated activation policy, lease handling, XPC and App Group boundaries intact. Use synthetic frames in tests. Keep real camera pixels and private agent content out of evidence.

### Aquarium

The source of truth is `Sources/IdleScreenRenderer/Resources/AquariumRuntime/`. The chain runs from `IdleScreenAquariumWebSurface.swift` through `native-host.js` to `scene.js`. `index.html` loads the portrait before the scene. Keep script order synchronized with the manifest. Its source hashes are import baselines, not rolling checksums.

`Products/IdleScreenScreenSaver/IdleScreenSaverView.swift` resolves the display and fallback. `IdleScreenSaverAquarium3D.swift` reconciles the desired presentation during loading and while running. Studio reads a small live roster. The Aquarium editor has a temporary follow crop and a menu action to show a chosen shrimp in Macro on the main display. Restore a checkpoint into a fresh paused runtime. Calling `beginEditing()` claims the surface for editing.

User-facing behavior is in [Scene](../docs-site/content/docs/studio.mdx), [Camera](../docs-site/content/docs/camera.mdx) and [Aquarium](../docs-site/content/docs/aquarium.mdx).

## Native validation

**First open question** — Does the standard Xcode build render and behave correctly on a real Mac with Metal and WebKit? The prior environment had no accessible Metal device and blocked nested tooling. The unsigned validation build excluded the Metal source and Icon Studio document from that build invocation, used the in-process Swift plugin server and compiled the Metal library separately. No project-wide workaround was committed. Run the stock build and gates before treating this as release-ready.

```sh
./scripts/test-repository-layout.sh
./scripts/test-project-contracts.sh
./scripts/check-swift-format.sh changed
xcodebuild build -quiet -project IdleScreen.xcodeproj -scheme IdleScreenApp \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
./scripts/test-modern-schemes.sh
./scripts/test-companion-compile-gate.sh
```

Use the pinned XcodeGen version from [AGENTS.md](../AGENTS.md) if regeneration is needed. Check which WebGL tests actually ran and inspect any skips. Run the full `./scripts/verify.sh` before opening a PR. Retain the existing consent gates for physical camera, signed deployment, displays and system lifecycle exercises.

### Review in this order

1. **Camera.** Compare Classic, Contour, Relief and Negative in the synthetic Metal path and loupe. Check Camera Color, mirror, clipped edges, low contrast, device selection, pause/resume, quiet displays and switching tabs. Exercise unavailable or stale frames with Aquarium selected as fallback, then verify recovery. With appropriate consent, confirm actual hardware and signed saver behavior.
2. **Window layout.** Inspect the smallest supported window, library open and closed, More inspector, long device names, saved looks, keyboard navigation and full screen. Look for clipped controls, duplicate status indicators and overlay collisions.
3. **Aquarium.** Open fresh and restored tanks. Change all five views without resetting life. Follow a resident from the editor, return to the wide tank and remove the subject in a disposable fixture. Check automatic selection, other displays, light overrides, Reduce Motion, power changes and fallback after a web process failure. Watch corners, leaf contact, direction changes and the transition out of a close-up.
4. **Compatibility and performance.** Load pre-change looks and checkpoints. Confirm that changing presentation leaves the checkpoint untouched. Check frame pacing at the existing 30/20 fps caps, GPU load and memory over repeated scene changes. Confirm the preview releases unused WebGL surfaces and camera requests.

## Evidence and limits

| Check | Outcome in the authoring session |
| --- | --- |
| Unsigned builds | App and four test targets compiled with the validation adjustments above. Separate shader compile and link passed. |
| Targeted Swift runs | 15 Saved Look and camera sample tests, 25 Studio preview tests, 16 saver aquarium host tests and 7 behavior tests passed across separate runs. These counts are subsets of the suites. |
| Runtime simulation | All four layouts, fresh and restored tanks, follow and missing subjects, a simulated molt and restoration of 25 animals after a 32-second run passed. The headless harness substituted the WebGL renderer. |
| Art | 432 sprite renders across 24 colors, three stages, two directions and three behaviors passed the integer-grid and palette checks. Another 144 combinations covered Macro and Glyphs. |
| Remaining | Standard full build, full test gates, actual Metal output, signed-host WebGL, live camera, multi-display behavior and extended performance still need native validation. |

Test entry points include `SavedLookTests`, `AgentSpriteRenderTests`, `StudioCameraPreviewReconciliationTests`, `StudioAquariumPreviewTests`, `IdleScreenAppCompileGateSmokeTests`, `IdleScreenSaverAquarium3DHostTests`, `AquariumBehaviorTests` and `AquariumRuntimeBundleTests`. Temporary simulation and rendering harnesses are outside the source tree. The committed tests are the portable starting point.

## Visual references

The working session stored references in the sibling `../outputs/` directory. They are intentionally outside Git and the bundle. The implementation is self-contained.

| File | Use |
| --- | --- |
| `IdleScreen-Pixels.png` and `IdleScreen-Pixels.mp4` | Latest before/after and motion clip. The right-hand image is the intended shrimp style. |
| `IdleScreen-Motion.mp4` | Four-species simulation replay with a reconstructed background. The shrimp artwork predates the pixel redraw. |
| `IdleScreen-Camera.png` | Synthetic comparison using Swift sample values and a simulated glyph grid. Use it to understand the treatments. |
| `IdleScreen-Board.png`, `IdleScreen-Studio.html` and `IdleScreen-Shrimp.mp4` | Original proposal, interactive study and early art. Later implementation decisions above take precedence. |
