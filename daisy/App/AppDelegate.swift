//
//  AppDelegate.swift
//  daisy
//

import Cocoa
import Sparkle

private enum CommandLineToolInstallError: LocalizedError {
    case terminalAutomationFailed(String?)
    case installerScriptWriteFailed(String)
    case bundledToolMissing
    case bundledExporterMissing
    case bundledResourceMissing(String)

    var errorDescription: String? {
        switch self {
        case .terminalAutomationFailed(let message):
            if let message, !message.isEmpty {
                return String(
                    format: NSLocalizedString(
                        "Terminal automation failed: %@",
                        comment: "CLI installer error"
                    ),
                    message
                )
            }
            return NSLocalizedString("Terminal automation failed.", comment: "CLI installer error")
        case .installerScriptWriteFailed(let message):
            return String(
                format: NSLocalizedString(
                    "Failed to write CLI installer script: %@",
                    comment: "CLI installer error"
                ),
                message
            )
        case .bundledToolMissing:
            return NSLocalizedString(
                "The bundled Daisy CLI could not be found.",
                comment: "CLI installer error"
            )
        case .bundledExporterMissing:
            return NSLocalizedString(
                "The bundled Daisy exporter could not be found.",
                comment: "CLI installer error"
            )
        case .bundledResourceMissing(let name):
            return String(
                format: NSLocalizedString(
                    "A bundled Daisy exporter resource is missing: %@",
                    comment: "CLI installer error"
                ),
                name
            )
        }
    }
}

private extension String {
    var appleScriptQuotedString: String {
        let escaped = replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    var shellQuotedString: String {
        "'\(replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

private extension AppearanceMode {
    var title: String {
        switch self {
        case .automatic: return NSLocalizedString("Automatic", comment: "Appearance mode")
        case .light: return NSLocalizedString("Light", comment: "Appearance mode")
        case .dark: return NSLocalizedString("Dark", comment: "Appearance mode")
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .automatic: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    @IBOutlet private weak var checkForUpdatesMenuItem: NSMenuItem?

    let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    private var settingsWindowController: SettingsWindowController?
    /// Non-zero while `withCoalescedPreviewReloads` is holding reloads back.
    private var coalescedReloadDepth = 0
    private var needsCoalescedPreviewReload = false

    private weak var outlineMenuItem: NSMenuItem?
    private weak var filesMenuItem: NSMenuItem?
    private weak var tasksMenuItem: NSMenuItem?
    private weak var referencesMenuItem: NSMenuItem?
    private weak var commentsMenuItem: NSMenuItem?
    private weak var automaticAppearanceMenuItem: NSMenuItem?
    private weak var lightAppearanceMenuItem: NSMenuItem?
    private weak var darkAppearanceMenuItem: NSMenuItem?
    private weak var narrowContentWidthMenuItem: NSMenuItem?
    private weak var normalContentWidthMenuItem: NSMenuItem?
    private weak var fullContentWidthMenuItem: NSMenuItem?
    private var keymapMenuItems: [KeymapCommand: NSMenuItem] = [:]
    /// The Go and Insert menus' journal items and their separators, hidden
    /// while the Journal extension is off.
    private var journalMenuItems: [NSMenuItem] = []
    private var firstResponderObservation: NSKeyValueObservation?
    private var isDocumentPromptScheduled = false
    private var documentPromptScheduleGeneration = 0
    private var didReceiveOpenURLsDuringLaunch = false
    private var hasFinishedLaunching = false
    private var pendingOpenURLCount = 0
    private var isTerminationSaveInProgress = false
    private var pendingTerminationSaveCount = 0
    private var terminationSaveFailed = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        WhatsNewWindow.noteLaunch()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let storedAppearance = AppearanceMode.migrateLegacyValue()
        ThemePreset.migrateLegacyValues()
        let appearanceMode = ThemeLibrary.applied().requiredAppearance ?? storedAppearance
        if appearanceMode != storedAppearance { AppearanceMode.current = appearanceMode }
        applyAppearanceMode(appearanceMode, reloadPreviews: false)
        // Capture launch settings before another instance can change them while
        // we're inactive, even if this user never opens the Settings window.
        SettingsModel.shared.refreshFromExternalSources()
        installAppearanceMenuItems()
        installContentWidthMenuItems()
        installThemeMenuItem()
        installSidebarViewMenuItems()
        installEditModeMenuItem()
        installFormatMenu()
        installInsertMenu()
        installCopyCommentsMenuItem()
        installSearchForDocumentMenuItem()
        installBookmarksMenuItem()
        installWorkspaceMenuItems()
        installFileExportMenuItems()
        installGoMenu()
        installDeveloperToolsMenuItem()
        installSettingsMenuItem()
        tagKeymapMenuItems()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keymapDidChange(_:)),
                                               name: .keymapDidChange,
                                               object: KeymapStore.shared)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keymapWindowDidBecomeKey(_:)),
                                               name: NSWindow.didBecomeKeyNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keymapWindowDidResignKey(_:)),
                                               name: NSWindow.didResignKeyNotification,
                                               object: nil)
        observeKeymapFirstResponder(in: NSApp.keyWindow)
        applyKeymap()
        NSApp.windowsMenu?.delegate = self
        installAppMenuItems()
        installWhatsNewMenuItem()
        installViewMenuItemIcons()
        QuickCaptureController.shared.applyEnabledSetting()
        WorkspaceMetadataIndex.purgeStaleCaches()
        hasFinishedLaunching = true
        if !didReceiveOpenURLsDuringLaunch {
            scheduleDocumentPrompt(requiresNoDocuments: true, followsLaunchBehavior: true)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        UsageAnalyticsReporter.recordAppBecameActive()
        KeymapStore.shared.checkForExternalChanges()
        observeKeymapFirstResponder(in: NSApp.keyWindow)
        guard hasFinishedLaunching else { return }
        DocumentWindowController.refreshWorkspaceStates()
        WorkspaceMetadataIndex.reconcileAll()
        let model = SettingsModel.shared
        // The reader may have edited or deleted their theme's file in
        // another app (BR-16).
        model.refreshAppliedUserTheme()
        let changed = model.appliedTheme != ThemeLibrary.applied()
            || model.appearance != AppearanceMode.current
            || model.themeColors != ThemeColorsSetting.current
            || model.documentFont != DocumentFontSetting.current
            || model.readerLayout != ReaderLayoutSetting.current
            || model.textAlignment != TextAlignmentSetting.current
            || model.strictLineBreaks != StrictLineBreaksSetting.current
            || model.enabledRenderExtensionIDs != RenderExtensionPreferences.currentConfiguration.enabledIDs
        let languageChanged = model.appLanguage != AppLanguageSetting.selection()
        guard changed || languageChanged else { return }
        model.refreshFromExternalSources()
        // Language changes take effect on relaunch; only refresh their picker now.
        guard changed else { return }
        // Repaint only when another instance changed the shared reading look.
        applyAppearanceMode(ThemeLibrary.applied().requiredAppearance ?? AppearanceMode.current,
                            reloadPreviews: true)
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        scheduleDocumentPrompt(requiresNoDocuments: true, followsLaunchBehavior: true)
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            scheduleDocumentPrompt(requiresNoDocuments: true, followsLaunchBehavior: true)
            return false
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if !hasFinishedLaunching {
            didReceiveOpenURLsDuringLaunch = true
        }
        cancelScheduledDocumentPrompt()

        var malformedSchemeURLs: [URL] = []
        for incoming in urls {
            guard let url = ExternalOpenScheme.resolvedURL(opening: incoming) else {
                malformedSchemeURLs.append(incoming)
                continue
            }

            if url.isExistingDirectory {
                openFolder(url)
                continue
            }

            pendingOpenURLCount += 1
            NSDocumentController.shared.openDocument(withContentsOf: url,
                                                     display: true) { [weak self] document, _, error in
                if let error {
                    NSAlert(error: error).runModal()
                }
                guard let self else { return }
                self.showWindowIfNeeded(for: document)
                self.pendingOpenURLCount -= 1
                if error != nil {
                    self.scheduleDocumentPromptIfIdle()
                }
            }
        }

        if !malformedSchemeURLs.isEmpty {
            presentUnsupportedSchemeURLAlert(malformedSchemeURLs)
            scheduleDocumentPromptIfIdle()
        }
    }

    /// Re-offers the open panel once every open in the batch has failed —
    /// without it the app would sit windowless after a bad link or a
    /// vanished file.
    private func scheduleDocumentPromptIfIdle() {
        guard pendingOpenURLCount == 0 else { return }
        scheduleDocumentPrompt(requiresNoDocuments: true)
    }

