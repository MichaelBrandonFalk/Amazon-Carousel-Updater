# V1.16.0

- Accept a single catalog result even when its displayed name differs; select the newest release year when several results are available.
- Retry empty searches with punctuation / short-prefix cleanup, leading-article removal, then one and two trailing words removed. Skip and report any still-missing title while saving the other verified matches.
- Resolve duplicate pinned display names by the selected ASIN’s rendered catalog identity. Verify complete edition inventory and order before saving and after reopening.
- Offset all parsed positions by one when the sheet starts at 1, preserving gaps and leaving the uploaded workbook unchanged. Top 10 stays first.
- Preserve keyboard-generated clicks needed to complete real Slate drops while continuing to block pointer and wheel interference during a move.
- Complete a deferred drop animation with normal page scrolling, then verify the whole list. Never synthesize a drop event or rewrite page order; retry only a completed, unchanged drop.
- Wait for drag scrolling to settle before dropping; retry a no-op drop at most twice, only after verifying the complete title and identity inventory is unchanged. Preserve position gaps in final storefront staging.
- Include requested titles, search terms, selected editions, release years, and carousel outcomes in the readable local report.
- Preserve local sign-in options, package identities, existing titles, safe failure recovery, and the checked cross-platform release pipeline.

Validation: unit, native workbook and browser, and Electron browser regressions cover search fallback, newest-year choice, duplicate editions, partial saves, and position offsets. Platform installer tests remain mandatory release gates.

# V1.15.0

- Clear the prior run’s log, report scope, results, and publication authorization when loading another workbook or changing worksheets. Reset native progress and title-step state too.
- Preserve the selected scope when starting a new targeted run, while retaining the existing behavior that scope edits alone keep the previous report available.
- Read both old and current save-log formats in the text-report converter, prefer explicit workbook/sheet headers, and handle Windows CRLF headers correctly.
- Add native and Electron UI regressions for worksheet changes and unit regressions for report reset, targeted scope, and report conversion.

Validation: 64 unit tests plus native workbook and embedded-browser tests. Existing installed-package tests, version metadata, public checksum checks, and Sweet Suite manifest gates remain required. Tests use synthetic data; no live Amazon save or publish is part of this recheck.

## V1.14.0

- Resolve multiple existing seasons deterministically: prefer a unique Season 1; if only later seasons are pinned, search the catalog rather than arbitrarily selecting the first season. Preserve a single existing season and never substitute an explicitly requested season.
- Report duplicate pinned matches per title and continue updating other matched titles in the carousel.
- Reject invalid shared-string references and ambiguous required spreadsheet headers consistently on Mac, Windows, and Linux.
- Enforce the minimum row count requested by storefront snapshot verification instead of accepting an incomplete stable page after timeout.
- Skip title-move calls for slots already correct while retaining complete inventory/order validation before saving and after reopening.

Validation: 60 unit tests, native workbook tests, and synthetic embedded-browser regressions. The checked release pipeline also tests installed Windows and Linux packages on both Mint bases and verifies final package metadata and public checksums. No live Slate saves are part of this audit.

## V1.13.0

- Verify the complete storefront order and inventory after each arrow move and again before publication, including extra carousels.
- Replace selected-carousel bottom-of-list detours with a minimum-adjacent-swap planner that moves only selected rails. A measured nearby-move regression drops from 161 arrows to one, with identical final order.
- Apply known workbook aliases to new catalog searches as well as existing pinned-title matching. Preserve the original requested title in reports.
- Normalize Unicode consistently across the workbook reader, browser, and Mac app; distinguish accented and non-Latin titles.
- Ignore the known territory-availability warning whether it appears before or after the Remove control.
- Invalidate stale Publish drafts when editing ranges, choosing another carousel/mode, or navigating manually. Synchronize typed ranges before Run and retain the previous report when changing scope.
- Protect Top 10 by rejecting content scheduling at position 1 before opening the editor, with an independent browser-side guard.
- Report unexpected storefront changes after titles-only saves accurately; do not claim order preservation after a failed check.
- Reject invalid/out-of-range workbook cell references before arithmetic overflow, bound native workbook XML reads, and prevent unzip stderr pipe deadlocks.
- Preserve Sweet Suite metadata, manifest verification, existing installer identities, local-only sign-in/report data, and all existing release smoke-test gates.

