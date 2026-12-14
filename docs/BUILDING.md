# Building idlescreen

## Requirements

- Apple silicon Mac (M1 or later), macOS 26 (Tahoe). macOS 27 has not been tested yet. Reports are welcome as [GitHub issues](https://github.com/CodesWhat/idlescreen/issues).
- Xcode 26
- XcodeGen 2.46.0
- Python 3 for deterministic fixture tests
- Lefthook 2.1.12, Qlty 0.618.0, actionlint 1.7.12, and zizmor 1.29.0 for
  repository gates

Install the Homebrew-provided tools and Qlty's signed release CLI. Download the
Qlty installer and read it before running it rather than piping it into a shell,
so an upstream change to that script cannot execute unseen:

```sh
brew install xcodegen lefthook actionlint zizmor
curl -fsSL https://qlty.sh -o /tmp/qlty-install.sh
less /tmp/qlty-install.sh
sh /tmp/qlty-install.sh
```

Homebrew installs whatever is current, which is not necessarily the version the
gate expects. Check what you got against the versions listed above before
relying on a local pass:

```sh
./scripts/check-tool-versions.sh
```

CI does not depend on any of this. It installs the sha256-pinned XcodeGen 2.46.0
release with `scripts/install-xcodegen.sh` (not Homebrew), asserts
`xcodegen --version` exactly, and
installs Qlty from `qltysh/qlty-action/install` pinned to a full commit SHA, so
a local version mismatch shows up as a disagreement with CI rather than as a
silent pass.

Generate the checked-in project:

```sh
xcodegen generate
git diff --exit-code -- IdleScreen.xcodeproj
```

Open `IdleScreen.xcodeproj` and run the `IdleScreenApp` scheme for normal local
development.

Install the hooks and run the repository-owned gates with:

```sh
lefthook install
./scripts/check-swift-format.sh changed
./scripts/qlty-check-gate.sh all
./scripts/verify-workflows.sh
./scripts/test-modern-schemes.sh
```

`scripts/verify-workflows.sh` runs actionlint and zizmor when they are present.
It reports a skip when either tool is unavailable because CI remains the
authoritative workflow-security gate. Lefthook and Qlty are required for their
respective local commands and fail when unavailable.

## Linting

SwiftLint 0.65.1 runs as a strict lint gate next to swift-format. Install the
pinned release with
`./scripts/install-swiftlint.sh 0.65.1 c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0 ~/.local/bin`
(or any version-matched binary on `PATH`). The installer puts the binary in
`~/.local/bin`, so that directory must be on `PATH`: add
`export PATH="$HOME/.local/bin:$PATH"` to your shell profile. Then run
`./scripts/check-swiftlint.sh changed` or `all`. When `changed` can't find a
reliable base it lints everything. Rules live in `.swiftlint.yml`.
Findings that predate the gate are recorded in `.swiftlint-baseline.json`, so
only new violations fail. Fix a baselined finding and refresh the file with
`swiftlint lint --write-baseline .swiftlint-baseline.json`. That command records
new violations too, so run `./scripts/check-swiftlint.sh all --strict` and fix
anything new first. The baseline diff in review should only remove entries,
except for deliberate, explained additions. The pre-commit hook
lints staged files and CI lints everything.

## Safe deterministic checks

These checks do not install the app, register a helper or screen saver, request
camera access, open System Settings, or change power state:

```sh
./scripts/test-repository-layout.sh
./scripts/test-project-contracts.sh
python3 ./scripts/test_xccov_to_lcov.py
./scripts/test-companion-compile-gate.sh
python3 ./scripts/test_performance_r1_report.py
./scripts/test-run-performance-r1.sh
./scripts/test-camera-gate-c8-soak-planner.py
./scripts/test-controlled-physical-soak.py
./scripts/test-idlescreenctl-runtime.sh
./scripts/test-camera-agent-product-fixtures.sh
./scripts/test-synthetic-gate-product-fixtures.sh
./scripts/test-release-archive-provenance-fixtures.sh
./scripts/test-r1-release-candidate-fixtures.sh
./scripts/test-release-reproducibility-fixtures.sh
./scripts/test-public-release-contract.sh
```

CI also runs the modern Xcode unit and integration schemes with Swift warnings
treated as errors, CodeQL, workflow security, Qlty, and Codecov coverage. The
companion compile gate prints the temporary directory
containing its disposable build log.

Pull requests run `ci-verify.yml` through the shared `changes-gate` action
(`CodesWhat/.github/actions/changes-gate`). The macOS `macos-verify` job
skips when only `website/`, `docs-site/`, `docs/`, Markdown, `LICENSE` or issue
templates changed, and the macOS `website` job skips unless `website/`,
`docs-site/`, the root `CHANGELOG.md` (the docs site syncs it),
`scripts/verify-website-browsers.sh` or the workflow changed. The
gate fails open: any API error, doubt or non-PR event runs everything, and the
job conditions run on any result other than an explicit `false`. A skipped job
still reports success. The required `build-and-test` check is an
`ubuntu-24.04` aggregate that always runs and fails when `changes`,
`receipt-check`, `macos-verify`, `website` or `script-checks` failed or was
cancelled, so skipped macOS jobs
never hide a failure; `qlty` keeps reporting on its own. Pushes to `main` and `dev/**` always run in full and finish without
being cancelled. A final push-only `receipt` job writes a
`tree-receipt/.github/workflows/ci-verify.yml` commit status once every job has
passed, and a pull request with an identical tree (a promotion PR, for
example) reuses that run instead of repeating the macOS work. CodeQL keeps its
own Swift-change detection in `security-codeql.yml`.

A `script-checks` job on `ubuntu-24.04` has no gate and no `needs`, so it runs on
every pull request and push, docs-only ones included. It runs
`test-repository-layout.sh`, `test-app-accessibility-labels.sh`,
`test-coverage-floor.sh`, `test-release-reproducibility-fixtures.sh` and
`test-check-promotion-codeql.sh`. The macOS `macos-verify` job keeps
`test-project-contracts.sh` and the Xcode-dependent fixtures, and the `receipt`
job waits on `script-checks` too. So a docs-only pull request runs `changes`,
`receipt-check`, `script-checks` and `qlty`; the macOS jobs report skipped.

The WebGL-dependent renderer suites (the aquarium runtime, web surface and
context lifecycle suites) start with a one-time per-process probe that loads the
bundled aquarium. Hosted macOS runners sometimes have no WebGL for a whole test
process, and then those suites skip with one
`WebGL unavailable on this host` line in the log instead of failing every test.
Set `IDLESCREEN_REQUIRE_WEBGL=1` on a machine with a real GPU to turn an
unavailable probe into failures. Only the specific WebGL context failure counts as
unavailable; any other probe failure (such as a scene that doesn't initialize)
leaves the suites enabled so it fails them instead of skipping.
`IDLESCREEN_FORCE_NO_WEBGL=1` makes the probe report unavailable, for checking
the skip path. The two many-surface stress tests
(`repeatedLoadAndTeardownNeverExhaustsWebGLContexts`,
`fiftySurfacesReleaseEveryWebViewAndContext`) take minutes on a hosted runner, so
they skip when `GITHUB_ACTIONS=true` unless `IDLESCREEN_RUN_WEBGL_STRESS=1` or
`IDLESCREEN_REQUIRE_WEBGL=1` is set.

A hosted runner can also lose WebGL partway through a test process: after a number
of good surfaces a load is refused, the single retry is refused too, and every later
WebGL test would fail the same way. When that happens on hosted CI
(`GITHUB_ACTIONS=true`) with `IDLESCREEN_REQUIRE_WEBGL` unset, the test that hit
the second refusal is cancelled (Swift Testing reports it as skipped), the log
gets one `IdleScreen test: WebGL lost for this process on hosted CI; skipping
remaining WebGL tests` line, and each later WebGL test is skipped the moment it
tries to load. Locally, or with `IDLESCREEN_REQUIRE_WEBGL=1`, the refusal fails the
test as before. The logic lives in `Tests/IdleScreenRendererTests/WebGLProcessLoss.swift`,
which the app compile-gate bundle also compiles for `PlantedTankEditorTests`. That
bundle makes one attempt rather than a retry, so one refusal there counts as the
loss.

`xcodebuild test` doesn't pass its own environment to the test process, only
variables named `TEST_RUNNER_<name>`, which arrive as `<name>`.
`scripts/test-modern-schemes.sh` forwards those four variables that way. When you
run `xcodebuild` directly, set `TEST_RUNNER_IDLESCREEN_REQUIRE_WEBGL=1` and so on.
When a hosted runner refuses a WebGL context, the log line
`IdleScreen test: WebGL context refused` now includes WebKit's own
`webglcontextcreationerror` reason. Each surface the lifecycle suite creates and
tears down must free its web view and its WebContent process, which is what
`sequentialSurfacesReleaseTheirWebViewsAndWebContentProcesses` checks.

On trusted pushes, the coverage job exports each tested scheme's Xcode archive
line counts and converts them with `scripts/xccov_to_lcov.py` to one explicit
LCOV report. It includes instrumented files under `Sources/` and `Products/`,
excluding tests, support executables and build output. Across schemes, each
line keeps its highest execution count, so duplicate instrumentation does not
inflate counts and an uncovered line stays visible until exercised elsewhere.
Every input must contain executable production lines; malformed or empty data
fails before uploading. Codecov receives only that report, with automatic Xcode
rediscovery disabled and upload errors failing the job, so generation and upload
failures are visible.

After the report is uploaded, `scripts/check_coverage_floor.py` enforces a fixed
80% line-coverage floor on the same LCOV and fails the push job below it. The
check is the last step of the `coverage` job, after the upload, so a miss
still publishes the report and the build job's later checks still run. `codecov.yml`
sets the same 80% project target.

### Mutation testing

[Muter](https://github.com/muter-mutation-testing/muter) mutates
`Sources/IdleScreenCore` and reruns the `IdleScreenCore` scheme once per mutant,
so it is slow. Run it on a file or two locally and leave all of Core to CI. Install
the pinned release (`.github/workflows/mutation.yml` holds the version and sha256),
then run it from the repository root:

```sh
./scripts/install-muter.sh 17 77d8fd147fadb25d838e8673cfc78747bf6f17c1b73727197b77c20e3ab54210 "$HOME/.local/bin"
mkdir -p .muter
"$HOME/.local/bin/muter" run --skip-update-check --format json --output .muter/report.json \
  --files-to-mutate Sources/IdleScreenCore/SavedLook.swift
python3 -I scripts/muter_shards.py summary .muter/report.json
```

`muter.conf.yml` holds the `xcodebuild` command. Muter works in a copy of the
project next to the checkout (`<checkout>_mutated`, with its logs in
`<checkout>_muter_logs`), so delete both when you're done. `--files-to-mutate`
skips the config's `exclude` list; `scripts/muter_shards.py` leaves out the
generated and empty Core files for the CI shards.

The `Mutation Testing` workflow runs weekly and on demand. It splits Core into
eight shards by line count, writes the score and a per-file survivor list to the
run summary, and uploads each shard's JSON report. A pull request that changes the
Muter setup runs three small files instead. The score is advisory and gates
nothing.

### Fuzzing the Core decoders

`Fuzz/` is a standalone SwiftPM package of libFuzzer harnesses over the
`IdleScreenCore` decoders: the shared configuration and its legacy import, the
agent signal inbox and single signals, agent integration settings, camera
selection, creative settings, Saved Looks, Pixel Materials, display topology
and health reports. `Fuzz/Sources/IdleScreenCore` is a symlink to the app's
real sources, so the harnesses compile exactly the files that ship. Each one
calls the decoder the app calls, then checks the invariants Core promises:
values clamp into range, and a decoded value encodes and decodes to an equal
value. Bad input must never trap.

Xcode's Swift cannot link `-sanitize=fuzzer` on macOS, so the harnesses build
with the swift.org toolchain pinned in `Fuzz/toolchain.pin`. Install it once
into `~/Library/Developer/Toolchains` (no sudo; it checks the pinned sha256),
then run a target or all of them for a bounded time:

```sh
./scripts/install-swift-toolchain.sh
./scripts/run-fuzz.sh Configuration 60
./scripts/run-fuzz.sh all 120
```

The script prints executions per second and the final coverage line for each
target. Crash, leak and timeout inputs land in `Fuzz/.build/artifacts`; copy a
real reproducer to `Fuzz/Crashes/` and run `Fuzz/.build/release/Fuzz<Target>
<file>` to replay it. Seed inputs live in `Fuzz/Corpus/<Target>/`; grown corpora
stay in the ignored `Fuzz/.build/corpus`. The `Fuzz` workflow runs every target
nightly, on demand and on pull requests that touch `Fuzz/` or the Core
sources, and uploads the findings of a failed run. A manual run takes a
seconds-per-target input from 1 to 240 (blank uses 120). The cap keeps the 11
targets to 44 minutes at most, which leaves roughly 16 minutes of the 60 minute
job timeout for the toolchain install and build. The workflow rejects any other
value. The job is separate from the required checks.

## UI smoke tests

The `IdleScreenAppUITests` scheme launches the companion app with XCUITest and
checks that the main window appears and that each top-level section (Scene,
Aquarium, Displays, Agents, Settings) can be selected. The `UI Smoke` workflow
runs it on `macos-26` for pushes and pull requests to `main` and `dev/**`, but
only when the change touches `Products/`, `Sources/`, `UITests/`,
`project.yml`, `IdleScreen.xcodeproj/` or the workflow file itself. Changes
outside those paths, such as `scripts/IdleScreenLaunchPolicyProbe.swift`, don't
trigger it, so run the suite by hand or start the workflow with
`workflow_dispatch` when you change them. The app is launched with `-IdleScreenUITesting YES`, which points window
preferences at a throwaway defaults suite, and setup is marked complete so the
tests never reach the install, camera or screen-recording prompts.

The tests drive the real UI and take over the screen, so they are not part of
the local checks. To run them by hand on a machine you are not using:

```sh
xcodebuild test -project IdleScreen.xcodeproj -scheme IdleScreenAppUITests \
  -destination 'platform=macOS' -derivedDataPath /tmp/idlescreen-ui-smoke \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
```

## Physical checks

Scripts that install products, register services, open a camera, start the
screen saver, lock the session, change displays, or alter system state are
separately consent-gated. Their default behavior is to refuse the action.

Never run a physical script by copying an opt-in from a fixture or another test
session. Read the script's refusal message, confirm the exact candidate and
scope, and authorize only the action being performed.

The controlled C8 soak planner provides scheduling only. The separate
`run-controlled-physical-soak.py` entry point consumes a short-lived
signed-candidate plan after both physical-test and class-scoped authorization,
requires an attended TTY confirmation, bounds observation of an operator-driven
camera lifecycle, and records process-scoped energy samples. It starts only its
own log collector and sampler process groups. It never starts or stops a product
process and never sleeps, reboots, logs out, locks, changes displays, changes
TCC, installs, registers, or terminates a product process.
The planner and attended runner cannot claim C8 row completion, update a C8
matrix, or emit verifier-valid C8 evidence. The runner emits distinct
`IdleScreenControlledSoakPlan/v1`, `IdleScreenControlledSoakEnergy/v1`, and
`IdleScreenControlledSoakResult/v1` artifacts, with
`c8_evidence_completed:false`. C8 release evidence remains a separate
operator-collected and verified workflow.

Run `./scripts/test-controlled-physical-soak.py` after the C8 planner fixture
to verify the attended runner contracts.
Lifecycle evidence contains exactly one ordered `start` and `stop` event for
the same privacy-safe saver instance; reversed or cross-instance log records
are rejected.
Plan creation claims the final output name directly with an exclusive no-follow
open, keeping the inode at mode `000` until its content and durability checks
finish. A failed write may strand a mode-`000` partial file at that name; it is
not a valid plan and must be discarded before retrying. Every resolved output
ancestor must be owned by root or the current user, have no group/other write
permission, and have no extended ACL. No C8 schedule command initiates sleep,
reboot, logout, display, registration, installation, TCC, or process changes.

## Release candidates

`scripts/build-r1-release-candidate.sh` is the Developer ID distribution
authority. A real run requires:

- a clean committed source tree;
- an absolute, nonexistent output directory outside the repository;
- the exact Developer ID Application identity SHA-1;
- separate Developer ID distribution profiles for the app, extension, and
  camera helper;
- an existing `notarytool` Keychain profile (or the App Store Connect API key
  fallback described below); and
- `IDLESCREEN_ALLOW_REAL_DISTRIBUTION=YES`.

The builder archives the app, verifies the development-signed provenance,
embeds release identity, signs nested code from the inside out, creates a UDZO
DMG, submits it for notarization, staples it, mounts it read-only, and asks
Gatekeeper to assess both the DMG and mounted app. It never creates or stores
credentials and never signs code after notarization.

The control tool is the one nested product that is reshaped before signing. The
archive holds `Contents/Helpers/idlescreenctl` as a bare Mach-O, and AMFI kills a
bare binary that carries restricted entitlements (`Code=-413 No matching profile
found`). The builder moves it into `Contents/Helpers/IdleScreenCtl.app`
(`com.idlescreen.app.ctl`), embeds the app's Developer ID profile there, and
signs it with the app's `application-identifier`. It then builds the launcher
from `Products/IdleScreenCtlShim` and installs it at the original
`Contents/Helpers/idlescreenctl` path, so hooks already written into agent
settings keep working. The launcher carries no entitlements. Signing order is
the control tool bundle, then the launcher, then the app. The product verifier
launches the launcher and the hook command, so a tool that can't start fails the
build.

### Reproducibility from a tag

`scripts/check-release-reproducibility.sh <tag>` needs no signing credentials.
It checks the tag out into a temporary worktree, installs the pinned XcodeGen
(`scripts/install-xcodegen.sh`, SHA-256 verified), regenerates the project,
builds the unsigned Release app, and compares against the
`IdleScreenR1ReleaseCandidateV1.txt` published on the GitHub release (fetched
with `gh`). It compares source commit and tree, `project.yml` and regenerated
`project.pbxproj` digests, and the bundle version and build. Signatures,
cdhashes, the DMG and notarization are printed as `NOT-COMPARABLE`: the
manifest records no unsigned per-binary digests, so binaries are not compared.
The comparison logic is covered by `scripts/test-release-reproducibility-fixtures.sh`,
which runs without a build.

### Repeatable build check

`scripts/check-build-repeatable.sh [ref]` (default `HEAD`) checks that building
the same source twice gives the same unsigned products. It needs no signing
credentials. It exports the commit with `git archive` into a clean directory,
builds the unsigned Release `IdleScreenApp` (`CODE_SIGNING_ALLOWED=NO`), moves
`IdleScreen.app` aside, repeats with a fresh export at the same absolute path,
and compares the SHA-256 of every file and symlink target in the two bundles,
including the nested screen saver, the camera agent, `idlescreenctl` and the
renderer framework. It prints one row per file and exits non-zero on any
difference. Set `IDLESCREEN_REPEATABLE_KEEP=1` to keep the two bundles for
diffing.

The builds must run at the same path. The linker records the absolute path of
every object file in each Mach-O debug map, so two different build directories
change five binaries (`IdleScreen`, the screen saver, the camera agent,
`idlescreenctl` and `IdleScreenRenderer`) for a reason unrelated to the source. Same-path builds need no extra build settings
and `project.yml` is untouched. Ad-hoc linker signatures match, so nothing is
stripped.

One file never matches: `Contents/Resources/Assets.car`. Apple's actool writes
the wall-clock build time into it and gives the AppIcon system-appearance
renditions (from `design/icon/AppIcon.icon`) random UUID and pid names, which
changes the bytes and the digests of those renditions. `SOURCE_DATE_EPOCH`
doesn't affect it. The script compares an `assetutil --info` dump with only
those timestamp, name and digest fields removed, reports the file as
`ACTOOL-ONLY`, and fails unless `IDLESCREEN_ALLOW_ACTOOL_NONDETERMINISM=1` is
set. Every other field in the catalog matches.

Result on `02f29ad42d133cdf69da1d7278d9aa7bf8514f56`: 93 files compared, 92
byte-identical, 1 `ACTOOL-ONLY` (`Assets.car`), 0 different, 0 missing. The run
takes about 70 seconds.

### Notarization credentials

When all three of these variables are set, the builder notarizes with the App
Store Connect API key and never touches the Keychain profile:

- `IDLESCREEN_ASC_KEY_PATH`: absolute path to the `AuthKey_<id>.p8` file;
- `IDLESCREEN_ASC_KEY_ID`: the 10-character key ID; and
- `IDLESCREEN_ASC_ISSUER_ID`: the issuer UUID.

If any of the three is unset, the builder uses
`--keychain-profile $IDLESCREEN_NOTARY_KEYCHAIN_PROFILE` instead.
`IDLESCREEN_NOTARY_KEYCHAIN_PROFILE` must name a valid profile either way,
because the builder checks it before choosing a credential. On the API-key path
the stored profile doesn't have to exist.

The key is the default because the `idlescreen-notary-2026` profile lives in
the data-protection keychain, and an agent shell can't read that while the
screen is locked. During the unattended 0.5.0 build it read as missing, then
resolved fine later with nothing restored. The API key is a plain file, so it
doesn't depend on the session.

The builder copies the key into its private scratch directory once and uses
that copy for every later `notarytool` call in the run. If the key is set but
unreadable, malformed, or rejected by `notarytool`, the run stops with a
`BLOCKED` message and doesn't fall back to the profile, so a revoked key is
loud. With no key configured, a missing profile is also `BLOCKED`, and any other
profile failure (network, revoked credentials) stops the run too. Secret values
are never printed. `scripts/test-notary-credential-fallback.sh` covers these
cases with a stub `notarytool`.

Replay a completed candidate with:

```sh
./scripts/verify-r1-release-candidate.sh \
  /absolute/candidate/Distribution/idlescreen-0.6.2-build71.dmg \
  /absolute/candidate/IdleScreenR1ReleaseCandidateV1.txt
```

The verifier checks source identity, manifests, certificates, CodeDirectory
hashes, entitlements, profiles, notarization, extended attributes, symlinks,
and the exact mounted bytes.

Replay does not depend on your shell locale. Archive and tree inventories are
hashed in bytewise (C collation) order, and new manifests record it as
`archive_inventory_order=bytewise-v1` (C3) and `tree_inventory_order=bytewise-v1`
(R1). Manifests from v0.4.0 through v0.6.0 were written under `en_US.UTF-8`
collation and carry neither field, so the verifiers replay them under
`en_US.UTF-8`, set explicitly, with no `LC_ALL` needed. To replay a C3 manifest
by hand, pass it as the fourth argument:
`verify-release-archive-provenance.sh <archive> <output> <team-id> <recorded-manifest>`.

Generate the exact Homebrew cask from that immutable candidate with:

```sh
./scripts/generate-homebrew-cask.sh \
  /absolute/candidate/IdleScreenR1ReleaseCandidateV1.txt \
  /absolute/output/idlescreen.rb
```

The generator accepts only a clean stable release candidate whose notarization,
stapling, Gatekeeper results, canonical filename, and final DMG checksum all
pass. Publish the DMG on the matching GitHub release before proposing
the generated cask to `CodesWhat/homebrew-tap`.

Generate and publish the SPDX 2.3 SBOM from the same verified manifest:

```sh
./scripts/generate-release-sbom.sh \
  /absolute/candidate/IdleScreenR1ReleaseCandidateV1.txt \
  /absolute/output/idlescreen-0.6.2-build71.spdx.json
```

The SBOM generator replays the candidate verifier, binds the final DMG SHA-256,
and records the adapted AppexSaverMinimal declarations from the third-party
notice.

Attach that file to the matching GitHub release under exactly the name
`idlescreen-<version>-build<build>.spdx.json`, alongside the DMG and
`IdleScreenR1ReleaseCandidateV1.txt`. The name is load-bearing: the published
download URL is derived from it, so a release whose SBOM is attached under any
other name reads as having no SBOM at all.

### Provenance attestations

Publishing the GitHub release triggers `.github/workflows/release-attest.yml`.
It downloads the DMG, `IdleScreenR1ReleaseCandidateV1.txt` and the SPDX SBOM,
checks the DMG SHA-256 against the manifest's `stapled_dmg_sha256`, and then
attaches GitHub build provenance attestations to all three plus an SBOM
attestation for the DMG. It never signs, modifies or re-uploads anything and
holds no secrets or Apple credentials. It also requires the manifest's
`source_commit` to equal the tag's commit and the SBOM's `idlescreen` package to
carry the DMG's SHA-256 as its checksum. To retry a release whose tag already
contains the workflow, dispatch it from the tag. Releases cut before the
workflow existed (v0.4.0 included) can't be backfilled this way, because
`--ref` picks the workflow file at that tag:

```sh
gh workflow run release-attest.yml --ref v0.4.0 -f tag=v0.4.0
```

Verify each downloaded file with:

```sh
gh attestation verify idlescreen-0.6.2-build71.dmg --repo CodesWhat/idlescreen
gh attestation verify IdleScreenR1ReleaseCandidateV1.txt --repo CodesWhat/idlescreen
gh attestation verify idlescreen-0.6.2-build71.spdx.json --repo CodesWhat/idlescreen
gh attestation verify idlescreen-0.6.2-build71.dmg --repo CodesWhat/idlescreen \
  --predicate-type https://spdx.dev/Document/v2.3
```

Ordinary changes target the protected `dev/v0.1` branch. `main` advances only
through a reviewed promotion pull request and must immediately receive the GA
tag so `git describe --exact-match origin/main` succeeds.

As an early warning before opening the promotion pull request, check `dev/v0.1`
for open high CodeQL alerts. The `main` ruleset has a `code_scanning` rule (errors, high or
higher) that blocks the promotion even when every dev pull request passed:

```sh
gh api --paginate "repos/CodesWhat/idlescreen/code-scanning/alerts?state=open&ref=refs/heads/dev/v0.1&per_page=100" \
  -q '.[] | select(if .rule.security_severity_level then (.rule.security_severity_level == "high" or .rule.security_severity_level == "critical") else .rule.severity == "error" end) | {number, rule: .rule.id, severity: (.rule.security_severity_level // .rule.severity), path: .most_recent_instance.location.path}'
```

`--paginate` reads every page. Security alerts are judged by their security
severity; error severity only counts for alerts without one, matching the
ruleset's thresholds.

Fix each alert, or dismiss it with a reason once it is verified as a false
positive. Never change the ruleset to get past it.

When rerunning CI, rerun all jobs, not only the failed ones. The quality report
aggregate only counts artifacts from the current attempt.

Before merging the promotion PR, run the CodeQL gate. `main`'s ruleset has a
`code_scanning` rule (errors, high or higher) that is evaluated on the PR's
merge commit, so check that exact ref:

```sh
./scripts/check-promotion-codeql.sh <pr-number>
```

It reads the PR's `merge_commit_sha`, requires a completed CodeQL analysis of
`refs/pull/<n>/merge` for that commit in every category the workflow uploads
(`/language:actions`, `/language:c-cpp`, `/language:python` and
`/language:swift`). A missing category exits 2, so wait for `security-codeql`
and rerun. After the alert lookup it re-reads `merge_commit_sha` and exits 2 if
the merge commit moved while it ran. It fails with exit 1 if any open alert on that
ref is high or critical by security severity, or `error` severity when it has
none. This is the gate. The same alert query against `refs/heads/dev/v0.1` is
only an early warning, since it doesn't see the merge result.

## Repository hygiene

Local roadmaps, raw test evidence, design exports, audit reports, and historical
recovery material belong in `.planning/`. That directory is ignored and must
never become tracked. Public documentation belongs under `docs/` and must not
contain personal filesystem paths or workstation inventories.
