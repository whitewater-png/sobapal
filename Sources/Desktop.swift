import AppKit
import Carbon.HIToolbox

// Register only the three chosen chords. No keystroke monitoring or input permission.
final class PetKeys {
    private var refs = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    weak var owner: App?
    /// P・M・J の 3 つがそろっていれば有効。K（呼ぶ）は他のアプリと重なっても、ほかの 3 つは使える
    var active: Bool { SummonLogic.keysActive(registered: refs.count) }
    var summonReady: Bool { SummonLogic.summonReady(registered: refs.count) }
    func stop() {
        refs.forEach { UnregisterEventHotKey($0) }; refs.removeAll()
        if let handler { RemoveEventHandler(handler) }; handler = nil
    }
    deinit { stop() }
    func start(_ app: App) -> Bool {
        stop(); owner = app
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr, key.signature == 0x44735074 else { return OSStatus(eventNotHandledErr) }
            let id = key.id
            let keys = Unmanaged<PetKeys>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { [weak keys] in
                guard let keys, keys.active, let app = keys.owner, NSApp.modalWindow == nil else { return }
                switch id {
                case 1: if app.petHidden { app.revealPet() } else { app.hidePet(minutes:0); app.inbox.record("キャラクターを隠しました。⌃⌥⌘P で戻せます。") }
                case 2: app.askMemo()
                case 3: app.openChat()
                case 4: app.summonPet()
                default: break
                }
            }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return false }
        for (i,key) in [kVK_ANSI_P,kVK_ANSI_M,kVK_ANSI_J,kVK_ANSI_K].enumerated() {
            var ref: EventHotKeyRef?
            let ok = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature:0x44735074,id:UInt32(i+1)), GetApplicationEventTarget(), 0, &ref) == noErr
            if ok, let ref { refs.append(ref) }
            else if SummonLogic.mustRegister(index: i) { stop(); return false }       // K だけ重なっていても、ほかの 3 つは使えるようにする
        }
        return true
    }
}

