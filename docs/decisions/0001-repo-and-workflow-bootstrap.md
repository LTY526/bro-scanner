# 0001: Repository, Toolchain & Engineering-Loop Bootstrap

## Decision
Initialize `/Users/user/Documents/bro-scanner` as a public GitHub repository (`LTY526/bro-scanner`) on `main` with the vetted prototype as its baseline commit, `.gitignore` excluding build/IPA artifacts, `scripts/check.sh` for simulator verification, `docs/decisions/` and `docs/specs/` for `engineering-loop-skills`, and `#if DEBUG` gating for prototype sample-scan controls.

## Why
The prototype was verified on physical hardware without Git version control or an automated verification script, and exposed sample-scan helpers whenever `VNDocumentCameraViewController.isSupported` was false. Establishing `origin/main`, issue labels (`ready`, `in-progress`, `blocked`), and `scripts/check.sh` enables repeatable PR-driven engineering (`planning` -> `build`) for all subsequent tasks.

## Alternatives considered
- **Private GitHub repository** — rejected per user decision (`D01: public`).
- **Start from an empty repo and rebuild prototype from scratch** — unnecessary duplication of already device-tested prototype code.

## Consequences
- `LTY526/bro-scanner` is publicly readable on GitHub; secrets and unsigned `.ipa` binaries stay out of Git via `.gitignore`.
- Every subsequent task (`T02`–`T06`) can publish reviewed ADRs/specs to `origin/main` and run cleanly through Issue -> PR -> squash merge.