Validation: 54 unit tests, including 2,400 reorder-planner cases, plus native Mac and Electron synthetic browser regressions. Release requires installed-package tests on Windows and the Ubuntu 22.04/24.04 bases used by Mint 21/22. No live Slate saves or publication are part of this audit.

## V1.12.0

- Integrate with Sweet Suite Desktop using exact app ID amazon-carousel-updater and a public root sweet-suite-release.json manifest.
- Use canonical VERSION 1.12.0 across Mac bundle versions, Windows executable/uninstall metadata, DEB metadata, and local app-version.json sidecars. Retain existing bundle ID, NSIS GUID, DEB name, and executable names.
- Verify metadata and architecture from the final Mac ZIP and installed Windows/Linux packages. Preserve all existing browser/workbook smoke tests, including installed-package checks on both Mint bases.
- Bind metadata verification to final installer hashes and publish a checked sweet-suite-builds.json release asset. Generate the site manifest only after fetching and hashing actual live public installer bytes.
- Validate schema, direct public HTTPS URLs, exact SHA-256, independent platform versions, and package identities. Preserve existing release assets unchanged.
- Use a unique Pages artifact name per workflow attempt to avoid duplicate-artifact failures on job reruns.

Validation: unit/manifest tests, native Mac archive checks and browser tests; Windows and Linux installed-package metadata and smoke tests are required by the checked release workflow. No live Slate saves or publishes are part of validation.

## V1.11

V1.10 passed preflight but was not published: its release was cancelled to incorporate the requested selected-position default. Its tag is retained; no existing release was overwritten.

- Continue after a failed title move, preservation check, or individual carousel operation. Record its title/step and outcome, discard its unsaved draft using a fresh Overview, and process the remaining carousels. Never save a failed preservation check or resubmit an uncertain save.
- Skip missing or ambiguous carousels individually rather than aborting the workbook. Wait briefly for the Overview list to settle before deciding a match is missing. Keep Top 10 uniquely first.
- Add targeted updates: Column A ranges (`5-10`), lists (`5,7,10`), a single position, or one carousel by name. Reject invalid selections before any browser changes.
- Targeted Full Update uses the selected sheet positions by default. Unchecking Use sheet positions for selected carousels keeps current storefront positions instead. Targeted Order Only moves selected carousels while preserving all unselected relative order and leaving title content untouched.
- Show unselected, skipped, failed, partial, and unverified outcomes in the table and local report. Include Column A scope and the affected title/step in the report's Other issues table. Reset scope when changing worksheets.
- Retain no-removal rules, title-by-title skips, Season 1 matching, local-only sign-in/report data, and separate final order publication confirmation. Stop or failed recovery still halts safely.

Validation: 40 unit tests; native Mac and Electron synthetic browser tests for both reorder failure paths, missing carousel continuation, targeted content saves, and selected-only up/down controls; native normal/minimum control bounds. Packaged Windows and both Linux Mint Ubuntu bases gate release publication. Direct Mac visual inspection was unavailable; no production Slate save or publication was submitted for this release.

## V1.9

- Replace the plain-text export with an offline readable HTML report. Put titles not added first, with their carousel, sheet position, reason, and carousel outcome. Separate other failures and Season 1 selections; keep the technical log collapsed.
- Include a one-click Excel-compatible CSV download of the skipped-title table. Escape workbook content and neutralize spreadsheet formula prefixes.
- Track skipped titles, Season 1 selections, and failures as structured report entries instead of reconstructing future reports from log sentences.
- When no unique exact catalog match exists for a broad series name, accept exactly one matching Season 1 result. Prefer existing pinned matches and unique exact matches. Reject ambiguous Season 1 results, different series names, other seasons, and episodes. Report each fallback explicitly.
- Preserve partial updates, all existing titles, local-only authentication/report data, and separate publication confirmation.