    /// A malformed daisy:// link tells the reader what shape the app
    /// expects instead of failing silently — the link usually comes from a
    /// hand-written web page, so the author is the one looking at the alert.
    private func presentUnsupportedSchemeURLAlert(_ urls: [URL]) {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Cannot open link",
                                              comment: "URL scheme error")
        alert.informativeText = String(
            format: NSLocalizedString(
                "“%@” is not a link Daisy understands. Use daisy://file/ followed by the absolute path of the file, for example daisy://file/Users/me/notes/README.md.",
                comment: "URL scheme error"
            ),
            urls.map(\.absoluteString).joined(separator: "\n")
        )
        alert.runModal()
    }

    /// `openDocument(withContentsOf:display:)` returns an existing document
    /// unchanged. If its window was closed earlier (while the app kept
    /// running), the document has no window controllers and `display: true`
    /// does not create a window for it, so the file appears not to open.
    /// Make and show a window in that case.
    private func showWindowIfNeeded(for document: NSDocument?) {
        guard let document, document.windowControllers.isEmpty else { return }
        document.makeWindowControllers()
        document.showWindows()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isTerminationSaveInProgress {
            return .terminateLater
        }

        let controllers = NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
            .filter(\.hasPendingEditorChanges)
        guard !controllers.isEmpty else { return .terminateNow }

        isTerminationSaveInProgress = true
        pendingTerminationSaveCount = controllers.count
        terminationSaveFailed = false

        for controller in controllers {
            controller.commitPendingEditsForTermination { [weak self, weak sender] success in
                guard let self, let sender, self.isTerminationSaveInProgress else { return }
                self.terminationSaveFailed = self.terminationSaveFailed || !success
                self.pendingTerminationSaveCount -= 1
                guard self.pendingTerminationSaveCount == 0 else { return }

                let shouldTerminate = !self.terminationSaveFailed
                self.isTerminationSaveInProgress = false
                self.terminationSaveFailed = false
                sender.reply(toApplicationShouldTerminate: shouldTerminate)
            }
        }
        return .terminateLater
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @IBAction func checkForUpdates(_ sender: Any?) {
        updaterController.updater.checkForUpdates()
    }

    // MARK: - Settings

    /// Inserted after About, where macOS puts Settings, since MainMenu.xib
    /// predates the window and has no item for it.
    private func installSettingsMenuItem() {
        // The app menu is always the first top-level item; its title is the
        // localized app name, so it can't be matched the way the others are.
        guard let appMenu = NSApp.mainMenu?.items.first?.submenu,
              appMenu.items.first(where: {
                  $0.action == #selector(showSettingsWindow(_:))
              }) == nil else { return }

        let item = NSMenuItem(title: L("Settings…"),
                              action: #selector(showSettingsWindow(_:)),
                              keyEquivalent: ",")
        item.keyEquivalentModifierMask = [.command]
        item.target = self
        let aboutIndex = appMenu.items.firstIndex {
            $0.action == #selector(NSApplication.orderFrontStandardAboutPanel(_:))
        }
        // MainMenu.xib already separates About from the settings and tools group.
        let insertIndex = aboutIndex.map { $0 + 2 } ?? 0
        appMenu.insertItem(item, at: insertIndex)
    }

    @objc func showSettingsWindow(_ sender: Any?) {
        SettingsModel.shared.refreshFromExternalSources()
        SettingsModel.shared.reloadOpenTargets()
        let controller = settingsWindowController ?? SettingsWindowController()
        settingsWindowController = controller
        controller.show()
    }

    /// Opens Settings directly on a pane.
    func showSettingsWindow(pane: SettingsPane) {
        SettingsModel.shared.refreshFromExternalSources()
        SettingsModel.shared.reloadOpenTargets()
        let controller = settingsWindowController ?? SettingsWindowController()
        settingsWindowController = controller
        controller.show(pane: pane)
    }

    /// Applies an appearance chosen in Settings, keeping the View menu's check
    /// marks and every open preview in step.
    func applyAppearanceSetting(_ mode: AppearanceMode) {
        // The model's applied theme, not the folder: a theme file's edits
        // are picked up only on activation and in View ▸ Theme (BR-16).
        let resolved = SettingsModel.shared.appliedTheme.requiredAppearance ?? mode
        AppearanceMode.current = resolved
        applyAppearanceMode(resolved, reloadPreviews: true)
    }

    func applyTextAlignmentSetting(_ setting: TextAlignmentSetting) {
        guard setting != TextAlignmentSetting.current else { return }
        TextAlignmentSetting.current = setting
        reloadDocumentPreviewsForSettingChange()
    }

    func applyStrictLineBreaksSetting(_ enabled: Bool) {
        guard enabled != StrictLineBreaksSetting.current else { return }
        StrictLineBreaksSetting.current = enabled
        reloadDocumentPreviewsForSettingChange()
    }

    func applyContentWidthSetting(_ setting: ContentWidthSetting) {
        guard setting != ContentWidthSetting.current else { return }
        ContentWidthSetting.current = setting
        syncContentWidthMenuState()
        applyContentWidthToOpenDocuments()
    }

    /// Applies a font chosen in Settings. Open documents re-render rather than
    /// waiting to be reopened; Quick Look picks the value up on its next
    /// preview, since the setting lives in the app group.
    func applyDocumentFontSetting(_ setting: DocumentFontSetting) {
        guard setting != DocumentFontSetting.current else { return }
        DocumentFontSetting.current = setting
        reloadDocumentPreviewsForSettingChange()
    }

    /// Re-render open documents with a fresh extension snapshot. Quick Look
    /// reads same app-group value when it creates its next preview.
    /// Turns the Journal extension on or off: the Go menu's journal items
    /// and every window's toolbar calendar.
    func applyJournalEnabledSetting(_ enabled: Bool) {
        guard enabled != JournalSetting.isEnabled else { return }
        JournalSetting.isEnabled = enabled
        journalMenuItems.forEach { $0.isHidden = !enabled }
        documentWindowControllers.forEach { $0.applyJournalEnabledSetting() }
    }

    func applyRenderExtensionPreferences(_ enabledIDs: Set<String>) {
        let current = RenderExtensionPreferences.currentConfiguration.enabledIDs
        guard enabledIDs != current else { return }
        RenderExtensionPreferences.store(
            enabledIDs: enabledIDs,
            in: RenderExtensionPreferences.sharedDefaults()
        )
        reloadDocumentPreviewsForSettingChange()
        documentWindowControllers.forEach { $0.refreshHideCompletedTasksItem() }
    }

    /// Applies reading layout chosen in Customize Theme (bold text and the
    /// spacing sliders). The values are CSS custom properties, so open pages
    /// are restyled in place rather than re-rendered — cheap enough to run on
    /// every slider tick, which is what makes the document itself the
    /// preview. Quick Look reads the stored value on its next preview.
    func applyReaderLayoutSetting(_ setting: ReaderLayoutSetting) {
        guard setting != ReaderLayoutSetting.current else { return }
        ReaderLayoutSetting.current = setting
        documentWindowControllers.forEach { $0.applyReaderLayoutSetting() }
    }

    /// Pushes a text size chosen in Settings into every open document. The
    /// value is the same stored page zoom the windows already read, so this
    /// only asks them to pick it up now instead of at next launch.
    func applyTextSizeSetting(_ setting: TextSizeSetting) {
        TextSizeSetting.store(setting)
        documentWindowControllers.forEach { $0.applyTextSizeSetting() }
    }

    private var documentWindowControllers: [DocumentWindowController] {
        NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
    }

    /// Applies the app-wide Always on Top preference. Every open preview window
    /// takes the new level, and the Settings toggle, toolbar buttons and menu
    /// item are all driven from the one stored value, so whichever of them the
    /// reader used, the rest agree.
    func applyAlwaysOnTopSetting(_ isEnabled: Bool) {
        guard isEnabled != AlwaysOnTopPolicy.isEnabled else { return }
        AlwaysOnTopPolicy.isEnabled = isEnabled
        documentWindowControllers.forEach { $0.applyAlwaysOnTopSetting() }
        settingsWindowController?.applyWindowLevel()
        SettingsModel.shared.refreshFromExternalSources()
    }

    /// View ▸ Hide Completed Tasks: one stored value, followed by every
    /// document window.
    func applyHideCompletedTasksSetting(_ isEnabled: Bool) {
        guard isEnabled != HideCompletedTasksSetting.isEnabled else { return }
        HideCompletedTasksSetting.isEnabled = isEnabled
        documentWindowControllers.forEach { $0.applyHideCompletedTasksSetting() }
    }

    /// View ▸ Toggle Hidden Files: one stored value; every Files tree re-reads.
    func applyShowHiddenFilesSetting(_ isEnabled: Bool) {
        guard isEnabled != FileTreeHiddenPatterns.showsHiddenFiles else { return }
        FileTreeHiddenPatterns.showsHiddenFiles = isEnabled
        NotificationCenter.default.post(name: FileTreeHiddenPatterns.didChangeNotification, object: nil)
    }

    func applyAutoSaveIntervalSetting(_ minutes: Int) {
        AutoSaveSetting.store(minutes: minutes)
        NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
            .forEach { $0.applyAutoSaveIntervalSetting() }
    }

    /// Pushes theme colors chosen in Settings into every open document
    /// window — native backgrounds plus the loaded preview/editor pages.
    /// Cheap enough to run on every color-well tick.
    func applyThemeColorsSetting() {
        NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
            .forEach { $0.applyThemeColorsSetting() }
    }

    func installCommandLineToolsFromSettings() {
        installCommandLineTools(nil)
    }

    /// Re-reads the persisted default so every open document's Open button
    /// shows the app that was just picked in Settings.
    func refreshOpenTargetsInOpenDocuments() {
        documentWindowControllers.forEach { $0.refreshOpenTargets() }
    }

    @objc private func installCommandLineTools(_ sender: Any?) {
        do {
            let tools = try bundledCommandLineTools()
            let installerScriptURL = try writeCommandLineToolInstallerScript(tools: tools)
            let installCommand = makeCommandLineToolInstallCommand(scriptURL: installerScriptURL)
            try runInstallCommandInTerminal(installCommand)
        } catch {
            NSLog("Failed to run Daisy CLI installer in Terminal: \(error.localizedDescription)")
        }
    }

    // MARK: - Install AI Skills

    /// Installs every bundled agent skill (`AgentSkillsInstaller.skills`)
    /// into one skills folder.
    @objc private func installAgentSkills(_ sender: Any?) {
        guard let target = askAgentSkillsTarget() else { return }

        let folder: URL
        if let preset = target.defaultFolder(home: FileSearchResults.realHomeDirectory) {
            folder = preset
        } else {
            let panel = NSOpenPanel()
            panel.message = L("Choose the folder your AI agent reads skills from. Daisy adds a “daisy-slides” and a “daisy-widgets” folder inside it.")
            panel.prompt = L("Install Here")
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            folder = chosen
        }

        do {
            let installed = try AgentSkillsInstaller.installAll(into: folder) { skill in
                Bundle.main.url(forResource: skill.bundledFolderName, withExtension: nil)
            }
            presentAgentSkillsInstalled(at: installed)
        } catch {
            presentAgentSkillsError(error.localizedDescription)
        }
    }

    /// Asks where to install. Claude Code and Codex use their global skills
    /// folder; Custom folder is followed by a folder selector.
    private func askAgentSkillsTarget() -> AgentSkillsInstaller.Target? {
        let titles = [L("Claude Code (~/.claude/skills)"),
                      L("Codex (~/.codex/skills)"),
                      L("Custom folder…")]
        let radios = titles.enumerated().map { index, title -> NSButton in
            let button = NSButton(radioButtonWithTitle: title,
                                  target: self,
                                  action: #selector(agentSkillsRadioChanged(_:)))
            button.state = index == 0 ? .on : .off
            return button
        }
        let stack = NSStackView(views: radios)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)

        let alert = NSAlert()
        alert.messageText = L("Install AI Skills")
        alert.informativeText = L("Install Daisy’s skills so your AI agent can write slide decks, widgets, charts and cards in Daisy’s format.")
        alert.accessoryView = stack
        alert.addButton(withTitle: L("Continue"))
        alert.addButton(withTitle: L("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }

        let targets = AgentSkillsInstaller.Target.allCases
        let index = radios.firstIndex { $0.state == .on } ?? 0
        return targets[index]
    }

    @objc private func agentSkillsRadioChanged(_ sender: NSButton) {
        sender.superview?.subviews
            .compactMap { $0 as? NSButton }
            .forEach { $0.state = $0 === sender ? .on : .off }
    }

    private func presentAgentSkillsInstalled(at urls: [URL]) {
        let alert = NSAlert()
        alert.messageText = L("AI skills installed")
        alert.informativeText = String(
            format: L("Daisy installed its skills to %@. Restart your AI agent if it was running."),
            urls.first?.deletingLastPathComponent().path ?? "")
        alert.addButton(withTitle: L("OK"))
        alert.addButton(withTitle: L("Reveal in Finder"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    private func presentAgentSkillsError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Couldn’t install the AI skills")
        alert.informativeText = message
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
    }

    @IBAction func openDocument(_ sender: Any?) {
        NSDocumentController.shared.openDocument(sender)
    }

    private var recentFilesPalette: FileSearchPanelController?

    @objc func searchForDocument(_ sender: Any?) {
        if let controller = activeDocumentWindowController {
            controller.searchForDocument(sender)
            return
        }
        if let palette = recentFilesPalette {
            palette.view.window?.makeKeyAndOrderFront(nil)
            return
        }
        let palette = FileSearchPanelController(projectRoot: nil,
                                                commands: OmniSearchCommandCatalog(mainMenu: NSApp.mainMenu))
        palette.onOpen = { url, _ in
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
        palette.onRequestOpenFolder = { NSDocumentController.shared.openDocument(nil) }
        palette.onDismiss = { [weak self] in self?.recentFilesPalette = nil }
        recentFilesPalette = palette
        palette.present(relativeTo: NSApp.mainWindow)
    }

    @IBAction func performFindPanelAction(_ sender: Any?) {
        activeDocumentWindowController?.handleFindAction(sender)
    }

    @IBAction func performTextFinderAction(_ sender: Any?) {
        activeDocumentWindowController?.handleFindAction(sender)
    }

    @objc private func toggleSidebarFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.toggleSidebarFromMenu(sender)
        syncSidebarViewMenuState()
    }

    @objc private func selectOutlineMode(_ sender: Any?) {
        activeDocumentWindowController?.toggleSidebarMode(.outline)
        syncSidebarViewMenuState()
    }

    @objc private func selectFilesMode(_ sender: Any?) {
        activeDocumentWindowController?.toggleSidebarMode(.files)
        syncSidebarViewMenuState()
    }

    @objc private func toggleTasksFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.toggleTasksFromMenu()
        syncSidebarViewMenuState()
    }

    @objc private func toggleCommentsFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.toggleCommentsFromMenu()
    }

    @objc private func toggleReferencesFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.toggleReferencesFromMenu()
        syncSidebarViewMenuState()
    }

    @objc private func selectAppearanceMode(_ sender: NSMenuItem) {
        guard SettingsModel.shared.appliedTheme.requiredAppearance == nil else { return }
        guard let rawValue = sender.representedObject as? String,
              let mode = AppearanceMode(rawValue: rawValue),
              mode != AppearanceMode.current else { return }

        AppearanceMode.current = mode
        applyAppearanceMode(mode, reloadPreviews: true)
        SettingsModel.shared.refreshFromExternalSources()
    }

    @objc private func selectContentWidthSetting(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let setting = ContentWidthSetting(rawValue: rawValue),
              setting != ContentWidthSetting.current else { return }

        ContentWidthSetting.current = setting
        syncContentWidthMenuState()
        applyContentWidthToOpenDocuments()
        SettingsModel.shared.refreshFromExternalSources()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        syncSidebarViewMenuState()
        syncAppearanceMenuState()
        syncContentWidthMenuState()
        switch menuItem.action {
        case #selector(toggleSidebarFromMenu(_:)),
             #selector(selectOutlineMode(_:)),
             #selector(selectFilesMode(_:)),
             #selector(performFindPanelAction(_:)),
             #selector(performTextFinderAction(_:)):
            return activeDocumentWindowController != nil
        case #selector(toggleTasksFromMenu(_:)):
            let controller = activeDocumentWindowController
            menuItem.toolTip = controller?.isWorkspace == true ? nil : L("The agenda is available in a workspace.")
            return controller?.canToggleTasks == true
        case #selector(toggleCommentsFromMenu(_:)):
            return activeDocumentWindowController != nil
        case #selector(toggleReferencesFromMenu(_:)):
            let controller = activeDocumentWindowController
            menuItem.toolTip = controller?.isWorkspace == true ? nil : L("References are available in a workspace.")
            return controller?.canToggleReferences == true
        case #selector(selectAppearanceMode(_:)):
            return SettingsModel.shared.appliedTheme.requiredAppearance == nil
        case #selector(selectContentWidthSetting(_:)):
            return true
        case #selector(toggleDeveloperTools(_:)):
            guard let webView = WebInspector.targetWebView(in: NSApp.keyWindow) else { return false }
            menuItem.state = WebInspector.isVisible(webView) ? .on : .off
            return true
        case #selector(toggleEditModeFromMenu(_:)):
            return activeDocumentWindowController?.canToggleEditMode ?? false
        case #selector(formatMarkdownFromMenu(_:)),
             #selector(insertImageFromMenu(_:)),
             #selector(insertCodeBlockFromMenu(_:)),
             #selector(insertTableFromMenu(_:)):
            return activeDocumentWindowController?.canFormatMarkdown ?? false
        case #selector(insertCommentFromMenu(_:)):
            return activeDocumentWindowController?.canFormatMarkdown ?? false
        case #selector(insertLinkToFileFromMenu(_:)):
            return activeDocumentWindowController?.canInsertLinkToFile ?? false
        case #selector(insertCarriedOverTasksFromMenu(_:)):
            return activeDocumentWindowController?.canInsertCarriedOverTasks ?? false
        case #selector(openLinkAtCaretFromMenu(_:)):
            return activeDocumentWindowController?.canFormatMarkdown ?? false
        default:
            return true
        }
    }

    private var activeDocumentWindowController: DocumentWindowController? {
        if let controller = NSApp.keyWindow?.windowController as? DocumentWindowController {
            return controller
        }
        if let controller = NSApp.mainWindow?.windowController as? DocumentWindowController {
            return controller
        }
        return NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
            .first
    }

    /// - Parameter followsLaunchBehavior: Launch and Dock reopen show what the
    ///   reader chose in Settings; a failed open always falls back to the panel.
    private func scheduleDocumentPrompt(requiresNoDocuments: Bool = false,
                                        followsLaunchBehavior: Bool = false) {
        guard !isOpenPanelVisible,
              !isDocumentPromptScheduled else { return }

        isDocumentPromptScheduled = true
        documentPromptScheduleGeneration += 1
        let scheduleGeneration = documentPromptScheduleGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.documentPromptScheduleGeneration == scheduleGeneration else { return }
            self.isDocumentPromptScheduled = false
            guard !requiresNoDocuments || NSDocumentController.shared.documents.isEmpty else { return }
            NSApp.activate(ignoringOtherApps: true)
            if followsLaunchBehavior, self.performLaunchBehavior() { return }
            NSDocumentController.shared.openDocument(nil)
        }
    }

    /// Opens what Settings ▸ General ▸ On launch asks for. Returns false when
    /// the open panel should be shown instead.
    private func performLaunchBehavior() -> Bool {
        switch LaunchBehaviorSetting.current {
        case .showOpenPanel:
            return false
        case .newDocument:
            NSDocumentController.shared.newDocument(nil)
            return true
        case .reopenLastSession:
            return reopenLastSession()
        case .openChosenItem:
            guard let url = LaunchItemStore.resolve() else { return false }
            if url.isExistingDirectory {
                openFolder(url)
            } else {
                openLaunchFile(url)
            }
            return true
        }
    }

    private func reopenLastSession() -> Bool {
        let plan = LastSessionStore.restorePlan()
        guard !plan.isEmpty else { return false }

        if let folderURL = plan.folderURL {
            let controller = openFolder(folderURL)
            if let fileURL = plan.fileURL, plan.opensFileInFolderWindow, let controller {
                controller.present(url: fileURL)
                return true
            }
        }
        if let fileURL = plan.fileURL {
            openLaunchFile(fileURL)
        }
        return true
    }

    /// Opens a file chosen by the launch behaviour; a failure falls back to
    /// the open panel so the app isn't left windowless.
    private func openLaunchFile(_ fileURL: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: fileURL,
                                                 display: true) { [weak self] document, _, error in
            if let error {
                NSAlert(error: error).runModal()
            }
            self?.showWindowIfNeeded(for: document)
            if error != nil {
                self?.scheduleDocumentPromptIfIdle()
            }
        }
    }

    private func cancelScheduledDocumentPrompt() {
        NSApp.windows
            .compactMap { $0 as? NSOpenPanel }
            .forEach { $0.cancel(nil) }
        guard isDocumentPromptScheduled else { return }
        documentPromptScheduleGeneration += 1
        isDocumentPromptScheduled = false
    }

    /// A folder gets a window of its own, bound to it as its workspace. A
    /// window already bound to the folder comes forward instead, and a blank
    /// untitled window is reused rather than left behind.
    @discardableResult
    func openFolder(_ url: URL) -> DocumentWindowController? {
        let root = url.resolvingSymlinksInPath().standardizedFileURL
        let controllers = NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
        // The frame's selected tab, rather than one hidden behind it.
        let onFolder = controllers.filter { $0.projectRootURL == root }
        if let existing = onFolder.first(where: {
            $0.documentWindow.tabGroup?.selectedWindow === $0.documentWindow
        }) ?? onFolder.first {
            // Also shows the Files sidebar, which a single file's frame hides.
            existing.openFolder(url)
            return existing
        }
        if let controller = activeDocumentWindowController, controller.isBlank {
            controller.openFolder(url)
            return controller
        }

        DocumentWindowController.markNextWindowAsSeparate()
        let document = MarkdownDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
        guard let controller = document.windowControllers.first as? DocumentWindowController else {
            return nil
        }
        controller.openFolder(url)
        return controller
    }

    private var isOpenPanelVisible: Bool {
        NSApp.windows.contains { $0 is NSOpenPanel && $0.isVisible }
    }

    private func bundledCommandLineTools() throws -> CommandLineTools {
        guard let launcher = Bundle.main.url(forResource: "daisy",
                                             withExtension: nil,
                                             subdirectory: "bin") else {
            throw CommandLineToolInstallError.bundledToolMissing
        }
        guard let exporter = Bundle.main.url(forResource: "daisy-export",
                                             withExtension: nil,
                                             subdirectory: "bin") else {
            throw CommandLineToolInstallError.bundledExporterMissing
        }
        let resourceNames = [
            "highlight.min.js", "mermaid.min.js", "docx-theme-document.json",
            "docx-theme-github.json", "docx-theme-minimal.json", "docx-theme-serif.json",
        ]
        let resources = try resourceNames.map { name -> URL in
            let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
            guard let url = Bundle.main.url(forResource: parts[0],
                                            withExtension: parts.count == 2 ? parts[1] : nil)
            else { throw CommandLineToolInstallError.bundledResourceMissing(name) }
            return url
        }
        return CommandLineTools(launcher: launcher, exporter: exporter, resources: resources)
    }

    private func writeCommandLineToolInstallerScript(tools: CommandLineTools) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("install-markdown-preview-cli-\(UUID().uuidString).sh")

        do {
            try CommandLineToolInstaller.script(tools: tools)
                .write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700],
                                                  ofItemAtPath: url.path)
            return url
        } catch {
            throw CommandLineToolInstallError.installerScriptWriteFailed(error.localizedDescription)
        }
    }

    private func makeCommandLineToolInstallCommand(scriptURL: URL) -> String {
        "/bin/sh \(scriptURL.path.shellQuotedString)"
    }

    private func runInstallCommandInTerminal(_ command: String) throws {
        let source = """
        tell application "Terminal"
            activate
            do script \(command.appleScriptQuotedString)
        end tell
        """

        var errorInfo: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            throw CommandLineToolInstallError.terminalAutomationFailed(nil)
        }

        script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = errorInfo[NSAppleScript.errorMessage] as? String
                ?? errorInfo.description
            throw CommandLineToolInstallError.terminalAutomationFailed(message)
        }
    }

    // MARK: - Configurable shortcuts

    @objc private func keymapDidChange(_ notification: Notification) {
        applyKeymap()
    }

    @objc private func keymapWindowDidBecomeKey(_ notification: Notification) {
        observeKeymapFirstResponder(in: notification.object as? NSWindow)
        applyKeymap()
        // The front document is the one the next launch should reopen.
        ((notification.object as? NSWindow)?.windowController as? DocumentWindowController)?
            .recordLastSession()
    }

    @objc private func keymapWindowDidResignKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === NSApp.keyWindow else { return }
        observeKeymapFirstResponder(in: nil)
        applyKeymap()
    }

    private func observeKeymapFirstResponder(in window: NSWindow?) {
        firstResponderObservation = window?.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.applyKeymap() }
        }
    }

    private func tagKeymapMenuItems() {
        guard let menu = NSApp.mainMenu else { return }
        func visit(_ menu: NSMenu) {
            for item in menu.items {
                if let command = commandForKeymapMenuItem(item) {
                    item.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
                    keymapMenuItems[command] = item
                }
                if let submenu = item.submenu { visit(submenu) }
            }
        }
        visit(menu)
    }

    private func commandForKeymapMenuItem(_ item: NSMenuItem) -> KeymapCommand? {
        if item.action == #selector(NSTextView.pasteAsPlainText(_:)) {
            return .editPasteAndMatchStyle
        }
        switch item.action {
        case #selector(DocumentWindowController.searchForDocument(_:)): return .fileOmniSearch
        case #selector(toggleSidebarFromMenu(_:)): return .viewToggleSidebar
        case #selector(toggleTasksFromMenu(_:)): return .viewToggleTasks
        case #selector(toggleReferencesFromMenu(_:)): return .viewToggleReferences
        case #selector(toggleCommentsFromMenu(_:)): return .viewToggleComments
        case #selector(selectOutlineMode(_:)): return .viewShowOutline
        case #selector(selectFilesMode(_:)): return .viewShowProjectNavigator
        case #selector(toggleEditModeFromMenu(_:)): return .viewToggleEditMode
        case #selector(performFindPanelAction(_:)):
            switch item.tag {
            case 1: return .findFind
            case 12: return .findReplace
            case 2: return .findNext
            case 3: return .findPrevious
            default: return nil
            }
        case #selector(NSResponder.centerSelectionInVisibleArea(_:)): return .findJumpToSelection
        case #selector(NSWindow.toggleToolbarShown(_:)): return .viewToggleToolbar
        case #selector(DocumentWindowController.toggleAlwaysOnTop(_:)): return .viewToggleAlwaysOnTop
        case #selector(DocumentWindowController.toggleHideCompletedTasks(_:)): return .viewToggleCompletedTasks
        case #selector(DocumentWindowController.toggleHiddenFiles(_:)): return .viewToggleHiddenFiles
        case #selector(MainSplitViewController.presentSlides(_:)): return .viewPresent
        case #selector(MainSplitViewController.presentSlidesFromCurrentSlide(_:)): return .viewPresentFromCurrentSlide
        case #selector(MainSplitViewController.toggleSlidePreview(_:)): return .viewToggleSlidePreview
        case #selector(DocumentWindowController.goBackInHistory(_:)): return .goBack
        case #selector(DocumentWindowController.goForwardInHistory(_:)): return .goForward
        case #selector(DocumentWindowController.openTodayJournal(_:)): return .goTodayJournal
        case #selector(DocumentWindowController.openPreviousJournalEntry(_:)): return .goPreviousJournalEntry
        case #selector(DocumentWindowController.openNextJournalEntry(_:)): return .goNextJournalEntry
        case #selector(insertLinkToFileFromMenu(_:)): return .insertLinkToFile
        case #selector(insertCommentFromMenu(_:)): return .insertComment
        case #selector(insertCarriedOverTasksFromMenu(_:)): return .insertCarriedOverTasks
        case #selector(openLinkAtCaretFromMenu(_:)): return .goOpenLinkAtCaret
        case #selector(NSResponder.scrollLineUp(_:)): return .goLineUp
        case #selector(NSResponder.scrollLineDown(_:)): return .goLineDown
        case #selector(NSResponder.scrollPageUp(_:)): return .goPageUp
        case #selector(NSResponder.scrollPageDown(_:)): return .goPageDown
        case #selector(MarkdownWebView.mdScrollPreviousHeading(_:)): return .goPreviousItem
        case #selector(MarkdownWebView.mdScrollNextHeading(_:)): return .goNextItem
        case #selector(NSResponder.scrollToBeginningOfDocument(_:)): return .goTop
        case #selector(NSResponder.scrollToEndOfDocument(_:)): return .goBottom
        case #selector(formatMarkdownFromMenu(_:)),
             #selector(insertImageFromMenu(_:)),
             #selector(insertCodeBlockFromMenu(_:)),
             #selector(insertTableFromMenu(_:)):
            guard let name = item.representedObject as? String else { return nil }
            return ["h0": .formatBody, "h1": .formatHeading1, "h2": .formatHeading2,
                    "h3": .formatHeading3, "bold": .formatBold, "italic": .formatItalic,
                    "strikethrough": .formatStrikethrough, "code": .formatInlineCode,
                    "link": .formatLink, "bulletList": .formatBulletList,
                    "orderedList": .formatOrderedList, "taskList": .formatChecklist,
                    "quote": .formatQuote][name]
        default: return nil
        }
    }

    private func applyKeymap() {
        let contexts = activeKeymapContexts()
        let keymap = KeymapStore.shared.keymap
        for (command, item) in keymapMenuItems {
            guard command.context == .global || contexts.contains(command.context),
                  let binding = keymap.bindings(for: command).first else {
                item.keyEquivalent = ""
                item.keyEquivalentModifierMask = []
                continue
            }
            item.keyEquivalent = binding.keyEquivalent
            item.keyEquivalentModifierMask = binding.modifierMask
        }
    }

    private func activeKeymapContexts() -> Set<KeymapContext> {
        guard let window = NSApp.keyWindow else { return [.global] }
        if FileSearchPanelController.isKeymapPanel(window) { return [.global, .search] }
        guard let responder = window.firstResponder as? NSView else { return [.global] }
        if responderSuperviewContains(responder, MarkdownWebView.self) { return [.global, .reading] }
        if let controller = window.windowController as? DocumentWindowController,
           let editor = controller.mainSplit?.editorViewController,
           responder.isDescendant(of: editor.view) {
            return [.global, .editing]
        }
        return [.global]
    }

    private func responderSuperviewContains<T: NSView>(_ view: NSView, _ type: T.Type) -> Bool {
        var current: NSView? = view
        while let candidate = current {
            if candidate is T { return true }
            current = candidate.superview
        }
        return false
    }

    private func installSearchForDocumentMenuItem() {
        guard let fileMenu = topLevelSubmenu(matching: Self.fileMenuTitles),
              fileMenu.items.first(where: {
                  $0.action == #selector(DocumentWindowController.searchForDocument(_:))
              }) == nil else { return }

        // nil target: resolves through the responder chain to
        // the key document window's controller, which decides whether there is
        // a project to search.
        let item = NSMenuItem(title: L("OmniSearch…"),
                              action: #selector(DocumentWindowController.searchForDocument(_:)),
                              keyEquivalent: "k")
        let openIndex = fileMenu.items
            .firstIndex { $0.action == #selector(openDocument(_:)) }
        fileMenu.insertItem(item, at: openIndex.map { $0 + 1 } ?? 0)
    }

    private static let bookmarksMenu = NSMenu(title: "Bookmarks")

    /// Bookmarks submenu above Open Recent, listing the sidebar's bookmarks.
    /// Rebuilt each time it opens (see `menuNeedsUpdate`).
    private func installBookmarksMenuItem() {
        guard let fileMenu = topLevelSubmenu(matching: Self.fileMenuTitles),
              !fileMenu.items.contains(where: { $0.submenu === Self.bookmarksMenu }),
              let recentIndex = fileMenu.items.firstIndex(where: {
                  $0.submenu?.items.contains { $0.action == #selector(NSDocumentController.clearRecentDocuments(_:)) } == true
              })
        else { return }
        Self.bookmarksMenu.delegate = self
        let item = NSMenuItem(title: L("Bookmarks"), action: nil, keyEquivalent: "")
        item.submenu = Self.bookmarksMenu
        fileMenu.insertItem(item, at: recentIndex)
    }

    private func rebuildBookmarksMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let store = BookmarkStore.shared
        for bookmark in store.bookmarks {
            let item = NSMenuItem(title: bookmark.name, action: #selector(openBookmarkFromMenu(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = bookmark.id
            item.image = NSImage(systemSymbolName: bookmark.isDirectory ? "folder" : "doc.text",
                                 accessibilityDescription: nil)
            menu.addItem(item)
        }
        if store.bookmarks.isEmpty {
            let empty = NSMenuItem(title: L("No Bookmarks"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
    }

    @objc private func openBookmarkFromMenu(_ sender: NSMenuItem) {
        let store = BookmarkStore.shared
        guard let id = sender.representedObject as? UUID,
              let bookmark = store.bookmarks.first(where: { $0.id == id }),
              let url = store.resolve(bookmark) else {
            NSSound.beep()
            return
        }
        if bookmark.isDirectory {
            openFolder(url)
        } else {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
    }

    /// Initialize Workspace, Remove Workspace and Rebuild Workspace Index,
    /// after Open Recent. Nil targets resolve to the key document window,
    /// which knows its folder.
    private func installWorkspaceMenuItems() {
        guard let fileMenu = topLevelSubmenu(matching: Self.fileMenuTitles),
              fileMenu.items.first(where: {
                  $0.action == #selector(DocumentWindowController.initializeWorkspace(_:))
              }) == nil,
              let recentIndex = fileMenu.items.firstIndex(where: {
                  $0.submenu?.items.contains { $0.action == #selector(NSDocumentController.clearRecentDocuments(_:)) } == true
              })
        else { return }

        let items = [
            NSMenuItem.separator(),
            NSMenuItem(title: L("Initialize Workspace"),
                       action: #selector(DocumentWindowController.initializeWorkspace(_:)),
                       keyEquivalent: ""),
            NSMenuItem(title: L("Remove Workspace"),
                       action: #selector(DocumentWindowController.removeWorkspace(_:)),
                       keyEquivalent: ""),
            NSMenuItem(title: L("Rebuild Workspace Index"),
                       action: #selector(DocumentWindowController.rebuildWorkspaceIndex(_:)),
                       keyEquivalent: ""),
        ]
        for (offset, item) in items.enumerated() {
            fileMenu.insertItem(item, at: recentIndex + 1 + offset)
        }
    }

    private func installFileExportMenuItems() {
        guard let fileMenu = topLevelSubmenu(matching: Self.fileMenuTitles),
              let exportIndex = fileMenu.items.firstIndex(where: {
                  $0.submenu?.items.contains {
                      $0.action == #selector(
                          MainSplitViewController.exportMarkdownAsPDF(_:))
                  } == true
              })
        else { return }

        let shareItem = NSDocumentController.shared.standardShareMenuItem()
        fileMenu.insertItem(shareItem, at: exportIndex + 1)

        guard #available(macOS 26.0, *) else { return }
        func item(in menu: NSMenu?, _ action: Selector) -> NSMenuItem? {
            menu?.items.first { $0.action == action }
        }
        let exportMenu = fileMenu.items[exportIndex].submenu
        let icons: [(item: NSMenuItem?, symbol: String)] = [
            (fileMenu.items[exportIndex], "square.and.arrow.up.on.square"),
            (
                item(in: exportMenu,
                     #selector(MainSplitViewController.exportMarkdownAsPDF(_:))),
                "arrow.up.document"
            ),
            (
                item(in: exportMenu,
                     #selector(MainSplitViewController.exportMarkdownAsHTML(_:))),
                "chevron.left.forwardslash.chevron.right"
            ),
            (
                item(in: exportMenu,
                     #selector(MainSplitViewController.exportMarkdownAsPNG(_:))),
                "photo"
            ),
            (
                item(in: exportMenu,
                     #selector(MainSplitViewController.exportMarkdownAsWord(_:))),
                "doc.richtext"
            ),
            (shareItem, "square.and.arrow.up"),
            (item(in: fileMenu,
                  #selector(MainSplitViewController.printMarkdown(_:))),
             "printer"),
        ]
        for (item, symbol) in icons {
            guard let item,
                  let image = NSImage(
                      systemSymbolName: symbol,
                      accessibilityDescription: item.title
                  )
            else { continue }
            image.isTemplate = true
            item.image = image
        }
    }

    private func installGoMenu() {
        guard let mainMenu = NSApp.mainMenu,
              topLevelMenuItem(matching: Self.goMenuTitles) == nil else { return }

        func arrow(_ functionKey: Int) -> String {
            UnicodeScalar(functionKey).map { String(Character($0)) } ?? ""
        }

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)

        func makeItem(_ titleKey: String,
                      action: Selector,
                      keyEquivalent: String,
                      modifiers: NSEvent.ModifierFlags,
                      symbol: String) -> NSMenuItem {
            let title = L(titleKey)
            let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
            item.keyEquivalentModifierMask = modifiers
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                .withSymbolConfiguration(symbolConfig) {
                image.isTemplate = true
                item.image = image
            }
            return item
        }

        let goTitle = L("Go")
        let menu = NSMenu(title: goTitle)

        menu.addItem(makeItem("Back",
                              action: #selector(DocumentWindowController.goBackInHistory(_:)),
                              keyEquivalent: "[",
                              modifiers: .command,
                              symbol: "chevron.backward"))
        menu.addItem(makeItem("Forward",
                              action: #selector(DocumentWindowController.goForwardInHistory(_:)),
                              keyEquivalent: "]",
                              modifiers: .command,
                              symbol: "chevron.forward"))
        // Edit Mode only; Read mode follows a link with a click.
        let openLinkItem = makeItem("Open Link at Caret",
                                    action: #selector(openLinkAtCaretFromMenu(_:)),
                                    keyEquivalent: ".",
                                    modifiers: .command,
                                    symbol: "arrow.up.right.square")
        openLinkItem.target = self
        menu.addItem(openLinkItem)

        menu.addItem(.separator())

        // Workspace journal; enabled by the key window (see
        // DocumentWindowController+Journal.swift).
        let goJournalItems: [NSMenuItem] = [
            makeItem("Today’s Journal",
                     action: #selector(DocumentWindowController.openTodayJournal(_:)),
                     keyEquivalent: "j",
                     modifiers: [.command, .shift],
                     symbol: "calendar"),
            makeItem("Previous Journal Entry",
                     action: #selector(DocumentWindowController.openPreviousJournalEntry(_:)),
                     keyEquivalent: arrow(NSLeftArrowFunctionKey),
                     modifiers: [.command, .option],
                     symbol: "chevron.left.circle"),
            makeItem("Next Journal Entry",
                     action: #selector(DocumentWindowController.openNextJournalEntry(_:)),
                     keyEquivalent: arrow(NSRightArrowFunctionKey),
                     modifiers: [.command, .option],
                     symbol: "chevron.right.circle"),
            .separator(),
        ]
        goJournalItems.forEach(menu.addItem)
        goJournalItems.forEach { $0.isHidden = !JournalSetting.isEnabled }
        journalMenuItems += goJournalItems

        menu.addItem(makeItem("Up",
                              action: #selector(NSResponder.scrollLineUp(_:)),
                              keyEquivalent: arrow(NSUpArrowFunctionKey),
                              modifiers: [],
                              symbol: "arrow.up"))
        menu.addItem(makeItem("Down",
                              action: #selector(NSResponder.scrollLineDown(_:)),
                              keyEquivalent: arrow(NSDownArrowFunctionKey),
                              modifiers: [],
                              symbol: "arrow.down"))
        menu.addItem(makeItem("Page Up",
                              action: #selector(NSResponder.scrollPageUp(_:)),
                              keyEquivalent: arrow(NSPageUpFunctionKey),
                              modifiers: [],
                              symbol: "chevron.up.square"))
        menu.addItem(makeItem("Page Down",
                              action: #selector(NSResponder.scrollPageDown(_:)),
                              keyEquivalent: arrow(NSPageDownFunctionKey),
                              modifiers: [],
                              symbol: "chevron.down.square"))

        menu.addItem(.separator())

        menu.addItem(makeItem("Previous Item",
                              action: #selector(MarkdownWebView.mdScrollPreviousHeading(_:)),
                              keyEquivalent: arrow(NSUpArrowFunctionKey),
                              modifiers: .option,
                              symbol: "arrow.up.document"))
        menu.addItem(makeItem("Next Item",
                              action: #selector(MarkdownWebView.mdScrollNextHeading(_:)),
                              keyEquivalent: arrow(NSDownArrowFunctionKey),
                              modifiers: .option,
                              symbol: "arrow.down.document"))

        menu.addItem(.separator())

        menu.addItem(makeItem("Top of Document",
                              action: #selector(NSResponder.scrollToBeginningOfDocument(_:)),
                              keyEquivalent: arrow(NSUpArrowFunctionKey),
                              modifiers: .command,
                              symbol: "arrow.up.to.line"))
        menu.addItem(makeItem("Bottom of Document",
                              action: #selector(NSResponder.scrollToEndOfDocument(_:)),
                              keyEquivalent: arrow(NSDownArrowFunctionKey),
                              modifiers: .command,
                              symbol: "arrow.down.to.line"))

        let goItem = NSMenuItem(title: goTitle, action: nil, keyEquivalent: "")
        goItem.submenu = menu

        let insertIndex = mainMenu.items.firstIndex(where: {
            Self.windowMenuTitles.contains($0.title)
        }) ?? mainMenu.items.count
        mainMenu.insertItem(goItem, at: insertIndex)
    }

    private func installDeveloperToolsMenuItem() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles) else { return }
        let title = L("Developer Tools")
        let item = NSMenuItem(title: title,
                              action: #selector(toggleDeveloperTools(_:)),
                              keyEquivalent: "i")
        item.keyEquivalentModifierMask = [.command, .option]
        item.target = self
        if let image = NSImage(systemSymbolName: "hammer", accessibilityDescription: title) {
            image.isTemplate = true
            item.image = image
        }
        viewMenu.addItem(.separator())
        viewMenu.addItem(item)
    }

    @objc private func toggleDeveloperTools(_ sender: Any?) {
        guard let webView = WebInspector.targetWebView(in: NSApp.keyWindow) else { return }
        WebInspector.toggle(webView)
    }

    private func installViewMenuItemIcons() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles) else { return }
        let icons: [(titles: Set<String>, symbol: String)] = [
            (["Actual Size", "实际大小"], "magnifyingglass"),
            (["Zoom In", "放大"], "plus.magnifyingglass"),
            (["Zoom Out", "缩小"], "minus.magnifyingglass"),
            (["Always on Top", "始终置顶"], "pin")
        ]
        for (titles, symbol) in icons {
            guard let item = viewMenu.items.first(where: { titles.contains($0.title) }),
                  let image = NSImage(systemSymbolName: symbol,
                                      accessibilityDescription: item.title)
            else { continue }
            image.isTemplate = true
            item.image = image
        }
    }

    private func installAppearanceMenuItems() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles),
              viewMenu.items.first(where: {
                  Self.appearanceMenuTitles.contains($0.title)
              }) == nil else { return }

        let appearanceTitle = L("Appearance")
        let appearanceItem = NSMenuItem(title: appearanceTitle, action: nil, keyEquivalent: "")
        if let image = NSImage(systemSymbolName: "circle.lefthalf.filled",
                               accessibilityDescription: appearanceTitle) {
            image.isTemplate = true
            appearanceItem.image = image
        }

        let submenu = NSMenu(title: appearanceTitle)
        for mode in AppearanceMode.allCases {
            let item = NSMenuItem(title: mode.title,
                                  action: #selector(selectAppearanceMode(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            submenu.addItem(item)

            switch mode {
            case .automatic:
                automaticAppearanceMenuItem = item
            case .light:
                lightAppearanceMenuItem = item
            case .dark:
                darkAppearanceMenuItem = item
            }
        }
        appearanceItem.submenu = submenu
        viewMenu.insertItem(appearanceItem, at: 0)
        viewMenu.insertItem(.separator(), at: 1)
        syncAppearanceMenuState()
    }

    private func installContentWidthMenuItems() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles),
              viewMenu.items.first(where: {
                  Self.contentWidthMenuTitles.contains($0.title)
              }) == nil else { return }

        let widthTitle = L("Content Width")
        let widthItem = NSMenuItem(title: widthTitle, action: nil, keyEquivalent: "")
        if let image = NSImage(systemSymbolName: "arrow.left.and.right.text.vertical",
                               accessibilityDescription: widthTitle) {
            image.isTemplate = true
            widthItem.image = image
        }

        let submenu = NSMenu(title: widthTitle)
        for setting in ContentWidthSetting.allCases {
            let item = NSMenuItem(title: setting.title,
                                  action: #selector(selectContentWidthSetting(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = setting.rawValue
            submenu.addItem(item)

            switch setting {
            case .narrow:
                narrowContentWidthMenuItem = item
            case .normal:
                normalContentWidthMenuItem = item
            case .fullWidth:
                fullContentWidthMenuItem = item
            }
        }
        widthItem.submenu = submenu
        let insertIndex = viewMenu.items
            .firstIndex(where: { Self.appearanceMenuTitles.contains($0.title) })
            .map { $0 + 1 } ?? 0
        viewMenu.insertItem(widthItem, at: insertIndex)
        syncContentWidthMenuState()
    }

    private static let themeMenu = NSMenu(title: "Theme")

    /// View ▸ Theme after Content Width: every theme, built-in first, then
    /// the reader's own. Rebuilt each time it opens (see `menuNeedsUpdate`),
    /// which also re-reads the themes folder.
    private func installThemeMenuItem() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles),
              !viewMenu.items.contains(where: { $0.submenu === Self.themeMenu }) else { return }
        let title = L("Theme")
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: title) {
            image.isTemplate = true
            item.image = image
        }
        Self.themeMenu.delegate = self
        item.submenu = Self.themeMenu
        let insertIndex = viewMenu.items
            .firstIndex(where: { Self.contentWidthMenuTitles.contains($0.title) })
            .map { $0 + 1 } ?? 0
        viewMenu.insertItem(item, at: insertIndex)
    }

    private func rebuildThemeMenu(_ menu: NSMenu, catalog: [String: Theme]) {
        menu.removeAllItems()
        let appliedID = SettingsModel.shared.appliedTheme.id
        func add(_ title: String, _ applied: ThemeLibrary.Applied) {
            let item = NSMenuItem(title: title, action: #selector(selectThemeFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = applied
            item.state = applied.id == appliedID ? .on : .off
            menu.addItem(item)
        }
        for preset in ThemePreset.all {
            add(L(preset.name), .builtIn(preset))
        }
        menu.addItem(.separator())
        let userThemes = ThemeLibrary.userThemes(in: catalog)
        for theme in userThemes {
            add(theme.name, .user(theme))
        }
        if !userThemes.isEmpty { menu.addItem(.separator()) }
        let open = NSMenuItem(title: L("Open Themes Folder"),
                              action: #selector(openThemesFolder(_:)), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
    }

    @objc private func selectThemeFromMenu(_ sender: NSMenuItem) {
        switch sender.representedObject as? ThemeLibrary.Applied {
        case .builtIn(let preset): SettingsModel.shared.applyPreset(preset)
        case .user(let theme): SettingsModel.shared.applyUserTheme(theme)
        case nil: break
        }
    }

    @objc private func openThemesFolder(_ sender: Any?) {
        let folder = ThemeLibrary.userDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private func applyAppearanceMode(_ mode: AppearanceMode, reloadPreviews: Bool) {
        let appearance = mode.appearance
        NSApp.appearance = appearance
        for window in NSApp.windows {
            window.appearance = appearance
        }
        syncAppearanceMenuState()
        if reloadPreviews {
            reloadDocumentPreviewsForSettingChange()
        }
        // Themed chrome (titlebar treatment, sidebar accents) is resolved
        // per scheme; an appearance switch must re-apply it immediately.
        applyThemeColorsSetting()
    }

    private func syncAppearanceMenuState() {
        let mode = AppearanceMode.current
        automaticAppearanceMenuItem?.state = mode == .automatic ? .on : .off
        lightAppearanceMenuItem?.state = mode == .light ? .on : .off
        darkAppearanceMenuItem?.state = mode == .dark ? .on : .off
    }

    private func syncContentWidthMenuState() {
        let setting = ContentWidthSetting.current
        narrowContentWidthMenuItem?.state = setting == .narrow ? .on : .off
        normalContentWidthMenuItem?.state = setting == .normal ? .on : .off
        fullContentWidthMenuItem?.state = setting == .fullWidth ? .on : .off
    }

    /// Content Width resizes open pages in place rather than reloading them,
    /// so the column animates.
    private func applyContentWidthToOpenDocuments() {
        NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
            .forEach { $0.applyContentWidth() }
    }

    private func reloadDocumentPreviewsForSettingChange() {
        guard coalescedReloadDepth == 0 else {
            needsCoalescedPreviewReload = true
            return
        }
        NSDocumentController.shared.documents
            .flatMap(\.windowControllers)
            .compactMap { $0 as? DocumentWindowController }
            .forEach { $0.reloadPreviewForSettingChange() }
    }

    /// Runs `body` with preview reloads held back, then issues at most one.
    /// Applying a theme preset changes colors, appearance, the reading face
    /// and the body weight, and each of those would otherwise re-render
    /// every open document on its own.
    func withCoalescedPreviewReloads(_ body: () -> Void) {
        coalescedReloadDepth += 1
        body()
        coalescedReloadDepth -= 1
        guard coalescedReloadDepth == 0, needsCoalescedPreviewReload else { return }
        needsCoalescedPreviewReload = false
        reloadDocumentPreviewsForSettingChange()
    }

    private func installAppMenuItems() {
        checkForUpdatesMenuItem?.target = updaterController
        checkForUpdatesMenuItem?.action = #selector(SPUStandardUpdaterController.checkForUpdates(_:))

        guard let updatesItem = checkForUpdatesMenuItem,
              let appMenu = updatesItem.menu
        else { return }

        let cliItem = NSMenuItem(title: L("Install CLI..."),
                                 action: #selector(installCommandLineTools(_:)),
                                 keyEquivalent: "")
        cliItem.target = self
        appMenu.insertItem(cliItem, at: appMenu.index(of: updatesItem) + 1)

        let skillItem = NSMenuItem(title: L("Install AI Skills…"),
                                   action: #selector(installAgentSkills(_:)),
                                   keyEquivalent: "")
        skillItem.target = self
        appMenu.insertItem(skillItem, at: appMenu.index(of: cliItem) + 1)

        let samplesItem = NSMenuItem(title: L("Open Sample Documents"),
                                     action: #selector(openSampleDocuments(_:)),
                                     keyEquivalent: "")
        samplesItem.target = self
        appMenu.insertItem(samplesItem, at: appMenu.index(of: skillItem) + 1)
    }

    /// Copies the bundled samples (`SampleDocuments`) to Application Support,
    /// keeping any the user has edited, and opens that folder in a window.
    @objc private func openSampleDocuments(_ sender: Any?) {
        do {
            guard let source = SampleDocuments.bundledFolder() else {
                throw CocoaError(.fileNoSuchFile)
            }
            let destination = try SampleDocuments.defaultDestination()
            try SampleDocuments.install(from: source, to: destination)
            openFolder(destination)
        } catch {
            let alert = NSAlert()
            alert.messageText = L("Couldn’t open the sample documents")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func installWhatsNewMenuItem() {
        guard let helpMenu = NSApp.helpMenu,
              helpMenu.items.first(where: { $0.action == #selector(showWhatsNew(_:)) }) == nil
        else { return }

        let item = NSMenuItem(title: L("What’s New in Daisy"),
                              action: #selector(showWhatsNew(_:)),
                              keyEquivalent: "")
        item.target = self
        helpMenu.addItem(item)
    }

    @objc private func showWhatsNew(_ sender: Any?) {
        WhatsNewWindow.present(over: activeDocumentWindowController?.window)
    }

    private func installSidebarViewMenuItems() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles) else { return }

        if let existing = viewMenu.items.first(where: {
            Self.showSidebarMenuTitles.contains($0.title)
        }) {
            viewMenu.removeItem(existing)
        }
        guard viewMenu.items.first(where: { $0.action == #selector(toggleSidebarFromMenu(_:)) }) == nil else {
            return
        }

        let insertIndex = (viewMenu.items.firstIndex(where: { $0.isSeparatorItem }) ?? -1) + 1

        // Plain ⌘L: the panes below stay on ⌃⌘, and ⌘B — the chord this
        // would otherwise want — belongs to Format › Bold, which swallows it
        // even while disabled instead of falling through to this menu.
        let toggle = makeSidebarViewMenuItem(title: L("Toggle Sidebar"),
                                             symbol: "sidebar.leading",
                                             keyEquivalent: "l",
                                             modifiers: [.command],
                                             action: #selector(toggleSidebarFromMenu(_:)))
        viewMenu.insertItem(toggle, at: insertIndex)

        let outline = makeSidebarViewMenuItem(title: L("Table of Contents"),
                                              symbol: "list.bullet.indent",
                                              keyEquivalent: "1",
                                              modifiers: [.command],
                                              action: #selector(selectOutlineMode(_:)))
        viewMenu.insertItem(outline, at: insertIndex + 1)
        outlineMenuItem = outline

        let files = makeSidebarViewMenuItem(title: L("Project Navigator"),
                                            symbol: "folder",
                                            keyEquivalent: "2",
                                            modifiers: [.command],
                                            action: #selector(selectFilesMode(_:)))
        viewMenu.insertItem(files, at: insertIndex + 2)
        filesMenuItem = files

        // ⇧⌘I: ⌘I is Italic and ⌥⌘I the Web Inspector.
        let tasks = makeSidebarViewMenuItem(title: L("Agenda"),
                                            symbol: "checklist",
                                            keyEquivalent: "i",
                                            modifiers: [.shift, .command],
                                            action: #selector(toggleTasksFromMenu(_:)))
        viewMenu.insertItem(tasks, at: insertIndex + 3)
        tasksMenuItem = tasks

        let references = makeSidebarViewMenuItem(title: L("References"),
                                                 symbol: "link",
                                                 keyEquivalent: "r",
                                                 modifiers: [.shift, .command],
                                                 action: #selector(toggleReferencesFromMenu(_:)))
        viewMenu.insertItem(references, at: insertIndex + 4)
        referencesMenuItem = references

        let comments = makeSidebarViewMenuItem(title: L("Comments"),
                                               symbol: "text.bubble",
                                               keyEquivalent: "c",
                                               modifiers: [.control, .command],
                                               action: #selector(toggleCommentsFromMenu(_:)))
        viewMenu.insertItem(comments, at: insertIndex + 5)
        commentsMenuItem = comments

        viewMenu.insertItem(.separator(), at: insertIndex + 6)
    }

    private func installEditModeMenuItem() {
        guard let viewMenu = topLevelSubmenu(matching: Self.viewMenuTitles),
              viewMenu.items.first(where: {
                  $0.action == #selector(toggleEditModeFromMenu(_:))
              }) == nil else { return }

        let item = NSMenuItem(title: L("Toggle Edit Mode"),
                              action: #selector(toggleEditModeFromMenu(_:)),
                              keyEquivalent: "e")
        item.keyEquivalentModifierMask = [.command]
        item.target = self

        // Sent down the responder chain: the window validates it.
        let hideCompleted = NSMenuItem(title: L("Hide Completed Tasks"),
                                       action: #selector(DocumentWindowController.toggleHideCompletedTasks(_:)),
                                       keyEquivalent: "h")
        hideCompleted.keyEquivalentModifierMask = [.shift, .command]

        let hiddenFiles = NSMenuItem(title: L("Toggle Hidden Files"),
                                     action: #selector(DocumentWindowController.toggleHiddenFiles(_:)),
                                     keyEquivalent: ".")
        hiddenFiles.keyEquivalentModifierMask = [.shift, .command]

        // Also down the responder chain: the split view controller presents.
        let present = NSMenuItem(title: L("Present"),
                                 action: #selector(MainSplitViewController.presentSlides(_:)),
                                 keyEquivalent: "p")
        present.keyEquivalentModifierMask = [.option, .command]
        let presentFromCurrent = NSMenuItem(title: L("Present from Current Slide"),
                                            action: #selector(MainSplitViewController.presentSlidesFromCurrentSlide(_:)),
                                            keyEquivalent: "p")
        presentFromCurrent.keyEquivalentModifierMask = [.shift, .option, .command]
        let slidePreview = NSMenuItem(title: L("Slide Preview"),
                                      action: #selector(MainSplitViewController.toggleSlidePreview(_:)),
                                      keyEquivalent: "9")
        slidePreview.keyEquivalentModifierMask = [.command]

        let insertIndex = viewMenu.items.firstIndex(where: {
            Self.actualSizeMenuTitles.contains($0.title)
        }) ?? viewMenu.numberOfItems
        viewMenu.insertItem(item, at: insertIndex)
        viewMenu.insertItem(hideCompleted, at: insertIndex + 1)
        viewMenu.insertItem(hiddenFiles, at: insertIndex + 2)
        viewMenu.insertItem(present, at: insertIndex + 3)
        viewMenu.insertItem(presentFromCurrent, at: insertIndex + 4)
        viewMenu.insertItem(slidePreview, at: insertIndex + 5)
        viewMenu.insertItem(.separator(), at: insertIndex + 6)
    }

    @objc private func toggleEditModeFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.toggleEditMode()
    }

    private func installFormatMenu() {
        guard let mainMenu = NSApp.mainMenu,
              topLevelMenuItem(matching: Self.formatMenuTitles) == nil else { return }

        func item(_ titleKey: String,
                  command: String,
                  key: String = "",
                  modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
            let item = NSMenuItem(title: L(titleKey),
                                  action: #selector(formatMarkdownFromMenu(_:)),
                                  keyEquivalent: key)
            item.target = self
            item.representedObject = command
            item.keyEquivalentModifierMask = modifiers
            return item
        }

        let formatTitle = L("Format")
        let menu = NSMenu(title: formatTitle)
        // ⇧⌘3/4/5 are captured system-wide for screenshots and ⌘` cycles
        // app windows (HIG), so headings live on ⌥⌘ and inline code on ⌥⌘C.
        // ⇧⌘M is Insert ▸ Comment.
        menu.addItem(item("Body", command: "h0", key: "0", modifiers: [.option, .command]))
        menu.addItem(item("Heading 1", command: "h1", key: "1", modifiers: [.option, .command]))
        menu.addItem(item("Heading 2", command: "h2", key: "2", modifiers: [.option, .command]))
        menu.addItem(item("Heading 3", command: "h3", key: "3", modifiers: [.option, .command]))
        menu.addItem(.separator())
        menu.addItem(item("Bold", command: "bold", key: "b"))
        menu.addItem(item("Italic", command: "italic", key: "i"))
        menu.addItem(item("Strikethrough", command: "strikethrough", key: "x", modifiers: [.shift, .command]))
        menu.addItem(item("Inline Code", command: "code", key: "c", modifiers: [.option, .command]))
        menu.addItem(item("Link", command: "link"))
        menu.addItem(.separator())
        menu.addItem(item("Bulleted List", command: "bulletList", key: "7", modifiers: [.shift, .command]))
        menu.addItem(item("Numbered List", command: "orderedList", key: "9", modifiers: [.shift, .command]))
        menu.addItem(item("Checklist", command: "taskList", key: "l", modifiers: [.shift, .command]))
        menu.addItem(item("Block Quote", command: "quote", key: "'"))

        let rootItem = NSMenuItem(title: formatTitle, action: nil, keyEquivalent: "")
        rootItem.submenu = menu
        let insertIndex = mainMenu.items.firstIndex(where: {
            Self.viewMenuTitles.contains($0.title)
        }) ?? mainMenu.items.count
        mainMenu.insertItem(rootItem, at: insertIndex)
    }

    /// Insert menu for block-level content, placed right after Format.
    private func installInsertMenu() {
        guard let mainMenu = NSApp.mainMenu,
              topLevelMenuItem(matching: Self.insertMenuTitles) == nil else { return }

        func item(_ titleKey: String, symbol: String, action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: L(titleKey), action: action, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: L(titleKey))
            return item
        }

        let insertTitle = L("Insert")
        let menu = NSMenu(title: insertTitle)
        menu.addItem(item("Image…", symbol: "photo", action: #selector(insertImageFromMenu(_:))))
        menu.addItem(item("Link to File…", symbol: "link", action: #selector(insertLinkToFileFromMenu(_:))))
        menu.addItem(item("Code Block", symbol: "curlybraces.square", action: #selector(insertCodeBlockFromMenu(_:))))
        menu.addItem(item("Table", symbol: "tablecells", action: #selector(insertTableFromMenu(_:))))
        let comment = item("Comment", symbol: "text.bubble", action: #selector(insertCommentFromMenu(_:)))
        comment.keyEquivalent = "m"
        comment.keyEquivalentModifierMask = [.shift, .command]
        menu.addItem(comment)
        // Journal entries only; hidden with the Journal extension.
        let carryOverItems: [NSMenuItem] = [
            .separator(),
            item("Unfinished Tasks from Earlier Days", symbol: "arrow.uturn.forward.square",
                 action: #selector(insertCarriedOverTasksFromMenu(_:))),
        ]
        carryOverItems.forEach(menu.addItem)
        carryOverItems.forEach { $0.isHidden = !JournalSetting.isEnabled }
        journalMenuItems += carryOverItems

        let rootItem = NSMenuItem(title: insertTitle, action: nil, keyEquivalent: "")
        rootItem.submenu = menu
        let insertIndex = topLevelMenuItem(matching: Self.formatMenuTitles)
            .flatMap { mainMenu.items.firstIndex(of: $0) }
            .map { $0 + 1 } ?? mainMenu.items.count
        mainMenu.insertItem(rootItem, at: insertIndex)
    }

    /// Edit ▸ Copy Comments for AI, straight under Copy.
    private func installCopyCommentsMenuItem() {
        guard let editMenu = topLevelSubmenu(matching: Self.editMenuTitles),
              editMenu.items.first(where: {
                  $0.action == #selector(DocumentWindowController.copyCommentsForAI(_:))
              }) == nil else { return }
        // Sent down the responder chain: the window validates it.
        let item = NSMenuItem(title: L("Copy Comments for AI"),
                              action: #selector(DocumentWindowController.copyCommentsForAI(_:)),
                              keyEquivalent: "c")
        item.keyEquivalentModifierMask = [.shift, .command]
        let copyIndex = editMenu.items.firstIndex { $0.action == #selector(NSText.copy(_:)) }
        editMenu.insertItem(item, at: copyIndex.map { $0 + 1 } ?? editMenu.numberOfItems)
    }

    @objc private func insertImageFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.insertImageFromMenu()
    }

    @objc private func insertLinkToFileFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.insertLinkToFileFromMenu()
    }

    @objc private func insertCommentFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.formatMarkdown("comment")
    }

    @objc private func insertCodeBlockFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.insertCodeBlockFromMenu()
    }

    @objc private func insertTableFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.insertTableFromMenu()
    }

    @objc private func insertCarriedOverTasksFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.insertCarriedOverTasksFromMenu()
    }

    @objc private func openLinkAtCaretFromMenu(_ sender: Any?) {
        activeDocumentWindowController?.openLinkAtCaretFromMenu()
    }

    @objc private func formatMarkdownFromMenu(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String else { return }
        activeDocumentWindowController?.formatMarkdown(command)
    }

    private func makeSidebarViewMenuItem(title: String,
                                         symbol: String,
                                         keyEquivalent: String,
                                         modifiers: NSEvent.ModifierFlags = [.control, .command],
                                         action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        // ⌥⌘1–3 belong to Format headings.
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            image.isTemplate = true
            item.image = image
        }
        return item
    }

    private func syncSidebarViewMenuState() {
        guard let state = activeDocumentWindowController?.sidebarMenuState else {
            outlineMenuItem?.state = .off
            filesMenuItem?.state = .off
            tasksMenuItem?.state = .off
            referencesMenuItem?.state = .off
            commentsMenuItem?.state = .off
            return
        }
        tasksMenuItem?.state = activeDocumentWindowController?.isTasksVisible == true ? .on : .off
        referencesMenuItem?.state = activeDocumentWindowController?.isReferencesVisible == true ? .on : .off
        commentsMenuItem?.state = activeDocumentWindowController?.isCommentsVisible == true ? .on : .off
        outlineMenuItem?.state = (state.sidebarVisible && state.mode == .outline) ? .on : .off
        filesMenuItem?.state = (state.sidebarVisible && state.mode == .files) ? .on : .off
    }

    private func L(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    private func topLevelMenuItem(matching titles: Set<String>) -> NSMenuItem? {
        NSApp.mainMenu?.items.first { titles.contains($0.title) }
    }

    private func topLevelSubmenu(matching titles: Set<String>) -> NSMenu? {
        topLevelMenuItem(matching: titles)?.submenu
    }

    private static let fileMenuTitles: Set<String> = ["File", "文件"]
    private static let viewMenuTitles: Set<String> = ["View", "显示"]
    private static let windowMenuTitles: Set<String> = ["Window", "窗口"]
    private static let formatMenuTitles: Set<String> = ["Format", "格式"]
    private static let insertMenuTitles: Set<String> = ["Insert", "插入"]
    private static let editMenuTitles: Set<String> = ["Edit", "编辑"]
    private static let goMenuTitles: Set<String> = ["Go", "前往"]
    private static let appearanceMenuTitles: Set<String> = ["Appearance", "外观"]
    private static let contentWidthMenuTitles: Set<String> = ["Content Width", "内容宽度"]
    private static let showSidebarMenuTitles: Set<String> = ["Show Sidebar", "显示边栏"]
    private static let actualSizeMenuTitles: Set<String> = ["Actual Size", "实际大小"]
}


extension AppDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === Self.bookmarksMenu {
            rebuildBookmarksMenu(menu)
            return
        }
        if menu === Self.themeMenu {
            // Pick up an edited or deleted theme file first (BR-16). One
            // read of the folder serves both.
            let catalog = ThemeLibrary.catalog()
            SettingsModel.shared.refreshAppliedUserTheme(catalog: catalog)
            rebuildThemeMenu(menu, catalog: catalog)
            return
        }
        guard menu === NSApp.windowsMenu else { return }
        let entries = menu.items.compactMap { item -> (NSMenuItem, URL)? in
            guard let window = item.target as? NSWindow,
                  let controller = window.windowController as? DocumentWindowController,
                  let url = controller.currentFileURL else { return nil }
            return (item, url)
        }
        for (item, url) in entries {
            let duplicates = entries.filter { $0.1.lastPathComponent == url.lastPathComponent }
            guard duplicates.count > 1 else {
                item.title = url.lastPathComponent
                continue
            }
            let parents = url.deletingLastPathComponent().pathComponents.filter { $0 != "/" }
            var count = 1
            while count < parents.count {
                let suffix = parents.suffix(count).joined(separator: "/")
                let ambiguous = duplicates.contains { other in
                    other.1 != url && other.1.deletingLastPathComponent().pathComponents
                        .suffix(count).joined(separator: "/") == suffix
                }
                if !ambiguous { break }
                count += 1
            }
            item.title = "\(url.lastPathComponent) (\(parents.suffix(count).joined(separator: "/")))"
        }
    }
}
