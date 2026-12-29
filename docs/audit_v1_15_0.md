# V1.15.0 Amazon app recheck

This recheck is limited to Amazon Carousel Updater. No Blender or separate Codex skill changes are included, and no live Amazon saves are submitted.

The V1.14.0 baseline passed all 60 existing unit tests. New regressions reproduced two report problems:

| Finding | Fix | Regression |
| --- | --- | --- |
| Loading another workbook or choosing another sheet cleared result rows while retaining the prior log and run scope; native progress could remain at 100% | Reset the report log, scope, result state, and staged publication together. Native also resets visible progress and title-step fields | Engine reset test and actual worksheet-change action tests in both native and Electron self-tests |
| Text conversion expected the old “Column A position” log format and omitted explicit Workbook/Sheet headers | Support both save-log formats, explicit headers, and CRLF | Old-format regression retained; current-format and CRLF tests added |

A separate regression checks that reset does not erase the scope of a new targeted run. Existing tests continue checking that editing a scope alone preserves the preceding report while invalidating publication authorization.

Validation includes 64 unit tests, native workbook tests, native and Electron synthetic browser scenarios, and the unchanged platform release gates. Browser fixtures exercise additions, title preservation, missing-title continuation, failed-carousel recovery, selected positions, and reload-verified publication without a second submission on uncertain outcomes.

The existing November workbook path is not available locally. Synthetic scenarios do not prove compatibility with every future change to the live Slate interface; no production-storefront verification is claimed.
