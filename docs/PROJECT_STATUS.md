# Project status and house audit

Full house audit: August 29, 2026. Release record updated December 14, 2026. CI notes updated November 27, 2026.
Controls below retain that audit scope unless a newer release record is stated.

## Classification

IdleScreen is a public CodesWhat Swift product. It publishes a signed and
notarized Apple silicon macOS app, a GitHub release DMG, and a Homebrew cask. It has
no hosted service, container image, package registry artifact, localization
pipeline, or web runtime.

## Audit status

| Control | Expected state | Current state | Verdict |
| --- | --- | --- | --- |
| Default branch | `main` is the latest GA tag | `main` matches the v0.6.2 GA tag at `db6c8e22` | Pass |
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
| README | Product shape, live badges, install path, community routing | Product shape adopted; Scorecard and Codecov badges require their first default-branch run | Verify after release |
| Release engineering | Clean immutable candidate, Developer ID, notarization, Gatekeeper, manifest-derived cask | The clean development source, signing identity, and all three Developer ID profiles pass the builder preflight; the team-scoped App Store Connect API key authenticates against submission history, the stale Apple ID notary profile has been removed so one working credential remains (the builder also falls back to that API key when the profile is missing), and the Developer ID Application certificate is valid through 2027-02-01 | v0.6.2 build 71 published December 14, 2026; v0.6.2 asset digests recorded from the GitHub release |
| Build provenance | SBOM and workflow identity for shipped artifacts | A manifest-bound SPDX 2.3 SBOM is generated for the shipped DMG. `release-attest.yml` attaches GitHub provenance and SBOM attestations to a published release's assets without holding Apple credentials; moving signing into Actions would require moving the signing and notary credentials | Local SBOM passes; `release-attest.yml` gave the v0.6.2 DMG, manifest and SBOM provenance attestations and the DMG an SBOM attestation (`gh attestation verify` passes on the DMG). Its v0.6.2 run (49435092660) succeeded with harden-runner in block mode |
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
[v0.6.2](https://github.com/CodesWhat/idlescreen/releases/tag/v0.6.2) build 71,
published December 14, 2026 (Apple silicon only, macOS 26 or later), from
`db6c8e221bb5bcb04bb07f31c1ded2e26b71525f`. It ships the DMG,
`IdleScreenR1ReleaseCandidateV1.txt` and an SPDX SBOM. The GitHub release
records these asset digests:

- DMG: `24a341d7179dc7ce5d19091674738701771bcc2eca53a3f9f6b3505cc47a05c5`
- Candidate manifest: `98d0b4f5649b0f929f5d55eae80abf21daf87609a8f3b75efe8b397eb5bfd608`
- SPDX SBOM: `408b823eb57ad0d59798edf7e72ec0336206a35346b4543d5ed4b96ec1e801d9`

`scripts/check-release-reproducibility.sh v0.6.2` reproduces all six
comparable fields, 6 matched and 0 mismatched (source commit and tree, `project.yml` and `project.pbxproj`
digests, bundle version and build). The manifest records
`tree_inventory_order=bytewise-v1`, and the check passed from an `LC_ALL=C.UTF-8`
shell. Signatures, cdhashes, the DMG and notarization are not comparable from
the manifest. `release-attest.yml` gave the DMG, manifest and SBOM provenance
attestations, and an SBOM attestation whose subject is the DMG. Run
49435092660 succeeded.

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
