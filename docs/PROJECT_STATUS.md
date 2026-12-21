# Project status and house audit

Full house audit: August 29, 2026. Release record updated December 20, 2026. CI notes updated November 27, 2026.
Controls below retain that audit scope unless a newer release record is stated.

## Classification

IdleScreen is a public CodesWhat Swift product. It publishes a signed and
notarized Apple silicon macOS app, a GitHub release DMG, and a Homebrew cask. The repository also builds the static marketing site and the documentation at
https://idlescreen.codeswhat.com/docs. The app runs locally.

## Audit status

| Control | Expected state | Current state | Verdict |
| --- | --- | --- | --- |
| Default branch | `main` is the latest GA tag | `main` matches the v0.7.0 GA tag at `fdfc8529` | Pass |
| Development line | One active protected `dev/vX.Y` branch | `dev/v0.1` requires PRs, two approvals, current-head approval, the six stable checks, and CodeQL, with no bypass actors | Pass |
| Release tags | `v*` tags cannot be deleted, updated, or force-pushed, and commits a tag push introduces must be signed. The release process SSH-signs the tag itself | Active tag ruleset, no bypass actors | Pass |
| Main protection | PRs, two approvals, code owners, current head approval, required checks, CodeQL | Active no-bypass ruleset requires the six stable PR contexts proven by the representative review | Pass |
| Contributor files | Repo-specific AGENTS, CONTRIBUTING, SECURITY, ownership, license | Present on protected `dev/v0.1` and aligned with the exact local gates | Pass |
| Local gates | Conventional Commits, clean-tree pre-push, formatter, Qlty, tests, build, workflow security | Lefthook and repository scripts passed before the protected development merge | Pass |
| Primary CI | Main and dev PR/push coverage, pinned actions, least privilege, hardened runners | The full Xcode schemes, deterministic fixtures, companion Release build, Qlty, and Swift format passed on the reviewed head; Codecov runs on development pushes | Pass |
| Workflow security | actionlint, zizmor, Gitleaks, dependency review | The representative PR passed all four pinned checks; actionlint, zizmor, and Gitleaks also passed after merge | Pass |
| Code scanning | CodeQL for Actions, C/C++, Python, and Swift | The SHA-pinned hardened matrix passed for the exact reviewed source tree on `dev/v0.1` | Pass |
| Public security | Private reporting, secret scanning, push protection, Dependabot | Enabled live; no open CodeQL alerts, no open Dependabot alerts and no open secret-scanning alerts. No open Scorecard code-scanning alerts: FuzzingID closed on the v0.6.2 promotion, which put the manual-only libFuzzer workflow on `main`, and CIIBestPracticesID is dismissed because the project is registered and passing on bestpractices.dev (project 18129) and that check only clears at gold | Pass |
| Review automation | CodeRabbit on dev PRs; Greptile only by label | CodeRabbit reviewed and rechecked the corrected head; the label-gated Greptile path was exercised, but bot silence was not counted as review evidence | Pass |
| README | Product shape, live badges, install path, community routing | Both download links follow the latest GitHub release. The roadmap and project status links point to the active development branch. Removed the broken maintainability badge. | Release links verified |
| Release engineering | Clean immutable candidate, Developer ID, notarization, Gatekeeper, manifest-derived cask | Build 73 passed notarization, stapling, Gatekeeper and mounted app verification. All three published files matched the local candidate. | v0.7.0 published December 20, 2026 |
| Build provenance | SBOM and workflow identity for shipped artifacts | A manifest-bound SPDX 2.3 SBOM is generated for the shipped DMG. The v0.7.0 release workflow attached provenance attestations to all three published assets and an SBOM attestation to the DMG | Verified on [run 50710764177](https://github.com/CodesWhat/idlescreen/actions/runs/50710764177) and with `gh attestation verify` |
| Repository metadata | Public product description, topics, Discussions, detected MIT license | Description, topics, Discussions, and MIT license detection are live | Pass |

## App review status

The August 27 whole-app review accepted seven findings. All seven fixes and
their regression tests are committed on the release branch. The deterministic
scheme matrix, release fixtures, project generation, Release build, and
performance measurements passed before this audit. See [CHANGELOG.md](../CHANGELOG.md)
and the [roadmap](ROADMAP.md) for the user-facing scope.

## Platform support

IdleScreen is supported on macOS 26 (Tahoe) on Apple silicon.
macOS 27 has not been tested yet, because no macOS 27 machine is available for a
smoke run. Reports are welcome as GitHub issues.

## Current release exit

The latest release is
[v0.7.0](https://github.com/CodesWhat/idlescreen/releases/tag/v0.7.0) build 73,
published December 20, 2026 (ET, 01:56 UTC on December 21), from
`fdfc8529b8c87a682271396c02e18c7b23a6e80f`. It supports Apple silicon Macs on
macOS 26. [Promotion #153](https://github.com/CodesWhat/idlescreen/pull/153)
advanced `main` to this source commit. The GitHub release records these
SHA-256 asset digests:

- DMG: `61485a2e545dedd79d37e38df14834b0baaafb259fb47ed38c9ca5bb62d17356`
- Candidate manifest: `613e84e07e5786d6d1e8fc81bdb091faf55f369469c8549201a661641077ef48`
- SPDX SBOM: `86014fcb9b0b25ee2eae9393821aa3b66fa6750e034f623f1a669911ddac286b`

`scripts/check-release-reproducibility.sh v0.7.0` matched all six comparable
fields with no mismatches. These fields cover the source commit and tree,
`project.yml` and `project.pbxproj` digests, bundle version and build.
The manifest check cannot reproduce signatures, cdhashes, the DMG or notarization.
[Release attestation run 50710764177](https://github.com/CodesWhat/idlescreen/actions/runs/50710764177)
passed. `gh attestation verify` verified provenance for the DMG, manifest and
SBOM, plus the SPDX attestation for the DMG.

Physical camera lifecycle and broader multi-display coverage remain explicitly
unverified in the README; release publication does not close those rows.

## CI coverage

Pushes enforce a fixed 80% line-coverage floor on the LCOV report with
`scripts/check_coverage_floor.py`, as the last step of the `coverage` job after
the Codecov upload, so a miss still publishes the report. Promotion PRs to `main` are checked with
`scripts/check-promotion-codeql.sh`, which checks the PR's merge ref for open
high or critical code-scanning alerts (or error severity when an alert has no
security severity) after confirming CodeQL analyzed the current merge commit.

The v0.3.0 build 66 release (tag commit c7095365, cask in
CodesWhat/homebrew-tap#30) is recorded in the [roadmap](ROADMAP.md); it
followed promotion PR #44 and provenance PR #46. The v0.1.2
candidate/SBOM snapshot-binding follow-up was completed in the v0.2.0 release
work, including PR #21.
