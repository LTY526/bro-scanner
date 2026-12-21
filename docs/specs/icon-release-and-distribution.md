# icon-release-and-distribution

Source masterplan: `/Users/user/Documents/bro-scanner-plan/tasks/T06-icon-release-and-distribution.md` (`R01`, `R14`, `R15`).

## Goal
Add a 1024×1024 Indigo app icon, reproducible unsigned Release IPA and SideStore (`bro-apps-repo`) publishing scripts, and a showcase `README.md` with Dark Mode and Light Mode screenshots matching `bro-finance`.

## Acceptance criteria
- [ ] `AppIcon.appiconset` contains a valid 1024×1024 opaque Indigo PNG (`bro-scanner.png`) referenced in `Contents.json` and compiled cleanly into `Assets.car` with zero `actool` warnings.
- [ ] `scripts/build-ipa.sh` builds a zero-warning Release `iphoneos` binary (`CODE_SIGNING_ALLOWED=NO`), packages `dist/bro-scanner-<version>-unsigned.ipa`, and prints payload listing and SHA-256.
- [ ] `scripts/publish-sidestore.sh` invokes `/Users/user/Documents/bro-apps-repo/scripts/publish-app.py` with `bro-scanner`'s IPA, icon, metadata, `#4338CA` Indigo tint, and `utilities` category, and succeeds with `--dry-run`.
- [ ] `README.md` matches `bro-finance`'s showcase layout (centered icon, badges, Key Features, collapsible Dark Mode & Light Mode screenshots under `docs/screenshots/`, SideStore installation, Documentation, Contributing, Credits).
- [ ] `./scripts/check.sh` passes both `BroScannerTests` and `BroScannerUITests` with zero failures and zero warnings.

## Scope-out
- App Store Connect signing / TestFlight submission.
- Live `bro-apps-repo` push (performed as the final release step after T06 merges to `main`).
