import AppKit
import WebKit

extension AppController {
    func runBrowserSelfTest() async {
        do {
            logs = ["Previous workbook title"]; logView.string = logs[0]; runScope = "Column A: 5-10"; progress.doubleValue = 100
            reportEntries = [["kind": "issue", "carousel": "Previous"]]; stagedOrder = [reservedRail]
            sheetChanged()
            guard logs.isEmpty, logView.string.isEmpty, runScope == "All carousels", progress.doubleValue == 0, reportEntries.isEmpty, stagedOrder == nil else { throw AppFailure("Worksheet change retained a previous run report") }
            stagedOrder = [reservedRail]; updateControls()
            scopePositions.stringValue = "2"
            controlTextDidChange(Notification(name: Notification.Name("NSControlTextDidChangeNotification"), object: scopePositions))
            guard stagedOrder == nil, !publishButton.isEnabled else { throw AppFailure("Editing positions left an old publish draft active") }
            stagedOrder = [reservedRail]
            guard let action = scopeCarousel.action else { throw AppFailure("Carousel selection change is not wired") }
            _ = scopeCarousel.sendAction(action, to: scopeCarousel.target)
            guard stagedOrder == nil else { throw AppFailure("Changing selected carousel left an old publish draft active") }
            guard let fixture = Bundle.main.url(forResource: "slate_fixture", withExtension: "html") else { throw AppFailure("Missing synthetic fixture") }
            webView.loadFileURL(fixture, allowingReadAccessTo: fixture.deletingLastPathComponent())
            _ = try await waitForState("overview")
            _ = try await webView.evaluateJavaScript("renderCatalogLookup()")
            let joined = try await call("catalogLookup", ["asin": "B000000103"])
            guard joined["key"] as? String == "amzn1.dv.gti.00000000-0000-4000-8000-000000000103" else { throw AppFailure("Rendered ASIN to GTI lookup failed") }
            _ = try await webView.evaluateJavaScript("history.replaceState({},'',location.pathname);renderOverview()")
            guard moveSelected.state == .on else { throw AppFailure("Selected positions must default on") }
            scopePopup.selectItem(at: 1); scopeChanged()
            let normalSize = window.frame.size
            for size in [normalSize, window.minSize] {
                window.setContentSize(NSSize(width: size.width, height: size.height))
                window.contentView?.layoutSubtreeIfNeeded()
                guard let root = window.contentView else { throw AppFailure("Missing window content") }
                for control in [scopePopup, scopePositions, moveSelected, startButton, publishButton] as [NSView] {
                    let bounds = control.convert(control.bounds, to: root)
                    guard root.bounds.contains(bounds), bounds.height >= 14 else { throw AppFailure("Targeted update control is clipped: \(control)") }
                }
            }
            window.setContentSize(normalSize); scopePopup.selectItem(at: 0); scopeChanged()
            _ = try await webView.evaluateJavaScript("window.fixtureAvailabilityNote=true;window.fixtureAvailabilityBeforeRemove=true;window.fixtureDropCount=1;renderEditor('Romance')")
            let notePins = try await call("pins")["pins"] as? [String] ?? []
            guard notePins.contains("Existing B"), !notePins.contains(where: { $0.contains("Note:") }) else { throw AppFailure("Availability warning before Remove became part of the title") }
            let unicode = try await call("search", ["title": "La Niña"])
            guard (unicode["matches"] as? [[String: Any]])?.count == 1, (unicode["matches"] as? [[String: Any]])?.first?["title"] as? String == "La Niña" else { throw AppFailure("Unicode catalog names were conflated") }
            _ = try await webView.evaluateJavaScript("window.fixtureAvailabilityNote=false;window.fixtureAvailabilityBeforeRemove=false;window.fixtureDropCount=0;renderOverview()")
            let snapshotCount = (try await call("order")["order"] as? [String] ?? []).count
            do { _ = try await call("overviewSnapshot", ["minimumRows": snapshotCount + 1]); throw AppFailure("Incomplete snapshot was accepted") }
            catch { guard error.localizedDescription.contains("Incomplete storefront list") else { throw error } }
            let originalScopeOrder = try await call("order")["order"] as? [String] ?? []
            _ = try await stageSelectedOrder([Rail(position: originalScopeOrder.count, name: "Romance", titles: [], dynamic: false)])
            _ = try await stageSelectedOrder([Rail(position: 2, name: "Romance", titles: [], dynamic: false)])
            guard (try await call("order")["order"] as? [String]) == originalScopeOrder else { throw AppFailure("Selected-only up/down moves changed other rails") }
            let originalDocument = try await call("state")["documentID"] as? String
            try await freshOverview()
            guard try await call("state")["documentID"] as? String != originalDocument else { throw AppFailure("Fresh-run navigation reused the old page") }
            testOnly = true
            var saveBlocked = false
            do { _ = try await call("publishCarousel") }
            catch { saveBlocked = error.localizedDescription.contains("Saving is blocked") }
            testOnly = false
            guard saveBlocked else { throw AppFailure("Workbook test mode did not block saves") }
            _ = try await webView.evaluateJavaScript("renderEditor('Romance')")
            for (requested, expected) in [("Model Builder", "Model Builder: The Story"), ("Synthetic Book", "Synthetic Book"), ("VT: Little Ones Can Do Big Things Too!", "Little Ones Can Do Big Things Too"), ("The Two Synthetic Thieves", "Two Synthetic Thieves"), ("Christmas Wrapped in Loe", "Christmas Wrapped in Love"), ("The Redemption of Hnery Myers", "The Redemption of Henry Example")] {
                let result = try await call("search", ["title": requested])
                let match = (result["matches"] as? [[String: Any]])?.first
                guard match?["title"] as? String == expected else { throw AppFailure("Search fallback failed: \(requested)") }
                if requested == "Synthetic Book", match?["year"] as? Int != 2025 { throw AppFailure("Newest edition was not selected") }
            }
            _ = try await webView.evaluateJavaScript("window.fixtureOriginalPins=data.pins.Romance;data.pins.Romance=['Synthetic Book','Existing A','Synthetic Book','Existing B','Existing C'];data.pinKeys={Romance:['synthetic-book-old','Existing A','synthetic-book-new','Existing B','Existing C']};renderEditor('Romance')")
            let duplicateSearch = try await call("search", ["title": "Synthetic Book"])
            let asin = (duplicateSearch["matches"] as? [[String: Any]])!.first!["asin"] as! String
            let identity = try await call("lookupCatalogIdentity", ["asin": asin])
            let duplicateBefore = try await call("pins")
            _ = try await call("moveTitle", ["title": "Synthetic Book", "key": identity["key"]!, "position": 0])
            let duplicateCheck = try await call("titleCheck", ["before": duplicateBefore["pins"]!, "targets": ["Synthetic Book"], "beforeKeys": duplicateBefore["keys"]!, "targetKeys": [identity["key"]!]])
            guard duplicateCheck["ok"] as? Bool == true else { throw AppFailure("Duplicate catalog edition move failed") }
            _ = try await webView.evaluateJavaScript("data.pins.Romance=window.fixtureOriginalPins;delete data.pinKeys;renderEditor('Romance')")
            _ = try await webView.evaluateJavaScript("window.fixtureIgnoreNextDrop=true")
            _ = try await call("moveTitle", ["title": "Existing A", "position": 1])
            let retryPins = try await call("pins")["pins"] as? [String] ?? []
            guard retryPins[1] == "Existing A" else { throw AppFailure("Unchanged no-op drop was not safely retried") }
            _ = try await webView.evaluateJavaScript("renderEditor('Romance')")
            _ = try await webView.evaluateJavaScript("window.fixtureWaitForScrollDrop=true")
            _ = try await call("moveTitle", ["title": "Existing A", "position": 1])
            let scrollPins = try await call("pins")["pins"] as? [String] ?? []
            guard scrollPins[1] == "Existing A" else { throw AppFailure("Deferred drop did not finish on scroll") }
            _ = try await webView.evaluateJavaScript("renderEditor('Romance')")
            let seasonResult = try await call("search", ["title": "Seasoned Show"])
            guard seasonResult["matchType"] as? String == "season1", (seasonResult["matches"] as? [[String: Any]])?.first?["title"] as? String == "Seasoned Show - Season 1" else { throw AppFailure("Unique Season 1 fallback did not resolve") }
            _ = try await call("choose", ["title": "Seasoned Show - Season 1"])
            let exactResult = try await call("search", ["title": "Exact Show"])
            guard exactResult["matchType"] as? String == "exact" else { throw AppFailure("Exact title did not take precedence") }
            let ambiguous = try await call("search", ["title": "Ambiguous Show"])
            guard (ambiguous["matches"] as? [[String: Any]])?.isEmpty == true else { throw AppFailure("Ambiguous Season 1 was accepted") }
            let explicit = try await call("search", ["title": "Seasoned Show Season 3"])
            guard (explicit["matches"] as? [[String: Any]])?.isEmpty == true else { throw AppFailure("Explicit season was silently substituted") }
            _ = try await webView.evaluateJavaScript("window.fixtureNumericOriginal=data.pins['Faith Favorites'];data.pins['Faith Favorites']=['5,000 Synthetic Stars','2026','Alpha','Beta','Gamma','Delta'];renderEditor('Faith Favorites')")
            let numericPins = try await call("pins")["pins"] as? [String] ?? []
            guard Array(numericPins.prefix(2)) == ["5,000 Synthetic Stars", "2026"] else { throw AppFailure("Numeric title names lost their leading digits") }
            _ = try await call("moveTitle", ["title": "5,000 Synthetic Stars", "position": 1])
            _ = try await webView.evaluateJavaScript("data.pins['Faith Favorites']=window.fixtureNumericOriginal;renderOverview()")
            guard !webView.configuration.websiteDataStore.isPersistent else { throw AppFailure("Tests must use a private browser session") }
            _ = try await webView.evaluateJavaScript("window.fixtureRowHandle=true;window.fixtureTransientDrop=true;window.fixtureAvailabilityNote=true;renderEditor('Romance')")
            _ = try await call("prepareTitleMove", ["title": "Existing A", "position": 1])
            guard (try await webView.evaluateJavaScript("document.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,deltaY:100}))")) as? Bool == false else { throw AppFailure("Wheel input was not blocked during a move") }
            let keyboardClick = try await webView.evaluateJavaScript("document.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true,detail:0}))") as? Bool
            let pointerClick = try await webView.evaluateJavaScript("document.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true,detail:1}))") as? Bool
            guard keyboardClick == true, pointerClick == false else { throw AppFailure("Input guard blocked keyboard completion or allowed pointer clicks during a move") }
            _ = try await call("endTitleMove")
            guard (try await webView.evaluateJavaScript("document.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,deltaY:100}))")) as? Bool == true else { throw AppFailure("Input was not restored after a move") }
            _ = try await call("moveTitle", ["title": "Existing A", "position": 1])
            guard (try await webView.evaluateJavaScript("window.fixtureTransientCount > 0")) as? Bool == true else { throw AppFailure("Delayed full-list rendering was not exercised") }
            let baseline = try await call("pins")["pins"] as? [String] ?? []
            guard baseline.contains("Existing B") else { throw AppFailure("Availability warning or hidden decoration became part of the title") }
            let valid = try await call("titleCheck", ["before": baseline, "targets": Array(baseline.prefix(2))])
            guard valid["ok"] as? Bool == true else { throw AppFailure("Stable title list failed validation") }
            let invalid = try await call("titleCheck", ["before": baseline + ["Missing synthetic title"], "targets": ["Wrong synthetic title"]])
            guard invalid["ok"] as? Bool == false, (invalid["detail"] as? String ?? "").contains("missing titles/copies: Missing synthetic title") else { throw AppFailure("Missing-title diagnostics did not verify") }
            _ = try await webView.evaluateJavaScript("window.fixtureTransientDrop=false")
            _ = try await webView.evaluateJavaScript("window.fixtureCorruptDrop=true")
            var corruptionRejected = false
            do { _ = try await call("moveTitle", ["title": "Existing A", "position": 0]) }
            catch { corruptionRejected = error.localizedDescription.contains("first difference at slot") && error.localizedDescription.contains("Unexpected synthetic title") }
            guard corruptionRejected else { throw AppFailure("Changed title was not rejected with a precise row diagnostic") }
            _ = try await webView.evaluateJavaScript("window.fixtureCorruptDrop=false;renderEditor('Romance')")
            guard (try await webView.evaluateJavaScript("window.fixtureRemoveAttempts || 0")) as? Int == 0 else { throw AppFailure("A nested Remove button was selected instead of the drag handle") }
            _ = try await webView.evaluateJavaScript("window.fixtureRowHandle=false")
            _ = try await webView.evaluateJavaScript("renderEditor('Romance');window.fixtureStealFocus=true")
            var focusProtected = false
            do { _ = try await call("moveTitle", ["title": "Existing A", "position": 1]) }
            catch { focusProtected = error.localizedDescription.contains("Focus left") }
            guard focusProtected, (try await webView.evaluateJavaScript("window.fixtureRemoveAttempts || 0")) as? Int == 0 else { throw AppFailure("Lost keyboard focus was not safely rejected") }
            _ = try await webView.evaluateJavaScript("window.fixtureStealFocus=false;renderOverview()")
            let romance = Rail(position: 2, name: "Romance", titles: ["Target One", "Target Two", "Target Three", "Target Four", "Target Five", "Target Six"], dynamic: false)
            let collection = Rail(position: 3, name: "Faith Favorites", titles: ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta"], dynamic: false)
            let unresolvedRail = Rail(position: 4, name: "Unresolved rail", titles: ["Three", "Missing Catalog Title", "One"], dynamic: false)
            let broken = Rail(position: 2, name: "Romance", titles: ["Target Three", "Target Two"], dynamic: false)
            let absent = Rail(position: 4, name: "Absent carousel", titles: ["Any title"], dynamic: false)
            sheets = [RailSheet(name: "Recovery test", rails: [broken, absent, collection])]
            sheetPopup.removeAllItems(); sheetPopup.addItem(withTitle: "Recovery test"); sheetChanged()
            _ = try await webView.evaluateJavaScript("localStorage.setItem('fixtureFailMoveFor','Romance')")
            beginUpdate(testOnly: true)
            await currentTask?.value
            guard statuses["Romance"] == "Not saved: error", statuses["Absent carousel"] == "Skipped: missing carousel", statuses["Faith Favorites"] == "Draft verified" else { throw AppFailure("Carousel failure or missing rail stopped the remaining workbook") }
            guard reportEntries.contains(where: { ($0["carousel"] as? String) == "Romance" && ($0["title"] as? String) == "Target Three" }) else { throw AppFailure("Failed title was not reported") }
            guard (try await webView.evaluateJavaScript("data.saved.length")) as? Int == 0 else { throw AppFailure("Failed or no-save carousel was saved") }
            _ = try await webView.evaluateJavaScript("localStorage.removeItem('fixtureFailMoveFor')")
            sheets = [RailSheet(name: "Synthetic weekly sheet", rails: [romance, collection, unresolvedRail])]
            workbookName = "synthetic-workbook.xlsx"; fileLabel.stringValue = workbookName
            sheetPopup.removeAllItems(); sheetPopup.addItem(withTitle: "Synthetic weekly sheet"); table.reloadData()
            try await updateContent(unresolvedRail)
            _ = try await webView.evaluateJavaScript("renderEditor('Romance')")
            try await returnToOverview()
            try await updateContent(romance)
            try await updateContent(collection)
            guard completedRails == 3, unresolved.count == 1 else { throw AppFailure("Expected three verified saves including one partial update") }
            guard (try await webView.evaluateJavaScript("window.fixtureTrustedKeys > 0")) as? Bool == true else { throw AppFailure("Title moves did not use native browser keyboard input") }
            let target = try await stageOrder([reservedRail, "Romance", "Faith Favorites", "Unresolved rail"])
            _ = try await webView.evaluateJavaScript("window.fixturePublishDelay=9000")
            _ = try await call("publishStorefront")
            webView.reload()
            try await pause(500)
            let saved = try await waitForState("overview")
            guard (saved["order"] as? [String] ?? []) == target else { throw AppFailure("Published order did not persist in fixture") }
            let checkData = try await webView.evaluateJavaScript("JSON.stringify({saved:data.saved,inclusions:document.querySelectorAll('.title-inclusions').length,published:data.published})") as? String ?? ""
            let checkedPayload = try JSONSerialization.jsonObject(with: Data(checkData.utf8)) as? [String: Any] ?? [:]
            let scheduled = checkedPayload["saved"] as? [[String: Any]] ?? []
            guard checkedPayload["published"] as? Int == 1, Set(scheduled.compactMap { $0["position"] as? Int }) == Set([2,3,4]) else { throw AppFailure("Scheduling positions or publish count did not verify") }
            guard preservesExtras(before: ["A", "B", "B"], after: ["C", "A", "B", "B"], targets: ["C"]), !preservesExtras(before: ["A", "B", "B"], after: ["C", "A", "B"], targets: ["C"]) else { throw AppFailure("Duplicate-title preservation check failed") }
            let html = try htmlReport()
            guard html.contains("Titles not added"), html.contains("Missing Catalog Title"), html.contains("Season 1 selections") else { throw AppFailure("Readable HTML report did not include skipped-title detail") }
            scopeCarousel.removeAllItems(); scopeCarousel.addItems(withTitles: sheets[0].rails.map(\.name)); scopeCarousel.selectItem(withTitle: "Faith Favorites"); scopePopup.selectItem(at: 2); moveSelected.state = .off; mode.selectedSegment = 0
            _ = try await webView.evaluateJavaScript("[data.pins['Faith Favorites'][0],data.pins['Faith Favorites'][1]]=[data.pins['Faith Favorites'][1],data.pins['Faith Favorites'][0]];persist();localStorage.setItem('beforeTargetedOrder',JSON.stringify(data.order))")
            beginUpdate(testOnly: false); await currentTask?.value
            guard completedRails == 1, stagedOrder == nil, statuses["Romance"] == "Not selected" else { throw AppFailure("Targeted update processed an unselected carousel or staged a full reorder") }
            guard (try await webView.evaluateJavaScript("JSON.stringify(data.order)===localStorage.getItem('beforeTargetedOrder')")) as? Bool == true else { throw AppFailure("Targeted titles-only update changed the storefront order") }
            guard (try await webView.evaluateJavaScript("data.saved[data.saved.length-1].position")) as? Int == 3 else { throw AppFailure("Targeted title save did not retain its current position") }
            let saveCount = try await webView.evaluateJavaScript("data.saved.length") as? Int ?? 0
            testOnly = true; preservePositions = false
            try await updateContent(Rail(position: 2, name: "Romance", titles: ["WHC"], dynamic: false))
            guard (try await webView.evaluateJavaScript("window.fixtureSearches.includes('When Hope Calls')")) as? Bool == true else { throw AppFailure("Workbook alias was not used for catalog lookup") }
            guard (try await webView.evaluateJavaScript("data.saved.length")) as? Int == saveCount else { throw AppFailure("Alias draft test saved content") }
            testOnly = false; try await freshOverview()
            table.reloadData()
            progress.doubleValue = 100; statusLabel.stringValue = "Self-test passed • saves, preservation, search, ordering"
            log("SELF-TEST PASS: query + collection editors, exact search/add, keyboard reorder, original-title preservation, unresolved-title skip, Column A positions, publish and reload.")
            print("SELF-TEST PASS")
            updateControls()
            if !CommandLine.arguments.contains("--keep-open") { NSApp.terminate(nil) }
        } catch {
            print("SELF-TEST FAIL: \(error.localizedDescription)")
            statusLabel.stringValue = "Self-test failed"; log(error.localizedDescription)
            if !CommandLine.arguments.contains("--keep-open") { exit(1) }
        }
    }
}
