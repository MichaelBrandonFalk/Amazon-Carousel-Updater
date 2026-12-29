# V1.14.0 audit

This audit changes only the standalone app. It does not modify the Codex skill or submit live Slate changes.

| Reproduced finding | Fix | Verification |
| --- | --- | --- |
| A worksheet series matched the first pinned season even when several seasons existed | Prefer unique pinned Season 1; otherwise search the catalog for a unique match. Keep a single existing season. Duplicate exact or Season 1 pins are reported per title | Unit tests on both implementations; a partial-carousel test proves other titles still save; catalog test adds Season 1 while retaining later seasons |
| Invalid shared-string references became blanks on Electron or literal index numbers on Mac | Reject missing, negative, fractional, or out-of-range references | Synthetic XLSX cases on both readers |
| Duplicate Position or Rail Name headers silently selected a column; Mac dictionary order could vary | Reject ambiguous required headers | Synthetic duplicate-header workbook on both readers |
| Overview snapshots swallowed a minimum-row-count timeout and returned an incomplete stable list | Enforce the requested minimum count before returning | Real embedded-browser regression in Electron and WebKit |
| Partially correct title lists made unnecessary browser round trips for correct target slots | Simulate the intended promotions locally and call the browser only for actual moves | Unit regression: one move instead of three commands, with both final and reopened preservation checks retained |

60 Node unit tests pass. Native pure tests cover workbook parsing and pinned-season resolution. Synthetic browser tests cover complete-list timeout behavior alongside the existing title preservation, recovery, input-focus, scheduling, publication, and reload tests. Final release is gated by the existing cross-platform installed-package workflow.

The November workbook previously referenced in this conversation is no longer present locally. This audit uses synthetic fixtures and does not claim validation against the current live Amazon UI or that workbook.