Validation: unit tests, native Mac and Electron synthetic browser tests for fallback precedence/ambiguity and HTML export; private rendering and CSV checks using the previous operator report. The supplied workbook is also checked in the local no-save workflow before release. Packaged-platform CI gates public downloads.

## V1.8

- Read the actual ordinal element separately from rendered title text. CSS spacing can leave the ordinal and title concatenated; title digits must be preserved.
- Wait for the requested editor name and settled rows rather than accepting an initial Untitled carousel shell or the previous editor during navigation.
- Begin runs on a newly loaded Overview document and clear per-run logs, discarding previous unsaved page/drag state while retaining the optional local sign-in session.
- Add a Mac File-menu workbook test that exercises additions/reordering without submitting saves. Save and publish commands are blocked, final drafts are discarded, and reports distinguish draft verification from saves.
- Add inline ordinal/title fixture markup, delayed editor identity, numeric title, fresh-document, and save-blocking regressions.
- Skip missing titles individually and update the matched subset in workbook order, preserving the complete existing inventory. Report partial saves and leave zero-match carousels unchanged.
- Wait for Slate's new reorder-success message before reloading, verify the entire persisted order across bounded read-only observations, and never automatically resubmit a publish.
- Add partial-update, failed-addition, zero-match, unknown-publish, stale-read, and publish-delayed-beyond-eight-seconds regressions.

Validation: 24 unit tests and native Mac/Electron synthetic browser tests, including a publish delayed beyond eight seconds. Local operator-authorized testing with the supplied workbook verified live partial carousel saves after reopening and a single final storefront publish after a fresh reload. Windows/Linux distributions require packaged-app CI checks before release. No workbook, account data, private screenshots, or run reports are committed.

## V1.7

- Read pinned-title names from the rendered row rather than detached-clone textContent, which can include hidden decorations.
- Exclude Slate's trailing Remove control and out-of-window availability warning, and normalize display whitespace. Warnings changing during a drag no longer masquerade as changes to the title inventory.
- Add the expected/actual row counts and first differing slot/title to every failed per-move full-list check, including the error path that was still generic in V1.6.
- Retain complete inventory, duplicate-count, remaining-title-order, and before-save/after-save verification. Genuine changed titles still fail closed.
- Add Mac and Electron regression coverage where an unrelated row gains an availability warning and hidden decoration after a successful drop. The unchanged V1.6 reader fails this fixture; the corrected reader passes. Also test a genuinely changed title and its exact error detail.

Validation: synthetic workbook and browser tests on supported package platforms. No live Slate save or publish. The production V1.6 drop was confirmed via Slate's accessibility announcement; its original expected array was not retained, so the exact live comparison mismatch cannot be recovered from that run.

## V1.6

- Wait for settled title lists before taking the original inventory and validating content.
- Verify the complete expected list after every drop, including duplicate counts and the order of all other titles, rather than accepting only the moved title reaching its slot.
- Require the announced destination after each keyboard arrow. Scrolling and row animation no longer count as successful movement.
- Block pointer clicks and wheel input inside Slate while a title move is active; restore interaction after success, cancellation, or failure. Stop remains available outside the Slate pane.
- Replace the generic order/preservation error with the exact leading slot, missing/extra title copies, or first remaining-title mismatch. Reports stay local.
- Add native Mac and Electron regression coverage for temporary tail-list changes during drop rendering and detailed validation failures.

Validation: synthetic browser fixtures and workbook checks; no live Slate save or publish. This release hardens known timing weaknesses and improves diagnosis. The reported V1.5 preservation failure could not be conclusively attributed because V1.5 did not record its original list or failing condition.

## V1.5

- Prefer drag-handle attributes on the row itself before checking nested handles. Never fall back to an arbitrary nested button, which might be Remove.
- Add native Mac and Electron regression coverage for a draggable row containing a focusable Remove control, in addition to lost-focus protection.
- Validate the universal Mac package on the supported Intel Mac runner; Apple Silicon is also tested locally.
- Includes V1.4's reliable browser input, Publish/Overview navigation fixes, non-blocking unresolved-title reporting, and opt-in local remembered sign-in.

