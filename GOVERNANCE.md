# Governance

idlescreen is a lead-maintainer project. Scott Benson
([@scttbnsn](https://github.com/scttbnsn)) leads it under the
[CodesWhat](https://github.com/CodesWhat) GitHub organization. There is no
steering committee or foundation behind it.

## Roles

| Role | Who | What they do |
| --- | --- | --- |
| Lead maintainer | Scott Benson (`scttbnsn`) | Sets direction, decides what merges, builds, signs and publishes releases, handles security reports, owns the repository and the signing credentials. |
| Maintainers | `biggest-littlest`, `ALARGECOMPANY` | Review and approve pull requests as code owners. `biggest-littlest` is also a CodesWhat organization owner. |
| Contributors | Anyone who opens an issue, discussion or pull request | Propose changes and report problems, following [CONTRIBUTING.md](CONTRIBUTING.md). Contributors have no merge rights. |
| Automated reviewers | CodeRabbit, CodeQL, OpenSSF Scorecard, and the required CI checks | Report findings on pull requests and the default branch. They inform review. They don't approve or decide anything. |

[.github/CODEOWNERS](.github/CODEOWNERS) lists `@scttbnsn`, `@ALARGECOMPANY`
and `@biggest-littlest` for every path.

## How decisions get made

The lead maintainer decides. Small changes go through a pull request. Changes
to product topology, signing identities, camera lifecycle, screen-saver
hosting, or the release format start as an issue first, as
[CONTRIBUTING.md](CONTRIBUTING.md) asks, so the approach is settled before
anyone writes code.

Direction and status live in [docs/ROADMAP.md](docs/ROADMAP.md) and
[docs/PROJECT_STATUS.md](docs/PROJECT_STATUS.md). Open-ended ideas go in
[GitHub Discussions](https://github.com/CodesWhat/idlescreen/discussions).

## Settling disagreements

Discuss it on the issue or pull request. If a contributor and the maintainer
still disagree, the maintainer makes the call and says why in the thread, so
the reasoning stays on the record. Anyone who disagrees with the outcome can
fork under the [MIT License](LICENSE).

## How contributions are reviewed and merged

The branch rulesets in the repository settings are the real rules.

- Work targets `dev/v0.1`. Only a release promotion pull request targets
  `main`.
- Both branches take changes through pull requests only. Deletion and
  force-push are blocked, and the rulesets have no bypass actors.
- Each pull request needs two approving reviews, code owner review, approval of
  the most recent push, and every review thread resolved. New pushes dismiss
  stale approvals.
- These checks must pass on an up-to-date branch: `actionlint`,
  `build-and-test`, `dependency-review`, `gitleaks`, `qlty` and `zizmor`.
- CodeQL alerts at high severity or above block the merge.
- Release tags (`v*`) can't be deleted, moved or updated, and a tag push can
  only introduce signed commits. The ruleset doesn't check the tag object
  itself. The release procedure signs each tag.

CodeRabbit reviews pull requests using [.coderabbit.yaml](.coderabbit.yaml).
Its comments are read and answered, but a CodeRabbit review never counts as an
approval. Review is capped at three passes per pull request. Whatever is still
open after the third pass becomes a follow-up item. The thread is then fixed or
answered and resolved, since the ruleset requires every thread resolved, and the
pull request merges once checks are green.

## Releases

The lead maintainer approves and cuts every release. The procedure is in
[docs/BUILDING.md](docs/BUILDING.md) under "Release candidates".

1. A release promotion pull request moves `dev/v0.1` to `main` through the
   rulesets above.
2. `scripts/build-r1-release-candidate.sh` builds the Developer ID app, signs
   it, builds the DMG, notarizes it with Apple and staples the ticket. It runs
   on the maintainer's Mac, so Apple credentials never reach CI.
3. `scripts/verify-r1-release-candidate.sh` replays the candidate. The
   maintainer then generates the Homebrew cask and the SPDX SBOM from the
   verified manifest.
4. The maintainer pushes a signed tag and publishes the GitHub release with the
   DMG, `IdleScreenR1ReleaseCandidateV1.txt` and the SBOM. Publishing triggers
   [release-attest.yml](.github/workflows/release-attest.yml), which attaches
   build provenance attestations.
5. The cask goes to `CodesWhat/homebrew-tap`.

## Security reports

Vulnerabilities are reported privately and handled by the lead maintainer, as
described in [SECURITY.md](SECURITY.md): how to report, what's in scope, and
response times. Don't open a public issue for a vulnerability. The security
design and its known gaps are in
[docs/SECURITY_ASSURANCE.md](docs/SECURITY_ASSURANCE.md).

## Access continuity

idlescreen is owned by the CodesWhat GitHub organization, which has two owner
accounts: `@scttbnsn` and `@biggest-littlest`. Either owner can administer the
repository, close issues, restore maintainer access, manage Actions, and
continue the pull request and release process.

Source, issues, workflows and release artifacts are kept in GitHub, and every
release after v0.4.0 carries GitHub provenance and SBOM attestations. If one
maintainer becomes unavailable, the remaining organization owner can revoke
stale access, update role assignments, merge approved work, and publish a
release within one week. For that, they can rotate the release signing and
notarization credentials under the organization's Apple developer account.

## If the maintainer changes

The CodesWhat organization holds the repository and can name a successor. The
code is MIT licensed, so anyone can fork and carry on. Existing releases stay
verifiable, because they're signed, notarized, attested and described by a
public manifest. A fork would need its own Apple Developer ID and bundle
identifiers to ship signed builds.

## Changing this document

The lead maintainer changes this file through the normal pull request flow.
