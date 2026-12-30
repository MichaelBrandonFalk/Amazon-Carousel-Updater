import AppKit
import WebKit
import UniformTypeIdentifiers

let defaultStorefront = "https://slate.amazon.com/merchandising/ui/amzn1.dv.channel.8356bff5-1b7d-403a-a116-5ae64b5cfe14.US/storefront/overview"
let reservedRail = "Top 10 in the U.S."

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var table = NSTableView()
    var fileLabel = NSTextField(wrappingLabelWithString: "No workbook selected")
    var sheetPopup = NSPopUpButton()
    var mode = NSSegmentedControl(labels: ["Full Update", "Order Only"], trackingMode: .selectOne, target: nil, action: nil)
    var scopePopup = NSPopUpButton()
    var scopePositions = NSTextField(string: "")
    var scopeCarousel = NSPopUpButton()
    var moveSelected = NSButton(checkboxWithTitle: "Use sheet positions for selected carousels", target: nil, action: nil)
    var scopeHint = NSTextField(wrappingLabelWithString: "")
    var preservePositions = false
    var positionIssue = false
    var runScope = "All carousels"
    var startButton = NSButton()
    var stopButton = NSButton()
    var publishButton = NSButton()
    var importButton = NSButton()
    var openButton = NSButton()
    var settingsButton = NSButton()
    var rememberButton = NSButton()
    var browserToolbar: NSStackView!
    var rememberSignIn: Bool { !selfTest && UserDefaults.standard.bool(forKey: "rememberAmazonSignIn") }
    var sessionLabel = NSTextField(labelWithString: "Open Slate to sign in")
    var statusLabel = NSTextField(wrappingLabelWithString: "Select your weekly workbook")
    var logView = NSTextView()
    var progress = NSProgressIndicator()
    var sheets: [RailSheet] = []
    var selectedSheet: RailSheet? { sheets.indices.contains(sheetPopup.indexOfSelectedItem) ? sheets[sheetPopup.indexOfSelectedItem] : nil }
    var statuses: [String: String] = [:]
    var workbookName = ""
    var logs: [String] = []
    var reportEntries: [[String: Any]] = []
    var activeCarousel = ""
    var contentPhase = ""
    var activeTitle = ""
    var busy = false
    var cancelled = false
    var stagedOrder: [String]?
    var completedRails = 0
    var verifiedDrafts = 0
    var unresolved: [String] = []
    var currentTask: Task<Void, Never>?
    var identityCache: [String: [String: Any]] = [:]
    var driver = ""
    var selfTest = CommandLine.arguments.contains("--self-test")
    var testOnly = false
    var storefront: String {
        if selfTest { return "https://fixture.invalid/storefront/overview" }
        return UserDefaults.standard.string(forKey: "storefrontURL") ?? defaultStorefront
    }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let scriptURL = Bundle.main.url(forResource: "slate_driver", withExtension: "js") else { throw AppFailure("The app is missing its browser driver. Download a fresh release.") }
            guard let policyURL = Bundle.main.url(forResource: "catalog_matching", withExtension: "js") else { throw AppFailure("The app is missing its catalog policy.") }
            driver = try String(contentsOf: policyURL, encoding: .utf8) + "\n" + String(contentsOf: scriptURL, encoding: .utf8)
            buildMenus()
            if let logoURL = Bundle.main.url(forResource: "app-logo", withExtension: "png"), let logo = NSImage(contentsOf: logoURL) {
                NSApp.applicationIconImage = logo
            }
            buildWindow()
            NSApp.activate(ignoringOtherApps: true)
            if selfTest {
                Task { await runBrowserSelfTest() }
            } else {
                let arguments = CommandLine.arguments
                if let index = arguments.firstIndex(of: "--workbook"), arguments.indices.contains(index + 1) { loadWorkbook(URL(fileURLWithPath: arguments[index + 1])) }
                openSlate()
            }
        } catch { showError(error); NSApp.terminate(nil) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func application(_ application: NSApplication, open urls: [URL]) { if let url = urls.first { loadWorkbook(url) } }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard busy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit during an update?"
        alert.informativeText = "Carousel saves already submitted to Amazon cannot be undone by quitting. The current save may still finish."
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "Quit")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func buildMenus() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Amazon Carousel Updater", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Amazon Carousel Updater", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let fileItem = NSMenuItem(), fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open Workbook…", action: #selector(chooseWorkbook), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Export Run Report…", action: #selector(exportReport), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Test Workbook Without Saving", action: #selector(testWorkbook), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Forget Amazon Sign-In…", action: #selector(forgetSignIn), keyEquivalent: "")
        fileItem.submenu = fileMenu; menu.addItem(fileItem)
        let editItem = NSMenuItem(), editMenu = NSMenu(title: "Edit")
        for (title, selector, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        editItem.submenu = editMenu; menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    func makeButton(_ title: String, symbol: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageLeading
        button.toolTip = title
        return button
    }

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1420, height: 900), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Amazon Carousel Updater V\(version)"
        window.minSize = NSSize(width: 1100, height: 720)
        window.center()
        let root = NSView(); window.contentView = root
        let sidebar = NSStackView()
        sidebar.orientation = .vertical; sidebar.alignment = .leading; sidebar.spacing = 9
        sidebar.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sidebar)
        let heading = NSTextField(labelWithString: "Amazon Carousel Updater")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        let brand = NSStackView(); brand.spacing = 10; brand.alignment = .centerY
        if let logoURL = Bundle.main.url(forResource: "app-logo", withExtension: "png"), let logo = NSImage(contentsOf: logoURL) {
            let logoView = NSImageView(image: logo)
            logoView.imageScaling = .scaleProportionallyUpOrDown
            logoView.widthAnchor.constraint(equalToConstant: 44).isActive = true
            logoView.heightAnchor.constraint(equalToConstant: 44).isActive = true
            brand.addArrangedSubview(logoView)
        }
        brand.addArrangedSubview(heading)
        sidebar.addArrangedSubview(brand)
        let versionLabel = NSTextField(labelWithString: "V\(version)  •  Pure Flix / Amazon Slate")
        versionLabel.font = .systemFont(ofSize: 11); versionLabel.textColor = .secondaryLabelColor
        sidebar.addArrangedSubview(versionLabel)
        importButton = makeButton("Choose Workbook…", symbol: "doc.badge.plus", action: #selector(chooseWorkbook))
        sidebar.addArrangedSubview(importButton)
        fileLabel.font = .systemFont(ofSize: 12); fileLabel.maximumNumberOfLines = 2; sidebar.addArrangedSubview(fileLabel)
        sheetPopup.target = self; sheetPopup.action = #selector(sheetChanged)
        sheetPopup.addItem(withTitle: "No worksheet"); sheetPopup.isEnabled = false
        sidebar.addArrangedSubview(sheetPopup)
        mode.selectedSegment = 0; mode.target = self; mode.action = #selector(scopeChanged); sidebar.addArrangedSubview(mode)
        scopePopup.addItems(withTitles: ["All carousels", "Column A positions", "One carousel"])
        scopePopup.target = self; scopePopup.action = #selector(scopeChanged)
        scopePositions.placeholderString = "5-10 or 5,7,10"; scopePositions.setAccessibilityLabel("Column A positions"); scopePositions.delegate = self
        scopeCarousel.setAccessibilityLabel("Choose one carousel"); scopeCarousel.target = self; scopeCarousel.action = #selector(scopeChanged)
        moveSelected.target = self; moveSelected.action = #selector(scopeChanged); moveSelected.font = .systemFont(ofSize: 11); moveSelected.state = .on
        let scopeBox = NSStackView(views: [scopePopup, scopePositions, scopeCarousel, moveSelected]); scopeBox.orientation = .vertical; scopeBox.alignment = .leading; scopeBox.spacing = 5; scopeBox.detachesHiddenViews = true
        sidebar.addArrangedSubview(scopeBox)
        let timing = scopeHint
        timing.font = .systemFont(ofSize: 11); timing.textColor = .secondaryLabelColor
        sidebar.addArrangedSubview(timing)
        table.headerView = NSTableHeaderView()
        for (id, title, width) in [("position", "A", 28.0), ("name", "Carousel", 176.0), ("status", "Status", 115.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id)); col.title = title; col.width = width; table.addTableColumn(col)
        }
        table.rowHeight = 29; table.usesAlternatingRowBackgroundColors = true; table.dataSource = self; table.delegate = self
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let tableScroll = NSScrollView(); tableScroll.documentView = table; tableScroll.hasVerticalScroller = true; tableScroll.borderType = .bezelBorder
        sidebar.addArrangedSubview(tableScroll)
        tableScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 170).isActive = true
        let tableHeight = tableScroll.heightAnchor.constraint(equalToConstant: 240); tableHeight.priority = .defaultHigh; tableHeight.isActive = true
        let actions = NSStackView(); actions.spacing = 8
        startButton = makeButton("Run Update", symbol: "play.fill", action: #selector(startUpdate))
        stopButton = makeButton("Stop", symbol: "stop.fill", action: #selector(stopUpdate)); stopButton.isEnabled = false
        actions.addArrangedSubview(startButton); actions.addArrangedSubview(stopButton); sidebar.addArrangedSubview(actions)
        publishButton = makeButton("Publish Order…", symbol: "icloud.and.arrow.up", action: #selector(publishOrder)); publishButton.isEnabled = false
        sidebar.addArrangedSubview(publishButton)
        progress.style = .bar; progress.isIndeterminate = false; progress.minValue = 0; progress.maxValue = 100; sidebar.addArrangedSubview(progress)
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium); statusLabel.maximumNumberOfLines = 3; sidebar.addArrangedSubview(statusLabel)
        logView.isEditable = false; logView.isSelectable = true; logView.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        logView.textContainerInset = NSSize(width: 8, height: 8)
        let logScroll = NSScrollView(); logScroll.documentView = logView; logScroll.hasVerticalScroller = true; logScroll.borderType = .bezelBorder
        sidebar.addArrangedSubview(logScroll); logScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 90).isActive = true
        let export = makeButton("Export Report…", symbol: "square.and.arrow.up", action: #selector(exportReport)); sidebar.addArrangedSubview(export)
        let browserPanel = NSView(); browserPanel.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(browserPanel)
        let toolbar = NSStackView(); toolbar.spacing = 8; toolbar.translatesAutoresizingMaskIntoConstraints = false
        browserToolbar = toolbar
        openButton = makeButton("Open Slate", symbol: "globe", action: #selector(openSlate))
        settingsButton = makeButton("Storefront…", symbol: "gearshape", action: #selector(setStorefront))
        toolbar.addArrangedSubview(openButton)
        let back = makeButton("", symbol: "chevron.left", action: #selector(goBack)); back.toolTip = "Back"
        toolbar.addArrangedSubview(back)
        let refresh = makeButton("", symbol: "arrow.clockwise", action: #selector(refreshPage)); refresh.toolTip = "Reload"
        toolbar.addArrangedSubview(refresh)
        rememberButton = NSButton(checkboxWithTitle: "Remember sign-in", target: self, action: #selector(toggleRememberSignIn))
        rememberButton.state = rememberSignIn ? .on : .off
        rememberButton.toolTip = "Keep the Amazon session on this Mac. This app never records your password."
        toolbar.addArrangedSubview(rememberButton)
        sessionLabel.font = .systemFont(ofSize: 11); sessionLabel.textColor = .secondaryLabelColor
        sessionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toolbar.addArrangedSubview(sessionLabel); toolbar.addArrangedSubview(settingsButton)
        browserPanel.addSubview(toolbar)
        webView = makeBrowser()
        webView.translatesAutoresizingMaskIntoConstraints = false; browserPanel.addSubview(webView)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor), sidebar.topAnchor.constraint(equalTo: root.topAnchor), sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor), sidebar.widthAnchor.constraint(equalToConstant: 390),
            browserPanel.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor), browserPanel.trailingAnchor.constraint(equalTo: root.trailingAnchor), browserPanel.topAnchor.constraint(equalTo: root.topAnchor), browserPanel.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            toolbar.leadingAnchor.constraint(equalTo: browserPanel.leadingAnchor, constant: 12), toolbar.trailingAnchor.constraint(equalTo: browserPanel.trailingAnchor, constant: -12), toolbar.topAnchor.constraint(equalTo: browserPanel.topAnchor, constant: 12), toolbar.heightAnchor.constraint(equalToConstant: 32),
            webView.leadingAnchor.constraint(equalTo: browserPanel.leadingAnchor), webView.trailingAnchor.constraint(equalTo: browserPanel.trailingAnchor), webView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12), webView.bottomAnchor.constraint(equalTo: browserPanel.bottomAnchor)
        ])
        for item in [fileLabel, sheetPopup, mode, scopeBox, timing, tableScroll, progress, statusLabel, logScroll] { item.widthAnchor.constraint(equalTo: sidebar.widthAnchor, constant: -36).isActive = true }
        for item in [scopePopup, scopePositions, scopeCarousel] { item.widthAnchor.constraint(equalTo: scopeBox.widthAnchor).isActive = true }
        window.makeKeyAndOrderFront(nil)
        updateControls()
    }

    func makeBrowser() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = rememberSignIn ? .default() : .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let browser = WKWebView(frame: .zero, configuration: config)
        browser.navigationDelegate = self; browser.uiDelegate = self
        return browser
    }
    func replaceBrowser() {
        guard let parent = webView.superview else { return }
        webView.stopLoading(); webView.removeFromSuperview()
        webView = makeBrowser(); webView.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: parent.leadingAnchor), webView.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            webView.topAnchor.constraint(equalTo: browserToolbar.bottomAnchor, constant: 12), webView.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
        stagedOrder = nil; rememberButton.state = rememberSignIn ? .on : .off
        updateControls(); openSlate()
    }
    @objc func toggleRememberSignIn() {
        guard !busy, !selfTest else { rememberButton.state = rememberSignIn ? .on : .off; return }
        if rememberButton.state == .off { forgetSignIn(); return }
        let alert = NSAlert(); alert.messageText = "Remember Amazon sign-in on this Mac?"
        alert.informativeText = "Amazon session data will stay in this app's local WebKit storage until you forget it. This app does not record your password or send session data to GitHub. Use only on a trusted computer. The browser will restart; sign in once in the remembered browser. Unsaved drafts will be discarded. Amazon may still request sign-in or MFA later."
        alert.addButton(withTitle: "Remember Sign-In"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { rememberButton.state = .off; return }
        UserDefaults.standard.set(true, forKey: "rememberAmazonSignIn"); replaceBrowser()
        statusLabel.stringValue = "Sign in once • session will be remembered"
    }
    @objc func forgetSignIn() {
        guard !busy, !selfTest else { return }
        let alert = NSAlert(); alert.messageText = "Forget Amazon sign-in on this Mac?"
        alert.informativeText = "Delete this app's saved website data and start a private session. Unsaved drafts will be discarded. Saved Amazon carousel changes will not be undone."
        alert.addButton(withTitle: "Forget Sign-In"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { rememberButton.state = rememberSignIn ? .on : .off; return }
        busy = true; updateControls()
        UserDefaults.standard.set(false, forKey: "rememberAmazonSignIn")
        replaceBrowser()
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) { [weak self] in
            guard let self = self else { return }
            self.busy = false; self.updateControls(); self.openSlate()
            self.statusLabel.stringValue = "Saved sign-in cleared • private session"
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { selectedSheet?.rails.count ?? 0 }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let rail = selectedSheet?.rails[row] else { return nil }
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11)
        switch tableColumn?.identifier.rawValue {
        case "position": label.stringValue = String(rail.position)
        case "name": label.stringValue = rail.name
        default:
            label.stringValue = statuses[rail.name] ?? (rail.skipContent ? "Order only" : "\(rail.titles.count) titles")
            if label.stringValue.hasPrefix("Saved") || label.stringValue.hasPrefix("Already correct") { label.textColor = .systemGreen }
            if label.stringValue.hasPrefix("Not saved") || label.stringValue.hasPrefix("Skipped:") || label.stringValue == "Save not verified" { label.textColor = .systemRed }
        }
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = rail.titles.joined(separator: "\n")
        if let reason = reportEntries.last(where: { $0["carousel"] as? String == rail.name && $0["kind"] as? String == "issue" })?["reason"] as? String { label.toolTip = reason + "\n\n" + (label.toolTip ?? "") }
        return label
    }

    @objc func chooseWorkbook() {
        guard !busy else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]; panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { response in if response == .OK, let url = panel.url { self.loadWorkbook(url) } }
    }
    func loadWorkbook(_ url: URL) {
        guard !busy else { return }
        do {
            let values = try WorkbookReader(url: url).sheets()
            sheets = values; workbookName = url.lastPathComponent
            fileLabel.stringValue = workbookName
            sheetPopup.removeAllItems(); sheetPopup.addItems(withTitles: values.map(\.name)); sheetPopup.isEnabled = true
            sheetChanged()
            log("Loaded \(workbookName). Workbook cells are used only as data.")
        } catch { showError(error) }
    }
    @objc func sheetChanged() {
        logs = []; logView.string = ""; runScope = "All carousels"; progress.doubleValue = 0
        contentPhase = ""; activeTitle = ""; positionIssue = false
        statuses = [:]; stagedOrder = nil; completedRails = 0; verifiedDrafts = 0; unresolved = []
        reportEntries = []; activeCarousel = ""
        scopePopup.selectItem(at: 0); scopePositions.stringValue = ""; moveSelected.state = .on
        scopeCarousel.removeAllItems(); scopeCarousel.addItems(withTitles: selectedSheet?.rails.map(\.name) ?? [])
        table.reloadData(); statusLabel.stringValue = "\(selectedSheet?.rails.count ?? 0) rails • Top 10 stays first"
        updateControls()
    }
    @objc func openSlate() { guard !busy, let url = URL(string: storefront) else { return }; scopeChanged(); webView.load(URLRequest(url: url)) }
    @objc func goBack() { if !busy { scopeChanged(); webView.goBack() } }
    @objc func refreshPage() { if !busy { scopeChanged(); webView.reload() } }
    @objc func setStorefront() {
        guard !busy else { return }
        let alert = NSAlert(); alert.messageText = "Slate storefront"
        let field = NSTextField(string: storefront); field.frame = NSRect(x: 0, y: 0, width: 580, height: 24)
        alert.accessoryView = field; alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            guard let url = URL(string: field.stringValue), url.scheme == "https", url.host == "slate.amazon.com", url.path.hasSuffix("/storefront/overview"), url.query == nil, url.fragment == nil, url.user == nil else { showError(AppFailure("Use an HTTPS slate.amazon.com storefront/overview URL.")); return }
            UserDefaults.standard.set(url.absoluteString, forKey: "storefrontURL"); stagedOrder = nil; updateControls(); openSlate()
        }
    }
    @objc func showAbout() { NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "Amazon Carousel Updater", .applicationVersion: "V\(version)", .credits: NSAttributedString(string: "Independent utility. Not affiliated with Amazon.\nStandalone AppKit + WebKit; no Codex or API key required.")]) }

    func updateControls() {
        startButton.isEnabled = !busy && selectedSheet != nil
        stopButton.isEnabled = busy
        importButton.isEnabled = !busy; sheetPopup.isEnabled = !busy && !sheets.isEmpty; mode.isEnabled = !busy
        openButton.isEnabled = !busy; settingsButton.isEnabled = !busy
        rememberButton.isEnabled = !busy && !selfTest
        publishButton.isEnabled = !busy && stagedOrder != nil
        scopePopup.isEnabled = !busy; scopePositions.isEnabled = !busy; scopeCarousel.isEnabled = !busy
        scopePositions.isHidden = scopePopup.indexOfSelectedItem != 1
        scopeCarousel.isHidden = scopePopup.indexOfSelectedItem != 2
        moveSelected.isHidden = scopePopup.indexOfSelectedItem == 0
        moveSelected.isEnabled = !busy && mode.selectedSegment == 0
        scopeHint.stringValue = scopePopup.indexOfSelectedItem == 0 ? "Content saves apply immediately. Publish Order applies the final storefront order." : (mode.selectedSegment == 1 ? "Only selected carousels move; unselected titles are untouched." : (moveSelected.state == .on ? "Selected contents update; Schedule uses Column A positions." : "Only selected titles change. Current storefront order is kept."))
    }
    func controlTextDidChange(_ notification: Notification) { if (notification.object as? NSTextField) === scopePositions { scopeChanged() } }
    @objc func scopeChanged() { stagedOrder = nil; updateControls() }
    func selectedScopeRails(_ rails: [Rail]) throws -> [Rail] {
        if scopePopup.indexOfSelectedItem == 0 { return rails }
        if scopePopup.indexOfSelectedItem == 1 { return try railsForPositions(scopePositions.stringValue, rails: rails) }
        guard let name = scopeCarousel.titleOfSelectedItem, let rail = rails.first(where: { $0.name == name }) else { throw AppFailure("Choose one carousel from the worksheet.") }
        return [rail]
    }
    func log(_ message: String) {
        logs.append(message)
        logView.string = logs.joined(separator: "\n")
        logView.scrollToEndOfDocument(nil)
    }
    func showError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "Update needs attention"; alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning; alert.addButton(withTitle: "OK"); alert.runModal()
    }
    func checkCancelled() throws { if cancelled { throw AppFailure("Stopped. Saves already submitted to Amazon remain applied.") } }
    func pause(_ milliseconds: UInt64) async throws { try checkCancelled(); try await Task.sleep(nanoseconds: milliseconds * 1_000_000); try checkCancelled() }

    func call(_ command: String, _ input: [String: Any] = [:]) async throws -> [String: Any] {
        if testOnly && ["publishCarousel", "schedule", "publishStorefront"].contains(command) { throw AppFailure("Saving is blocked during a workbook test.") }
        if command != "cancel" && command != "titleKeyTarget" && command != "endTitleMove" { try checkCancelled() }
        if command == "moveTitle" { return try await moveTitleWithNativeKeys(input) }
        guard selfTest || webView.url?.host == "slate.amazon.com" else { throw AppFailure("Sign in to Amazon in the app browser, then open the Slate storefront before running.") }
        if !selfTest, let target = URL(string: storefront) {
            let prefix = target.path.replacingOccurrences(of: "storefront/overview", with: "")
            guard webView.url?.path.hasPrefix(prefix) == true else { throw AppFailure("The browser is on a different storefront. Open the selected storefront before running.") }
        }
        if command == "lookupCatalogIdentity" {
            do { return try await lookupCatalogIdentity(input) }
            catch { let detail = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription; throw AppFailure("Catalog identity: \(detail)") }
        }
        let body = driver + "\nreturn JSON.stringify(await window.ACU[command](input));"
        let value: Any?
        do {
            value = try await webView.callAsyncJavaScript(body, arguments: ["command": command, "input": input], in: nil, contentWorld: .page)
        } catch {
            let detail = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
            throw AppFailure("\(command): \(detail)")
        }
        guard let json = value as? String, let data = json.data(using: .utf8), let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AppFailure("Slate returned an unreadable browser response.") }
        return result
    }
    func lookupCatalogIdentity(_ input: [String: Any]) async throws -> [String: Any] {
        guard let asin = input["asin"] as? String, asin.range(of: "^B[A-Z0-9]{9}$", options: .regularExpression) != nil else { throw AppFailure("Invalid catalog ASIN.") }
        if selfTest { return try await call("renderedCatalogIdentity", input) }
        if let cached = identityCache[asin] { return cached }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = webView.configuration.websiteDataStore
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let auxiliary = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: config)
        auxiliary.navigationDelegate = self
        defer { auxiliary.stopLoading(); auxiliary.navigationDelegate = nil }
        auxiliary.load(URLRequest(url: URL(string: "https://slate.amazon.com/catalog/titles")!))
        let deadline = Date().addingTimeInterval(40)
        var ready = false
        while Date() < deadline {
            try checkCancelled()
            if auxiliary.url?.host == "slate.amazon.com", !auxiliary.isLoading,
               (try? await auxiliary.evaluateJavaScript("!!document.querySelector('input[placeholder=\"Search for...\"]')")) as? Bool == true { ready = true; break }
            try await pause(250)
        }
        guard ready else { throw AppFailure("Catalog identity view did not finish loading.") }
        let body = driver + "\nreturn JSON.stringify(await window.ACU.catalogLookup(input));"
        guard let json = try await auxiliary.callAsyncJavaScript(body, arguments: ["input": input], in: nil, contentWorld: .page) as? String,
              let data = json.data(using: .utf8), let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let key = result["key"] as? String, !key.isEmpty else { throw AppFailure("Catalog identity did not verify.") }
        identityCache[asin] = result
        return result
    }
    func sendTitleKey(_ key: String, allowCancelled: Bool = false) async throws {
        if !allowCancelled { try checkCancelled() }
        guard try await call("titleKeyTarget")["safe"] as? Bool == true else { throw AppFailure("Focus left the title drag handle. No carousel was saved.") }
        guard selfTest || webView.url?.host == "slate.amazon.com" else { throw AppFailure("The Slate browser lost focus. No carousel was saved.") }
        let mapping: [String: (String, UInt16)] = ["Space": (" ", 49), "ArrowUp": ("\u{f700}", 126), "ArrowDown": ("\u{f701}", 125), "Escape": ("\u{1b}", 53)]
        guard let (characters, code) = mapping[key], let responder = window.firstResponder as? NSView,
              responder === webView || responder.isDescendant(of: webView) else { throw AppFailure("Focus left the Slate browser. No carousel was saved.") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { throw AppFailure("Cannot create browser keyboard input.") }
            window.sendEvent(event)
            if type == .keyDown { try await Task.sleep(nanoseconds: 40_000_000) }
        }
    }
    func moveTitleWithNativeKeys(_ input: [String: Any]) async throws -> [String: Any] {
        let original = try await call("pins")
        for attempt in 0..<3 {
            do { return try await titleMoveAttempt(input) }
            catch {
                try checkCancelled()
                let observed = try await call("pins")
                let unchanged = (observed["pins"] as? [String]) == (original["pins"] as? [String]) && (observed["keys"] as? [String]) == (original["keys"] as? [String])
                let message = try await call("state")["dragAnnouncement"] as? String ?? ""
                guard attempt < 2, unchanged, message.lowercased().contains("dropped"), error.localizedDescription.contains("Complete list did not verify") else { throw error }
                log("Retrying an uncommitted title move after verifying the complete list is unchanged (attempt \(attempt + 2)/3).")
                try await pause(800)
            }
        }
        throw AppFailure("Title move did not verify.")
    }
    func titleMoveAttempt(_ input: [String: Any]) async throws -> [String: Any] {
        window.makeFirstResponder(webView)
        let move = try await call("prepareTitleMove", input)
        guard let source = move["source"] as? Int, let target = move["position"] as? Int else { throw AppFailure("Cannot identify the title move.") }
        if source == target { return try await call("pins") }
        do {
            try await sendTitleKey("Space"); try await pause(350)
            for step in 1...abs(source - target) {
                let previous = try await call("titleDragState")
                try await sendTitleKey(source > target ? "ArrowUp" : "ArrowDown")
                _ = try await call("waitTitleStep", ["previous": previous, "position": source + (source > target ? -step : step)])
            }
            _ = try await call("readyTitleDrop")
            try await sendTitleKey("Space")
            return try await call("verifyTitleMove", input)
        } catch {
            try? await sendTitleKey("Escape", allowCancelled: true)
            _ = try? await call("endTitleMove")
            throw error
        }
    }
    func waitForState(_ flag: String, timeout: TimeInterval = 30) async throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try checkCancelled()
            if let state = try? await call("state"), state[flag] as? Bool == true { return state }
            try await pause(250)
        }
        throw AppFailure("Slate did not finish loading \(flag). Check the browser and retry.")
    }
    func openEditor(_ rail: Rail, prepared: Bool = false) async throws {
        _ = try await waitForState("overview")
        if !prepared { _ = try await call("overviewSnapshot", ["names": [reservedRail, rail.name]]) }
        _ = try await call("open", ["name": rail.name])
        let state = try await call("waitEditor", ["name": rail.name])
        let actualName = state["editorName"] as? String ?? ""
        guard normalized(actualName) == normalized(rail.name) else { throw AppFailure("Opened \(actualName), expected \(rail.name).") }
        _ = try await call("resume")
    }
    func returnToOverview() async throws {
        if try await call("state")["dialog"] as? Bool == true { throw AppFailure("A Slate dialog is still open. Finish or cancel it before retrying.") }
        let state = try await waitForState("navigationReady", timeout: 60)
        if state["overview"] as? Bool == true { return }
        _ = try await call("overview")
        _ = try await waitForState("overview")
    }

    func freshOverview() async throws {
        let previous = (try? await call("state"))?["documentID"] as? String
        if selfTest { webView.reload() }
        else if let url = URL(string: storefront) { webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)) }
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            try checkCancelled()
            if let state = try? await call("state"), state["documentID"] as? String != previous, state["overview"] as? Bool == true { return }
            try await pause(250)
        }
        throw AppFailure("Fresh Overview did not load. Sign in and retry.")
    }
    @objc func startUpdate() { beginUpdate(testOnly: false) }
    @objc func testWorkbook() { beginUpdate(testOnly: true) }
    func beginUpdate(testOnly: Bool) {
        guard !busy, let sheet = selectedSheet else { return }
        let selected: [Rail]
        do { selected = try selectedScopeRails(sheet.rails) } catch { showError(error); return }
        let targeted = scopePopup.indexOfSelectedItem != 0
        self.testOnly = testOnly
        let full = testOnly || mode.selectedSegment == 0
        preservePositions = targeted && full && moveSelected.state != .on
        runScope = targeted ? (scopePopup.indexOfSelectedItem == 1 ? "Column A: \(scopePositions.stringValue)" : "Carousel: \(selected.first?.name ?? "")") : "All carousels"
        if full && !testOnly && !selfTest {
            let alert = NSAlert(); alert.messageText = "Save carousel content to Amazon?"
            alert.informativeText = "Scope: \(runScope). Update \(selected.filter { !$0.skipContent }.count) eligible carousel lists from \(sheet.name). Existing titles are preserved. Each Schedule saves immediately. \(preservePositions ? "Current carousel positions will be kept; no storefront order draft will be staged." : "Final order changes have a separate Publish Order step.")"
            alert.addButton(withTitle: "Run Full Update"); alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        positionIssue = false
        busy = true; cancelled = false; stagedOrder = nil; completedRails = 0; verifiedDrafts = 0; unresolved = []; statuses = [:]
        logs = []; log("NEW RUN: \(testOnly ? "no-save test" : (full ? "full update" : "order only")) • \(workbookName)"); updateControls()
        reportEntries = []; activeCarousel = ""
        for rail in sheet.rails where !selected.contains(where: { $0.position == rail.position }) { statuses[rail.name] = "Not selected" }
        currentTask = Task {
            do {
                _ = try await call("resume")
                try await freshOverview()
                log(testOnly ? "TEST: fresh page loaded; all save and publish commands are blocked." : "Fresh Overview loaded; previous unsaved page state discarded.")
                let initial = try await waitForState("overview", timeout: 10)
                let initialOrder = initial["order"] as? [String] ?? []
                let available = try availableRails(selected, existing: (try await call("overviewSnapshot", ["names": [reservedRail] + selected.map(\.name)]))["order"] as? [String] ?? initialOrder)
                // Save content first: carousel scheduling may otherwise discard an Overview order draft.
                if full {
                    for (index, rail) in selected.enumerated() {
                        try checkCancelled()
                        statusLabel.stringValue = "\(index + 1)/\(selected.count): \(rail.name)"
                        activeCarousel = rail.name
                        if !available.contains(where: { $0.position == rail.position }) { /* Already reported; continue with identified rails. */ }
                        else if rail.skipContent { statuses[rail.name] = "Order only"; log("\(rail.name): content skipped.") }
                        else {
                            do { try await updateContent(rail) }
                            catch {
                                try await recoverCarousel(rail, error: error)
                            }
                        }
                        progress.doubleValue = Double(index + 1) / Double(selected.count) * 85
                        table.reloadData()
                    }
                }
                try await returnToOverview()
                let latest = try await call("overviewSnapshot", ["names": [reservedRail] + available.map(\.name)])
                let remaining = try availableRails(available, existing: latest["order"] as? [String] ?? [])
                var target = [reservedRail] + remaining.map(\.name)
                if targeted && !preservePositions { target = try await stageSelectedOrder(remaining) }
                if testOnly {
                    if !targeted { target = try await stageSelectedOrder(remaining) }
                    log(targeted ? "TEST VERIFIED: selected scope checked; no publish submitted." : "TEST VERIFIED: complete storefront carousel order, Top 10 first, and extra rails preserved; no publish submitted.")
                    try await freshOverview()
                    statusLabel.stringValue = "Test complete • \(verifiedDrafts) drafts verified • \(unresolved.count) unresolved • \(reportEntries.filter { $0["kind"] as? String == "issue" }.count) carousel issues"
                    log("TEST COMPLETE: no carousel or storefront saves were submitted; final unsaved draft discarded.")
                    progress.doubleValue = 100
                    busy = false; self.testOnly = false; table.reloadData(); updateControls(); return
                }
                try await returnToOverview()
                if !targeted { target = try await stageSelectedOrder(remaining) }
                let state = try await call("state")
                let pending = !preservePositions && state["publishEnabled"] as? Bool == true
                stagedOrder = pending ? target : nil
                progress.doubleValue = 100
                statusLabel.stringValue = preservePositions ? (positionIssue ? "Selected content complete • Review changed storefront order" : "Selected content complete • Storefront order kept") : (pending ? "Finished • Order ready to publish" : "Complete • Order already matches")
                let issues = reportEntries.filter { $0["kind"] as? String == "issue" }.count
                if issues > 0 { statusLabel.stringValue += " • \(issues) carousel issues" }
                if !unresolved.isEmpty { statusLabel.stringValue += " • \(unresolved.count) unresolved" }
                log(pending ? "Final order verified in the editor. Click Publish Order to apply it." : (positionIssue ? "Storefront order changed unexpectedly; review the report." : "No storefront order changes needed."))
            } catch {
                statusLabel.stringValue = cancelled ? "Stopped" : "Needs attention"
                reportEntries.append(["kind": "issue", "carousel": activeCarousel.isEmpty ? "Run" : activeCarousel, "reason": error.localizedDescription])
                log(error.localizedDescription)
                if !cancelled && !selfTest { showError(error) }
            }
            busy = false; self.testOnly = false; updateControls()
        }
    }

    func availableRails(_ rails: [Rail], existing: [String]) throws -> [Rail] {
        guard existing.filter({ normalized($0) == normalized(reservedRail) }).count == 1, normalized(existing.first ?? "") == normalized(reservedRail) else { throw AppFailure("Cannot verify Top 10 uniquely at position 1. No content has been changed.") }
        return rails.filter { rail in
            let count = existing.filter { normalized($0) == normalized(rail.name) }.count
            if count == 1 { return true }
            let status = count == 0 ? "Skipped: missing carousel" : "Skipped: ambiguous carousel"
            if statuses[rail.name] != status {
                statuses[rail.name] = status
                let reason = count == 0 ? "No existing carousel matches this name. Carousel skipped; remaining carousels will continue." : "Multiple existing carousels match this name. Carousel skipped; remaining carousels will continue."
                reportEntries.append(["kind": "issue", "position": rail.position, "carousel": rail.name, "reason": reason]); log("\(rail.name): \(reason)")
            }
            return false
        }
    }
    func recoverCarousel(_ rail: Rail, error: Error) async throws {
        try checkCancelled()
        let uncertain = ["publish", "schedule", "verify saved"].contains(contentPhase)
        let completed = contentPhase == "complete"
        statuses[rail.name] = completed ? "Saved; follow-up issue" : (uncertain ? "Save not verified" : "Not saved: error")
        let outcome = completed ? "Content was saved and verified; returning to a fresh Overview." : (uncertain ? "Save outcome not verified; it will not be resubmitted." : "This carousel was not saved.")
        let reason = "\(error.localizedDescription) \(outcome) Continuing with remaining carousels."
        reportEntries.append(["kind": "issue", "position": rail.position, "carousel": rail.name, "title": activeTitle, "reason": reason]); log("\(rail.name): \(reason)")
        try await freshOverview()
        contentPhase = ""
    }
    func updateContent(_ rail: Rail) async throws {
        contentPhase = "open"; activeTitle = ""
        let orderBefore = preservePositions ? (try await call("overviewSnapshot", ["names": [reservedRail, rail.name]])["order"] as? [String] ?? []) : nil
        let savePosition: Int
        if let orderBefore = orderBefore {
            guard let index = orderBefore.firstIndex(where: { normalized($0) == normalized(rail.name) }), index > 0 else { throw AppFailure("Cannot identify the current carousel position.") }
            savePosition = index + 1
        } else { savePosition = rail.position }
        guard savePosition >= 2, savePosition <= 1000 else { throw AppFailure("Position 1 is reserved for Top 10; use a valid carousel position from 2 to 1000.") }
        statuses[rail.name] = "Checking"; table.reloadData()
        try await openEditor(rail, prepared: orderBefore != nil)
        let snapshot = try await call("pins")
        let before = snapshot["pins"] as? [String] ?? []
        let keys = snapshot["keys"] as? [String] ?? []
        let beforeKeys: [String]? = keys.count == before.count && !keys.contains("") && Set(keys).count == keys.count ? keys : nil
        var workingKeys = beforeKeys
        var targetKeys: [String] = [], additionKeys: [String] = []
        var targets: [String] = []
        var additions: [String] = []
        var working = before
        let warningStart = unresolved.count
        for title in rail.titles {
            var existing: String? = nil
            var existingProblem = ""
            do { existing = try existingPinnedTitle(title, pins: working) }
            catch { existingProblem = error.localizedDescription }
            if let resolved = existing {
                if targets.contains(resolved) { try await unresolvedTitle(rail, title: title, detail: "duplicates an already matched title"); continue }
                targets.append(resolved)
                if let keys = workingKeys, let index = working.firstIndex(of: resolved) { targetKeys.append(keys[index]) }
                if normalized(resolved) != normalized(title) { log("\(rail.name): \(title) → \(resolved)") }
            } else {
                let result: [String: Any]
                do { result = try await call("search", ["title": canonicalTitle(title)]) }
                catch { try checkCancelled(); try await unresolvedTitle(rail, title: title, detail: error.localizedDescription); continue }
                let matches = result["matches"] as? [[String: Any]] ?? []
                guard matches.count == 1, let match = matches.first?["title"] as? String else {
                    try await unresolvedTitle(rail, title: title, detail: [existingProblem, result["reason"] as? String ?? "no unique catalog match"].filter { !$0.isEmpty }.joined(separator: "; ")); continue
                }
                let record = matches[0]
                if let query = result["query"] as? String {
                    reportEntries.append(["kind": "selection", "position": rail.position, "carousel": rail.name, "title": title, "resolved": match, "query": query, "year": record["year"] as? Int ?? 0, "asin": record["asin"] as? String ?? "", "reason": result["reason"] as? String ?? ""])
                    log("\(rail.name): catalog selected \(match) using “\(query)” — \(result["reason"] as? String ?? "catalog match").")
                }
                let pinned = working.indices.filter { normalized(working[$0]) == normalized(match) }
                var selectedKey = ""
                if pinned.count > 1 {
                    do {
                        guard workingKeys != nil else { throw AppFailure("Pinned catalog identities are unavailable") }
                        let identity = try await call("lookupCatalogIdentity", ["asin": record["asin"] as? String ?? ""])
                        guard let key = identity["key"] as? String, !key.isEmpty else { throw AppFailure("Catalog did not identify the selected ASIN") }
                        selectedKey = key
                    } catch { try checkCancelled(); try await unresolvedTitle(rail, title: title, detail: error.localizedDescription); continue }
                }
                let resolvedIndex = !selectedKey.isEmpty ? workingKeys?.firstIndex(of: selectedKey) : (pinned.count == 1 ? pinned.first : nil)
                if let index = resolvedIndex {
                    let resolved = working[index]
                    if workingKeys != nil ? targetKeys.contains(workingKeys![index]) : targets.contains(resolved) { try await unresolvedTitle(rail, title: title, detail: "duplicates an already matched title"); continue }
                    targets.append(resolved)
                    if let keys = workingKeys { targetKeys.append(keys[index]) }
                    continue
                }
                if targets.contains(match) { try await unresolvedTitle(rail, title: title, detail: "duplicates an already matched title"); continue }
                do { _ = try await call("choose", ["title": match, "asin": record["asin"] as? String ?? ""]) }
                catch {
                    try checkCancelled()
                    let observed = try await call("pins")["pins"] as? [String] ?? []
                    if observed == working { try await unresolvedTitle(rail, title: title, detail: error.localizedDescription); continue }
                    guard observed == working + [match] else { throw AppFailure("\(rail.name): uncertain title addition; no carousel was saved.") }
                }
                let observedSnapshot = try await call("pins")
                let observed = observedSnapshot["pins"] as? [String] ?? []
                guard observed == working + [match] else { throw AppFailure("\(rail.name): added title inventory did not verify; no carousel was saved.") }
                if let oldKeys = workingKeys {
                    let keys = observedSnapshot["keys"] as? [String] ?? []
                    guard keys.count == oldKeys.count + 1, Array(keys.dropLast()) == oldKeys, let key = keys.last, !key.isEmpty, !oldKeys.contains(key), selectedKey.isEmpty || key == selectedKey else { throw AppFailure("Added catalog identity did not verify; no carousel was saved.") }
                    workingKeys = keys; targetKeys.append(key); additionKeys.append(key)
                }
                working = observed
                targets.append(match); additions.append(match)
                log("\(rail.name): added \(match).")
                if result["matchType"] as? String == "season1" {
                    reportEntries.append(["kind": "season1", "position": rail.position, "carousel": rail.name, "title": title, "resolved": match])
                    log("\(rail.name): Season 1 fallback \(title) → \(match).")
                }
            }
        }
        let partial = unresolved.count > warningStart
        if targets.isEmpty {
            statuses[rail.name] = "No matched titles"; log("\(rail.name): no titles matched; carousel unchanged.")
            _ = try await call("clearSearch"); try await returnToOverview(); return
        }
        if additions.isEmpty && Array(before.prefix(targets.count)) == targets && (beforeKeys == nil || Array(beforeKeys!.prefix(targetKeys.count)) == targetKeys) {
            statuses[rail.name] = partial ? "Correct (partial)" : "Already correct"; log("\(rail.name): matched titles already correct\(partial ? "; unresolved titles reported" : "").")
            _ = try await call("clearSearch"); try await returnToOverview(); return
        }
        guard Set(beforeKeys != nil ? targetKeys : targets.map(normalized)).count == targets.count else { throw AppFailure("Two workbook titles resolve to the same catalog title on \(rail.name).") }
        statuses[rail.name] = "Updating"; table.reloadData()
        _ = try await call("clearSearch")
        contentPhase = "reorder"
        for (index, title) in targets.enumerated() {
            guard let source = workingKeys != nil ? workingKeys!.firstIndex(of: targetKeys[index]) : working.firstIndex(of: title) else { throw AppFailure("Target title disappeared before reordering.") }
            if source == index { continue }
            activeTitle = title
            var move: [String: Any] = ["title": title, "position": index]
            if workingKeys != nil { move["key"] = targetKeys[index] }
            _ = try await call("moveTitle", move)
            if workingKeys != nil { let movedKey = workingKeys!.remove(at: source); workingKeys!.insert(movedKey, at: index) }
            working.insert(working.remove(at: source), at: index)
        }
        var validation = ["before": before, "targets": targets, "additions": additions]
        if let beforeKeys = beforeKeys { validation["beforeKeys"] = beforeKeys; validation["targetKeys"] = targetKeys; validation["additionKeys"] = additionKeys }
        let checked = try await call("titleCheck", validation)
        guard checked["ok"] as? Bool == true else { throw AppFailure("\(rail.name): \(checked["detail"] as? String ?? "Title validation failed"). No carousel was saved.") }
        if (checked["pins"] as? [String] ?? []).count < 5 {
            statuses[rail.name] = "Too few titles"; log("\(rail.name): fewer than five total titles; carousel not saved.")
            reportEntries.append(["kind": "issue", "carousel": rail.name, "reason": "Fewer than five total titles; carousel not saved."])
            try await returnToOverview(); return
        }
        if testOnly {
            verifiedDrafts += 1; statuses[rail.name] = partial ? "Draft verified (partial)" : "Draft verified"
            log("TEST VERIFIED \(rail.name): target order, complete inventory, and remaining-title order; no save submitted.")
            try await returnToOverview(); return
        }
        contentPhase = "publish"; _ = try await call("publishCarousel")
        _ = try await waitForState("dialog")
        contentPhase = "schedule"; _ = try await call("schedule", ["position": savePosition])
        _ = try await waitForState("navigationReady", timeout: 60)
        try await pause(800)
        try await returnToOverview()
        try await openEditor(rail)
        contentPhase = "verify saved"; let saved = try await call("titleCheck", validation)
        guard saved["ok"] as? Bool == true else { throw AppFailure("Saved titles did not verify on \(rail.name): \(saved["detail"] as? String ?? "Title validation failed"). Check the carousel in Slate.") }
        completedRails += 1; statuses[rail.name] = partial ? "Saved (partial)" : "Saved"
        log("\(rail.name): saved and verified \(targets.count)/\(rail.titles.count) matched titles (storefront position \(savePosition), Column A \(rail.position)); all existing titles preserved.")
        contentPhase = "complete"; try await returnToOverview()
        if let orderBefore = orderBefore {
            let afterOrder = try await call("overviewSnapshot", ["names": [reservedRail, rail.name], "minimumRows": orderBefore.count])["order"] as? [String] ?? []
            guard afterOrder.map(normalized) == orderBefore.map(normalized) else { positionIssue = true; throw AppFailure("Content saved, but storefront order changed during the targeted update. Review it before publishing.") }
        }
    }
    func unresolvedTitle(_ rail: Rail, title: String, detail: String) async throws {
        let message = "\(rail.name): skipped title \(title) (\(detail)); continuing with other titles in this carousel."
        unresolved.append(message); log(message)
        reportEntries.append(["kind": "not_added", "position": rail.position, "carousel": rail.name, "title": title, "reason": detail])
        _ = try? await call("clearSearch")
        try checkCancelled()
    }
    func preservesExtras(before: [String], after: [String], targets: [String]) -> Bool {
        var counts: [String: Int] = [:]
        for title in after { counts[title, default: 0] += 1 }
        for title in before { counts[title, default: 0] -= 1; if counts[title, default: 0] < 0 { return false } }
        let targetSet = Set(targets)
        return before.filter { !targetSet.contains($0) } == after.filter { !targetSet.contains($0) }
    }

    func applyOrder(_ initial: [String], expected: [String], names: [String]) async throws -> [String] {
        var order = initial
        for move in try carouselMoves(order, expected: expected, allowedNames: names) {
            let source = order.firstIndex { normalized($0) == normalized(move.name) }!
            var predicted = order; predicted.swapAt(source, move.position)
            order = try await call("moveRail", ["name": move.name, "position": move.position, "direction": move.direction])["order"] as? [String] ?? []
            guard order.map(normalized) == predicted.map(normalized) else { throw AppFailure("Carousel inventory/order changed during reordering. Nothing was published.") }
        }
        guard order.map(normalized) == expected.map(normalized) else { throw AppFailure("Complete carousel order did not verify.") }
        return expected
    }
    func stageOrder(_ target: [String]) async throws -> [String] {
        let order = try await call("order")["order"] as? [String] ?? []
        let expected = try fullCarouselOrder(order, names: target)
        _ = try await applyOrder(order, expected: expected, names: Array(target.dropFirst()))
        log("Complete storefront order verified; extra rails preserved.")
        return expected
    }
    func stageSelectedOrder(_ rails: [Rail]) async throws -> [String] {
        let order = try await call("order")["order"] as? [String] ?? []
        return try await applyOrder(order, expected: selectedCarouselOrder(order, rails: rails), names: rails.map(\.name))
    }
    @objc func stopUpdate() {
        cancelled = true
        webView.evaluateJavaScript("window.ACUCancelled = true")
        statusLabel.stringValue = "Stopping after current action…"
    }
    @objc func publishOrder() {
        guard !busy, let target = stagedOrder else { return }
        let alert = NSAlert(); alert.messageText = "Publish storefront order?"
        alert.informativeText = "Apply this carousel order to the current Amazon Slate storefront:\n\n" + target.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n") + "\n\nAll existing rails are included above."
        alert.addButton(withTitle: "Publish Order"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        busy = true; cancelled = false; stagedOrder = nil; updateControls()
        Task {
            do {
                let current = try await call("order")["order"] as? [String] ?? []
                guard current.map(normalized) == target.map(normalized) else { throw AppFailure("The order changed since verification. Run the update again before publishing.") }
                stagedOrder = nil
                statusLabel.stringValue = "Publishing • waiting for Slate confirmation…"
                _ = try await call("publishStorefront")
                var verified = false
                var lastDetail = "Saved order was not verified."
                for attempt in 0..<3 {
                    if attempt > 0 { try await pause(3000) }
                    try await freshOverview()
                    do { _ = try await call("verifySavedOrder", ["expected": current]); verified = true; break }
                    catch { try checkCancelled(); lastDetail = error.localizedDescription; log("Publish verification observation \(attempt + 1): \(lastDetail)") }
                }
                guard verified else { throw AppFailure("\(lastDetail). Content saves remain applied. No second publish was submitted.") }
                stagedOrder = nil; statusLabel.stringValue = "Published • saved order verified"
                log("Published successfully. Verified storefront order after reload.")
            } catch { reportEntries.append(["kind": "issue", "carousel": "Storefront order", "reason": error.localizedDescription]); log(error.localizedDescription); statusLabel.stringValue = "Publish not verified"; showError(error) }
            busy = false; updateControls()
        }
    }
    @objc func exportReport() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.html]; panel.nameFieldStringValue = "carousel-update-report.html"
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url {
                do { try self.htmlReport().write(to: url, atomically: true, encoding: .utf8) } catch { self.showError(error) }
            }
        }
    }
    func report() -> String {
        "Amazon Carousel Updater V\(version)\nWorkbook: \(workbookName)\nSheet: \(selectedSheet?.name ?? "")\nSaved carousels: \(completedRails)\nVerified unsaved drafts: \(verifiedDrafts)\nStatus: \(statusLabel.stringValue)\n\n" + logs.joined(separator: "\n") + "\n"
    }
    func htmlReport() throws -> String {
        guard let templateURL = Bundle.main.url(forResource: "report_template", withExtension: "html") else { throw AppFailure("The report template is missing. Download a fresh app copy.") }
        let data: [String: Any] = ["version": version, "workbook": workbookName, "sheet": selectedSheet?.name ?? "", "scope": runScope, "saved": completedRails, "status": statusLabel.stringValue, "statuses": statuses, "entries": reportEntries, "logs": logs, "rails": selectedSheet?.rails.map { ["position": $0.position, "name": $0.name] as [String: Any] } ?? []]
        let json = try JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])
        let payload = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c").replacingOccurrences(of: ">", with: "\\u003e").replacingOccurrences(of: "&", with: "\\u0026")
        return try String(contentsOf: templateURL, encoding: .utf8).replacingOccurrences(of: "__REPORT_DATA__", with: payload)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        let host = webView.url?.host ?? ""
        sessionLabel.stringValue = host == "slate.amazon.com" ? (rememberSignIn ? "Amazon Slate • Remembered session" : "Amazon Slate • Private session") : host.contains("amazon.") ? "Amazon sign-in • Complete login here" : (selfTest ? "Synthetic Slate test" : host)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if selfTest { decisionHandler(.allow); return }
        let host = url.host?.lowercased() ?? ""
        let allowed = url.scheme == "https" && (host == "amazon.com" || host.hasSuffix(".amazon.com"))
        decisionHandler(allowed ? .allow : .cancel)
        if !allowed { log("Blocked navigation outside the Amazon browser session.") }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, url.scheme == "https", let host = url.host, host == "amazon.com" || host.hasSuffix(".amazon.com") { webView.load(URLRequest(url: url)) }
        return nil
    }
}

@main
struct CarouselUpdaterMain {
    @MainActor static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let controller = AppController()
        application.delegate = controller
        application.run()
    }
}
