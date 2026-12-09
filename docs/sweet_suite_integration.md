# Sweet Suite Desktop integration

- App ID: **amazon-carousel-updater**
- Name: Amazon Carousel Updater
- Manifest: https://michaelbrandonfalk.github.io/Amazon-Carousel-Updater/sweet-suite-release.json
- Download page: https://michaelbrandonfalk.github.io/Amazon-Carousel-Updater/
- Canonical release source: VERSION (1.12.0); next minor release 1.13.0.
- Edition: one app; no variant field is needed.

## Installed identity and detection

| Platform | Stable installed identity | Installed name / executable | Version metadata |
| --- | --- | --- | --- |
| macOS universal | CFBundleIdentifier = com.mbf.amazoncarouselupdater | Amazon Carousel Updater V1.12.0.app; executable Contents/MacOS/CarouselUpdater | CFBundleShortVersionString and CFBundleVersion: 1.12.0 |
| Windows x64 NSIS | GUID 2392c4a5-1d82-5a17-b6ce-56fed1155818; AppUserModelID com.mbf.amazoncarouselupdater | Uninstall DisplayName Amazon Carousel Updater 1.12.0; executable amazon-carousel-updater.exe | Uninstall DisplayVersion: 1.12.0; executable ProductVersion: 1.12.0.0 (zero-padded native representation) |
| Linux Mint amd64 DEB | Package amazon-carousel-updater | Desktop name Amazon Carousel Updater; executable amazon-carousel-updater | DEB Version and installed dpkg version: 1.12.0 (no Debian revision currently added) |

The Windows check accepts only the canonical three-part version or that exact version padded with a fourth zero; it rejects other numeric revisions. The sidecar and manifest always use the canonical three-part version.

Windows uses the existing per-user NSIS identity, now explicitly pinned to the same UUID v5 that prior electron-builder versions derived from the unchanged app ID. Its uninstall key is `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\2392c4a5-1d82-5a17-b6ce-56fed1155818`. The installer has never used an MSI ProductCode. No identifiers or executable names were renamed.

## Legacy aliases

Recognize Amazon Carousel Updater, versioned Mac bundle/display names such as Amazon Carousel Updater V1.11, and Windows uninstall names such as Amazon Carousel Updater 1.11.0. Mac CFBundleIdentifier, Windows NSIS GUID/AppUserModelID, Linux package name, and executable names remain stable across these releases.

The exact public V1.11 Mac ZIP was inspected: both Mac bundle version fields contain 1.11, not canonical three-part 1.11.0. Existing legacy metadata is not rewritten. Sweet Suite may normalize a detected two-part legacy Mac version to three parts in its own reader. Windows/Linux public V1.11 used npm package version 1.11.0; V1.12.0 introduces explicit installed-metadata validation across all platforms. Historical release bytes remain unchanged.

## Portable / installed layout

All new packages carry the local JSON `{"appId":"amazon-carousel-updater","version":"1.12.0"}` beside the executable:

- Mac ZIP: `Amazon Carousel Updater V1.12.0.app/Contents/MacOS/app-version.json`. This is inside the signed app bundle, adjacent to CarouselUpdater, not beside the outer .app directory.
- Windows installed NSIS app: `<install folder>\app-version.json`, beside amazon-carousel-updater.exe. There is no separate portable Windows ZIP/EXE distribution.
- Linux installed DEB: `/opt/Amazon Carousel Updater/app-version.json`, beside amazon-carousel-updater. `/usr/bin/amazon-carousel-updater` resolves to that executable. There is no AppImage/tarball distribution.

New Mac builds are detectable through Info.plist even when merely extracted from the ZIP. New Windows and Linux installed builds are detectable through native OS metadata; the sidecar also identifies their unpacked application directories. Legacy builds have OS metadata but no promised sidecar. The Codex skill is a separate project, not a desktop package alias.

## Checked release process

1. Advance VERSION with `python3 scripts/new_version.py 1.13.0`. It synchronizes package.json and package-lock.json; the validator rejects competing versions and 0.0.0.
2. Preserve the existing workbook/browser smoke tests. Verify final archive or installed metadata on Mac, Windows, and Ubuntu 22.04/24.04 (the Mint 21/22 bases).
3. Upload package metadata reports with their exact installer SHA-256 values. Before publishing, verify the installer bytes still match those reports.
4. Publish new versioned installers, SHA256SUMS.txt, and sweet-suite-builds.json after every gate passes. Never replace old assets.
5. The Pages workflow reads eligible public release reports and retains the highest version independently for each OS/architecture/format/edition. It downloads the actual public installer bytes again, checks HTTP success, schema, installed-version evidence, and exact SHA-256, then writes the manifest and deploys the site. Any failure blocks this deployment, preserving the prior public site.

The three listed builds are Mac universal/zip, Windows x64/exe, and Linux x64/deb. Universal means a verified arm64+x86_64 Mach-O executable. Manifest versions are stored on each record. The site manifest is generated during deployment rather than checked in with speculative URLs or checksums. The public build report and Actions logs retain versioned verification evidence.

Tests use synthetic workbook/browser data. No sign-in data, production workbook, or private run report is included. Sweet Suite's reader is intentionally implemented in its own repository; this app does not install Sweet Suite or implement its own updater.