extension App {
    static let initialPreferences: [String:Any] = [
        "petScale":1.0,"petOpacity":1.0,"petEco":true,"petTop":true,"walkSpeed":1.0,"walkRate":1.0,"chatRate":1.0,
        "bubbleSeconds":6.0,"bubbleFont":14.0,"workMinutes":25,"restMinutes":5,"petMood":0,"petName":"",
        "petChime":false,"petPass":false,"petStill":false,"petFade":false,"petDodge":false,"petShareHide":false
    ]
    // Standard first-responder actions also work in the secure Keychain dialog.
    func installEditingCommands() {
        let menu = NSApp.mainMenu ?? NSMenu()
        if menu.items.isEmpty { menu.addItem(withTitle:"Deskpet",action:nil,keyEquivalent:"").submenu = NSMenu(title:"Deskpet") }
        guard !menu.items.contains(where:{$0.submenu?.items.contains(where:{$0.action == #selector(NSText.paste(_:))}) == true}) else { return }
        let edit = NSMenu(title:"編集")
        for (name,action,key) in [("カット",#selector(NSText.cut(_:)),"x"),("コピー",#selector(NSText.copy(_:)),"c"),("ペースト",#selector(NSText.paste(_:)),"v"),("すべてを選択",#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:name,action:action,keyEquivalent:key)
        }
        menu.addItem(withTitle:"編集",action:nil,keyEquivalent:"").submenu = edit
        NSApp.mainMenu = menu
    }
    func startDesktop() {
        installEditingCommands()
        onStroke = { [weak self] in self?.companion.stroke() }
        onPress = { [weak self] in self?.companion.press() }
        NotificationCenter.default.addObserver(self,selector:#selector(preferencesChanged),name:Notification.Name("DeskpetPreferences"),object:nil)
        studio.hidePet = { [weak self] n in self?.hidePet(minutes:n) }
        studio.revealPet = { [weak self] in self?.revealPet() }
        studio.petHidden = { [weak self] in self?.petHidden ?? false }
        studio.moveToScreen = { [weak self] screen in self?.movePet(to:screen) }
        studio.manageCharacters = { [weak self] in self?.companion.manage() }
        studio.checkUpdates = { [weak self] in self?.updater.checkNow(userInitiated: true) }
        studio.installUpdate = { [weak self] in self?.updater.promptAndInstall() }
        studio.openReleases = { [weak self] in self?.updater.openReleasesPage() }
        studio.updateSnapshot = { [weak self] in
            self?.updater.snapshot ?? UpdaterSnapshot(currentVersion: "1.3.0", phase: .idle, lastChecked: nil, canInstallInPlace: false)
        }
        studio.meltypeStudio = MeltypeStudioActions(
            readState: { [weak self] in
                guard let b = self?.meltypeBridge else { return MeltypeStudioState() }
                let h = b.health, c = b.config
                return MeltypeStudioState(
                    installed: h.installed, running: h.running, bridgeLive: h.bridgeLive,
                    meltypeVersion: h.meltypeVersion, zenzaiEnabled: h.zenzaiEnabled,
                    zenzaiStateText: h.zenzaiStateText, zenzaiSuspended: h.zenzaiSuspended,
                    zenzaiBypassed: h.zenzaiBypassed, liveConversion: h.liveConversion,
                    detectionLevel: h.detectionLevel, runtimeDomains: h.runtimeDomains,
                    suggestionsCount: h.suggestionsCount, updateVersion: h.updateVersion,
                    autoZenzaiSafeMode: c.autoZenzaiSafeMode, zenzaiGpuYield: c.zenzaiGpuYield,
                    autoDomainRouting: c.autoDomainRouting, bubbleHints: c.bubbleHints,
                    nativeQuickAdd: c.nativeQuickAdd, ambientSuggestions: c.ambientSuggestions,
                    recommitReaction: c.recommitReaction, keepDictionarySync: c.keepDictionarySync,
                    flowProtection: c.flowProtection, appDomainRuleCount: c.appDomains.count
                )
            },
            setFlag: { [weak self] key, val in
                self?.meltypeBridge.updateConfig { c in
                    switch key {
                    case "autoZenzaiSafeMode": c.autoZenzaiSafeMode = val
                    case "zenzaiGpuYield": c.zenzaiGpuYield = val
                    case "autoDomainRouting": c.autoDomainRouting = val
                    case "bubbleHints": c.bubbleHints = val
                    case "nativeQuickAdd": c.nativeQuickAdd = val
                    case "ambientSuggestions": c.ambientSuggestions = val
                    case "recommitReaction": c.recommitReaction = val
                    case "keepDictionarySync": c.keepDictionarySync = val
                    case "flowProtection": c.flowProtection = val
                    default: break
                    }
                }
            },
            addDomainRule: { [weak self] bid, dom in
                self?.meltypeBridge.updateConfig { c in
                    var list = c.appDomains[bid] ?? []
                    if !list.contains(dom) { list.append(dom) }
                    c.appDomains[bid] = list.sorted()
                }
            },
            refreshHealth: { [weak self] in self?.meltypeBridge.requestHealthRefresh() },
            restartMeltype: { [weak self] in self?.meltypeBridge.restartMeltypeToRecoverZenzai() },
            openDictionary: { [weak self] in self?.meltypeBridge.openMeltypeDictionary() },
            openDataFolder: { [weak self] in self?.meltypeBridge.openMeltypeDataFolder() },
            checkUpdate: { [weak self] in self?.meltypeBridge.checkMeltypeUpdateNow() }
        )
        NotificationCenter.default.addObserver(self, selector: #selector(updaterStateChanged), name: Updater.stateChangedNotification, object: nil)
        companion.start()
        if defaults.bool(forKey:"deskpetHotKeys"), !petKeys.start(self) { defaults.set(false, forKey:"deskpetHotKeys"); inbox.record("ショートカットが他のアプリと重複しています。") }
        // LANE-START: perf
        //
        // LANE-START: guard
        guardStart()
        //
        // LANE-START: assist
        //
        // LANE-START: bond
        bond.start()
        //
        // LANE-START: fx
        fxStart()
        //
        // LANE-START: touch
        touchStart()
        //
        if !defaults.bool(forKey:"deskpetWelcomed"), ProcessInfo.processInfo.environment["DESKPET_TEST_MENU"] != "1" {
            DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
                guard let self, !self.quiet.holding, !self.petHidden, NSApp.modalWindow == nil else { return }
                self.showGuide()
            }
        }
    }
    @objc func preferencesChanged() { quiet.refreshSharingIfChanged(); refreshAppearance() }
    @objc func updaterStateChanged() { studio.model.refresh() }
    @objc func checkForUpdates() { updater.checkNow(userInitiated: true) }
    @objc func installAvailableUpdate() { updater.promptAndInstall() }
    @objc func showStudio() { studio.show() }
    @objc func showGuide() {
        let a = NSAlert(); a.messageText = "Deskpet へようこそ"
        a.informativeText = "クリックでごあいさつ、ダブルクリックで会話。ドラッグで好きな場所へ。\n\n右クリックかメニューバーの足あとから、メモや集中タイマーを使えます。ファイルを渡すと、サイズの変化を見守ります。\n\n隠れたときは足あとから呼び戻せます。設定で大きさや性格を選んでみてください。"
        if let image = companion.preview { a.icon = image }
        a.addButton(withTitle:"はじめる"); a.addButton(withTitle:"設定を開く")
        NSApp.activate(ignoringOtherApps:true)
        let choice = a.runModal(); defaults.set(true, forKey:"deskpetWelcomed")
        if choice == .alertSecondButtonReturn { showStudio() }
    }
    @objc func switchKeys() {
        if petKeys.active { petKeys.stop() }
        else if !petKeys.start(self) {
            let a = NSAlert(); a.messageText = "ショートカットを登録できませんでした"; a.informativeText = "ほかのアプリとの重複を確認してください。"; a.runModal()
        }
        defaults.set(petKeys.active, forKey:"deskpetHotKeys")
    }
    @objc func hideFromMenu(_ sender:NSMenuItem) { hidePet(minutes:sender.tag) }
    @objc func bringBack() { revealPet() }
    @objc func togglePass() { defaults.set(!defaults.bool(forKey:"petPass"),forKey:"petPass"); preferencesChanged() }
    @objc func managePets() { companion.manage() }
    @objc func askClipboardAI(_ sender: NSMenuItem) {
        let modes: [ChatLogic.ClipboardPromptMode] = [.summarize, .translate, .polish]
        let idx = sender.tag
        guard modes.indices.contains(idx) else { return }
        chat.askClipboard(mode: modes[idx])
    }
    @objc func transformSelectionAI(_ sender: NSMenuItem) {
        let modes: [ChatLogic.ClipboardPromptMode] = [.polish, .translate, .polite]
        let idx = sender.tag
        guard modes.indices.contains(idx) else { return }
        chat.transformSelection(mode: modes[idx])
    }
    @objc func runClipboardOCR() { localOCR.recognizeClipboardImage() }
    @objc func runMeltypeMenuAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        meltypeBridge.performClockAction(id)
    }
    @objc func restartMeltypeFromMenu() { meltypeBridge.restartMeltypeToRecoverZenzai() }
    func desktopMenu(_ menu:NSMenu) {
        @discardableResult func add(_ title:String,_ action:Selector?,_ m:NSMenu,_ key:String = "") -> NSMenuItem {
            let row = m.addItem(withTitle:title,action:action,keyEquivalent:key); row.target = self; return row
        }
        func group(_ title:String, in parent:NSMenu) -> NSMenu {
            let sub = NSMenu(title:title); add(title,nil,parent).submenu = sub; return sub
        }
        if petHidden { add("キャラクターを呼び戻す",#selector(bringBack),menu) }
        if defaults.bool(forKey:"petPass") { add("クリック透過を解除",#selector(togglePass),menu) }
        if let rel = updater.latestRelease {
            add("アップデートがあります（v\(rel.version)）…",#selector(installAvailableUpdate),menu)
            menu.addItem(.separator())
        }
        add("話しかける…",#selector(openChat),menu)
        let clipAI = group("クリップボード／選択文を AI に聞く",in:menu)
        for (i, mode) in ([ChatLogic.ClipboardPromptMode.summarize, .translate, .polish]).enumerated() {
            add("クリップボード：" + mode.title,#selector(askClipboardAI(_:)),clipAI).tag = i
        }
        clipAI.addItem(.separator())
        for (i, mode) in ([ChatLogic.ClipboardPromptMode.polish, .translate, .polite]).enumerated() {
            add("選択文を差し替え：" + mode.title,#selector(transformSelectionAI(_:)),clipAI).tag = i
        }
        clipAI.addItem(.separator())
        add("クリップボード画像から文字を読み取る（OCR）",#selector(runClipboardOCR),clipAI)
        aiHistory.fillMenu(menu)
        add("メモを預ける…",#selector(askMemo),menu); memos.fillMenu(menu)
        add("メモをキープする…",#selector(askKeep),menu); keeps.fillMenu(menu)
        pocket.fillMenu(menu)
        add(pomodoro.menuTitle,#selector(togglePomodoro),menu)
        if pomodoro.running { add(pomodoro.pauseMenuTitle,#selector(pauseTimer),menu) }
        inbox.fillMenu(menu)
        menu.addItem(.separator())
        // LANE-MENU-TOP: perf
        //
        // LANE-MENU-TOP: guard
        //
        // LANE-MENU-TOP: assist
        launcher.fillMenu(menu)
        clockAction.fillMenu(menu)                                            // クロックアクションを設定…（Clock.swift）
        if meltypeBridge.isMeltypeInstalled {
            let mt = group("Meltype 連携", in: menu)
            let items: [(String, String)] = [
                ("クイック語句登録…", "meltype-quick-add"),
                ("Meltype 辞書・設定を開く…", "meltype-dict"),
                ("選択語・直前語の「判定を調べる」…", "meltype-judge"),
                ("選択語・直前語を「英字のまま」で学習", "meltype-learn-en"),
                ("選択語・直前語を「かなにする」で学習", "meltype-learn-jp"),
                ("ライブ変換 ON/OFF を切替", "meltype-toggle-live"),
                ("Zenzai ニューラル変換 ON/OFF を切替", "meltype-toggle-zenzai"),
                ("自動判定の強さを切替", "meltype-level-cycle"),
            ]
            for (title, actionID) in items {
                let it = add(title, #selector(runMeltypeMenuAction(_:)), mt)
                it.representedObject = actionID
            }
            if meltypeBridge.health.zenzaiSuspended {
                mt.addItem(.separator())
                add("Meltype を再起動して Zenzai を復帰", #selector(restartMeltypeFromMenu), mt)
            }
        }
        //
        // LANE-MENU-TOP: bond
        //
        // LANE-MENU-TOP: fx
        //
        // LANE-MENU-TOP: touch
        //
        let play = group("ふれあい",in:menu)
        add("手を振って",#selector(wave),play); add("何か話して",#selector(talk),play)
        shelf.fillMenu(play); add("キャラクターと台詞を管理…",#selector(managePets),play)
        let jobs = group("作業と今日の記録",in:menu)
        // LANE-MENU-PLAY: perf
        //
        // LANE-MENU-PLAY: guard
        //
        // LANE-MENU-PLAY: assist
        add("ここへおいで",#selector(summonFromMenu),play)
        //
        // LANE-MENU-PLAY: bond
        add(bond.menuLine,nil,play).isEnabled = false
        //
        // LANE-MENU-PLAY: fx
        //
        // LANE-MENU-PLAY: touch
        //
        let infos:[String?] = [stats.menuLine,macWatch.statusLine,signals.statusText(),autoWatch.statusText,drop.statusText,quiet.statusText]
        for text in infos.compactMap({$0}) where !text.isEmpty { add(text,nil,jobs).isEnabled = false }
        autoWatch.fillJobs(jobs); drop.fillJobs(jobs)
        // LANE-MENU-JOBS: perf
        //
        // LANE-MENU-JOBS: guard
        if let t = awake.statusText { add(t,nil,jobs).isEnabled = false }
        //
        // LANE-MENU-JOBS: assist
        let breakItem = add("今日はもう休憩を言わない",#selector(toggleBreakMute),jobs); breakItem.state = breakMutedToday ? .on : .off
        //
        // LANE-MENU-JOBS: bond
        //
        // LANE-MENU-JOBS: fx
        //
        // LANE-MENU-JOBS: touch
        //
        if !petHidden {
            let h = group("しばらく隠れる",in:menu)
            for n in [5,30,60,0] { add(n == 0 ? "呼び戻すまで" : "\(n)分間",#selector(hideFromMenu(_:)),h).tag = n }
        }
        menu.addItem(.separator())
        mo.fillMenu(menu)
        add("設定…",#selector(showStudio),menu,",")
        add("アップデートを確認…",#selector(checkForUpdates),menu)
        let help = group("使い方とショートカット",in:menu)
        add("はじめての Deskpet…",#selector(showGuide),help)
        add("全アプリでショートカットを使う",#selector(switchKeys),help).state = petKeys.active ? .on : .off
        for text in ["⌃⌥⌘P   表示／非表示","⌃⌥⌘M   メモ","⌃⌥⌘J   会話","⌃⌥⌘K   呼ぶ" + (petKeys.active && !petKeys.summonReady ? "（ほかのアプリが使っています）" : "")] { add(text,nil,help).isEnabled = false }
        add("Deskpet を終了",#selector(NSApplication.terminate(_:)),menu,"q").target = NSApp
    }
}