Validation: synthetic browser tests exercise both row and nested-handle layouts without any Remove activation. No live Slate saves are performed by the tests; the operator should retry using V1.5 rather than V1.4.

## V1.4

- Replace JavaScript-created drag keys with native browser input on Mac, Windows, and Linux. Target the actual drag handle, wait for each move, and verify the dropped title order before saving.
- Check focus before every drag key; refuse input if it could hit another control such as Remove.
- Recognize enabled carousel Publish controls implemented as buttons, links, or input controls, including accessible labels.
- Return explicitly to Overview from the saved editor record, and recover safely when a retry begins inside an editor. Do not resubmit a save to work around a navigation timeout.
- Continue past missing/ambiguous titles and catalog lookup/selection failures. Report the affected title/carousel without saving it; continue with remaining safe carousels.
- Add opt-in Remember sign-in and Forget sign-in. Amazon sessions stay in local browser storage only; passwords are never recorded. Enabling it restarts the browser, so sign in once after enabling. Amazon can still request MFA or reauthentication.
- Update Electron within the existing major version and patch the workbook XML dependency.
- Move Mac CI to the supported macOS 15 runner; the distributed native app still targets macOS 12 and newer.
- Expand regression tests to reject untrusted keys, use nested handles and delayed drag/drop, divert focus toward Remove, exercise Publish markup variants and saved-editor landings, and continue updates after an unresolved rail.

Validation: synthetic workbook and embedded-browser tests on all supported build targets. These changes address the supplied error reports; production Slate still requires an operator-supervised retry. No real account credentials or private weekly sheets are part of this release.

## V1.3

V1.3 is the first published Windows/Linux release. V1.2 was a validation-only tag: its Windows release version check rejected CRLF line endings, so no release or site deployment was published. This release uses a shared, tested newline-independent validator and LF source checkout rules.

- Add a standalone Windows 10/11 x64 installer and a Linux Mint 21/22 amd64 `.deb` package.
- Keep the native universal Mac app and share the existing Slate browser driver across platforms.
- Preserve Full Update/Order Only behavior, Top 10 first, no removals, unresolved-title skips, Column A scheduling positions, and separate storefront publish confirmation.
- Keep remote Amazon content sandboxed, isolated from file access, and in an in-memory sign-in session.
- Add per-platform downloads and install instructions to the public GitHub Pages site; preserve historical downloads.
- Require Windows packaged-app tests and installed Linux package tests on both Mint Ubuntu bases before publishing any release. Deploy the site only after release assets exist.

Validation: automated workbook, preservation, publishing, isolation, and synthetic browser tests. Linux tests use Ubuntu 22.04/24.04, not a full Mint desktop. A supervised production Slate test is still required on each platform. The Windows installer is unsigned; the Mac app is not notarized. Production dependency audit passes; the packager has a development-only moderate logging dependency advisory noted in README.

## V1.1

- Move the public download page to GitHub Pages; retire ChatGPT Sites deployment configuration.
- Use the supplied carousel artwork for the Mac app icon, app header, website logo, and browser favicon.
- Rebuild icon sizes from the canonical artwork for every Mac build.
- Preserve V1.0 downloads and the existing carousel update behavior.

Validation: synthetic workbook tests and embedded-browser workflow test. The app remains a preview, ad-hoc signed and not Apple-notarized. A supervised real storefront run is still required.

## V1.0

Initial preview release of the standalone Amazon Carousel Updater for macOS 12+ (Apple Silicon and Intel).

- Native Mac window with its own private Slate browser.
- Local `.xlsx` import and visible weekly worksheet selection.
- Full Update and Order Only modes.
- Title pinnings and collection-style lists; add/reorder with no removals.
- Exact-match catalog searches, reported series aliases, and unresolved-title skips.
- Content saves through Schedule with workbook positions.
- Separate Publish Order confirmation and saved-order verification after reload.
- In-memory reports with optional local export.

Validation: synthetic workbook tests and an embedded-browser workflow test. Live Amazon sign-in and a supervised real storefront run in this native wrapper remain to be validated. The binary is ad-hoc signed and not Apple-notarized.
