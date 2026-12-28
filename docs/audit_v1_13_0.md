# V1.13.0 audit

This audit covers the standalone app. Existing production sessions, workbooks, and live carousel content are not used for automated tests.

| Finding | Correction | Evidence |
| --- | --- | --- |
| Full-update publication authorized only a prefix of the carousel list | Capture and compare the complete verified list, including all extras; reject inventory changes after every move | Regression changes extra rails between staging/publication and verifies no publish is submitted |
| Selected rails were moved to the bottom before promotion | Plan direct adjacent swaps while moving only selected rails and preserving the relative order of all unselected rails | 2,400 cases checked against an independent inversion-count oracle; measured 161 old clicks versus one new click for a nearby move, with equal final order |
| Known aliases were ignored during missing-title searches | Expand aliases before catalog lookup on both platforms; keep the original requested name in reporting | WHC resolves to When Hope Calls through the catalog-add path |
| Browser normalization discarded non-ASCII characters while readers retained them | Use canonical Unicode normalization and retain letters/numbers in all three implementations | Distinct La Niña/La Nia catalog results and composed/decomposed accents |
| Territory warnings before Remove became part of title names | Strip the exact known availability warning independently of control order | Synthetic browser fixture covers the warning before Remove |
| Mac range/name edits and Electron mode changes could leave an old publish draft active | Wire all scope controls, invalidate immediately on range input, synchronize scope before Run, and clear drafts on manual navigation | Native control notifications and Electron IPC/UI regression tests |
| Changing Electron scope erased report entries while keeping the old log | Invalidate only publication authorization; retain the prior report until a new run | Report statuses/entries survive scope edits |
| Titles-only completion claimed storefront order was kept after reporting an unexpected change | Retain a run-level order warning and show review-required completion status | Verified save plus order-change regression |
| A partial Overview render could be mistaken for the actual position during titles-only saves | Wait for a settled named carousel snapshot before opening/scheduling, and compare a settled full list after saving | Partial-render regression still saves at the real position; snapshot polls now read the DOM once per poll rather than once per expected name |\n| A malformed cell reference could overflow native column arithmetic | Validate Excel reference/row/column bounds before conversion on both platforms | A 1,000-letter reference is rejected without crashing; XFD1048576 remains valid |
| Native unzip stderr could fill an unread pipe | Send unused stderr to the null device; ensure child cleanup on read failures; enforce total XML/entry limits | Reader regressions and source review |
| Column A position 1 could be submitted during content scheduling | Reject positions outside 2–1000 before opening content editors, plus a separate browser-side check | Position-1 regression verifies no editor is opened and no save occurs |

The app still preserves every existing title, reports unresolved titles individually, continues after recoverable per-carousel failures, and requires a separate final storefront publication confirmation. A failed full-list or preservation check blocks saving/publishing that draft.

Local checks include the production dependency audit and both embedded browser implementations. The existing checked release pipeline remains responsible for platform-specific installed-package tests, metadata validation, published installer hashes, and Sweet Suite manifest deployment.

The planner comparison runs the previous committed engine and the candidate against the same 83-row synthetic storefront. These are click counts, not claimed wall-clock benchmarks. Browser tests use fixtures; a supervised production run remains the way to confirm behavior against a newly changed Slate UI.
