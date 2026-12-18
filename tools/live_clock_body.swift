func wait(_ s: Double) { let end = Date().addingTimeInterval(s); while Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) } }
            func allItems(_ m: NSMenu) -> [NSMenuItem] { m.items.flatMap { [$0] + ($0.submenu.map(allItems) ?? []) } }
            func png(_ img: NSImage, _ path: String) -> Bool {
                guard let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t), let d = r.representation(using: .png, properties: [:]), d.count > 2000 else { return false }
                return (try? d.write(to: URL(fileURLWithPath: path))) != nil
            }
            func dialImage(_ path: String) -> Bool {       // ダイヤルを明るい下地に重ねて PNG にする（窓の中身をそのまま描く）
                let w = clockAction.window
                guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return false }
                v.cacheDisplay(in: v.bounds, to: rep)
                let shot = NSImage(size: v.bounds.size); shot.addRepresentation(rep)
                let canvas = NSImage(size: v.bounds.size)
                canvas.lockFocus(); NSColor(white: 0.93, alpha: 1).setFill(); NSRect(origin: .zero, size: v.bounds.size).fill(); shot.draw(in: NSRect(origin: .zero, size: v.bounds.size)); canvas.unlockFocus()
                return png(canvas, path)
            }
            func ev(_ t: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
                NSEvent.mouseEvent(with: t, location: NSPoint(x: 40, y: 40), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            let support = DeskpetPaths.support
            require(support.path.contains("deskpet-check"), "support dir is the temp dir")
            guard let vis = petScreen?.visibleFrame else { print("FAIL no screen"); exit(1) }
            let clockFile = support.appendingPathComponent("clock.json"), marker = support.appendingPathComponent("clock-marker.txt")

            // ---- 道具：本物のマウス・本物のキー・確認の画面を使わない ----
            var menuCalls = 0, ptr = CGPoint(x: vis.midX, y: vis.midY), buttons = 0
            let base = ptr
            view.menuProvider = { menuCalls += 1; return NSMenu() }
            // 位置の既定は、呼んだ瞬間のマウスの位置ではなく、イベントが持つ位置（窓の中の (40, 40) を画面の座標へ直したもの）
            let defaultPointer = view.clockPointer
            require(defaultPointer(ev(.rightMouseUp)) == panel.convertPoint(toScreen: NSPoint(x: 40, y: 40)), "位置の既定：イベントが持つ位置（窓の中の点を、画面の座標へ直したもの）を使う")
            view.clockPointer = { _ in ptr }
            var fakeNow = 1000.0; view.clockNow = { fakeNow }                  // 取りこぼしの猶予（0.3 秒）を、本物の時間を待たずに進める
            func later(_ s: Double = ClockLogic.releaseGrace + 0.05) { fakeNow += s }
            view.pressedButtons = { buttons }
            var sent: [ClockChord] = [], asked = 0, prompted = 0, confirms: [String] = []
            clockAction.trusted = { true }
            clockAction.frontApp = { nil }; clockAction.restoreApp = { _ in }; clockAction.selfIsFront = { false }      // 本物の「前のアプリ」を触らない
            clockAction.sendKey = { sent.append($0); return true }
            clockAction.explain = { asked += 1; return true }
            clockAction.requestPermission = { prompted += 1 }
            var menuAsked: [String] = []
            launcher.confirmScript = { e in menuAsked.append(e.name); return false }                // 「よく使うもの」のメニュー側の確認の画面（クロックからは呼ばれない）
            clockAction.confirmScript = { e in confirms.append(e.name); return false }              // クロック側の確認の画面
            var said: [String] = [], sayOK = true
            clockAction.say = { said.append($0); return sayOK }                                    // 吹き出しの代わり（出せなかった場合も試せる）
            var noticeNow = Date(timeIntervalSinceReferenceDate: 5_000_000); clockAction.now = { noticeNow }
            func press(_ flags: NSEvent.ModifierFlags = []) { buttons = 2; view.rightMouseDown(with: ev(.rightMouseDown, flags)) }
            func drag(_ dx: Double, _ dy: Double) { ptr = CGPoint(x: base.x + dx, y: base.y + dy); view.rightMouseDragged(with: ev(.rightMouseDragged)) }
            func release() { view.rightMouseUp(with: ev(.rightMouseUp)); buttons = 0 }
            func gesture(_ dx: Double, _ dy: Double) { ptr = base; press(); drag(dx, dy); release() }

            // ---- オフ（既定）：今までどおり ----
            require(defaults.object(forKey: "clockOn") == nil && !clockAction.enabled, "既定はオフ（設定の値は何も書かれていない）")
            require(StudioPrefs.defaultValues["clockOn"] as? Bool == false, "設定の既定値 clockOn は false")
            press()
            require(menuCalls == 1 && !view.rightPressed && !clockAction.dialCreated, "オフ：右ボタンを押した瞬間にメニューが出る（今までどおり）。ダイヤルの窓は作らない")
            release()
            require(menuCalls == 1 && clockAction.fired.isEmpty && !clockAction.window.isVisible, "オフ：離しても何も起きない")

            // ---- 設定のスイッチ（設定画面と同じ道）でオンにする ----
            studio.model.set("clockOn", true)
            require(clockAction.enabled && defaults.bool(forKey: "clockOn"), "設定画面のスイッチ（clockOn）をオンにすると、クロックが有効になる")
            let sampleJSON: [String: Any] = [
                "up": ["name": "印をつける", "kind": "script", "target": "echo ran > '\(marker.path)'"],
                "right": ["name": "コピー", "kind": "key", "target": "cmd+c"],
                "down": ["name": "貼り付け", "kind": "key", "target": "cmd+v"],
                "downRight": ["name": "ダウンロード", "kind": "folder", "target": "~/Downloads"],
                "left": ["name": "文字", "kind": "key", "target": "c"],           // 文字だけのキー：読み込みで断られて空になる
            ]
            try! JSONSerialization.data(withJSONObject: sampleJSON).write(to: clockFile)

            // ---- オン：動かさずに離す＝離したときにメニュー ----
            ptr = base; press()
            require(view.rightPressed && menuCalls == 1, "オン：押しただけではメニューを出さない")
            release()
            require(menuCalls == 2 && !view.rightPressed && !clockAction.window.isVisible && clockAction.fired.isEmpty, "オン：動かさずに離すと、離したときにメニューが出る（実行はしない）")
            ptr = base; press(); drag(6, 3); release()
            require(menuCalls == 3 && clockAction.fired.isEmpty, "オン：手ぶれ（10 未満）はクリック扱いで、メニューが出る")
            press([.control])
            require(menuCalls == 4 && !view.rightPressed, "オン：Control を押しながらのクリックは、今までどおり押した瞬間にメニュー（出口）")
            buttons = 0

            // ---- 左ボタンを押している間の右ボタンは、クロックを始めない（S-11）：今までどおり、押した瞬間にメニュー ----
            do {
                let menusS11 = menuCalls
                buttons = 1                                                         // 左ボタンを押している（確認用の差し替え口。本物のマウスの状態は読まない）
                view.mouseDown(with: ev(.leftMouseDown))
                require(view.pressed, "（前提）左ボタンを押している扱いになっている")
                // 右ボタンも押した（左は押したまま）。press() は、ボタンの状態をいったん「右だけ」にしてから押すので、ここでは使わない。
                // 左ボタンを押している間の右ボタンは、メニューを出すために実行ループを回す。その間に描画が割り込むと、「左は離れている」と見えて、押している扱いが解けてしまう
                // （本物では、左を押したまま右を押せば、状態は最初から「両方」）。割り込んだのは SpriteKit の更新→hitTest→releaseIfUp だった（印で確かめた）
                ptr = base; buttons = 3; view.rightMouseDown(with: ev(.rightMouseDown))
                require(menuCalls == menusS11 + 1 && !view.rightPressed && !clockAction.watching, "左ボタンを押している間の右ボタン：クロックを始めず、押した瞬間にメニューが出る（今までどおり）")
                drag(60, 0)
                view.rightMouseUp(with: ev(.rightMouseUp)); buttons = 1             // 右ボタンだけ離した（左は押したまま）
                require(menuCalls == menusS11 + 1 && clockAction.fired.isEmpty && !clockAction.window.isVisible, "左ボタンを押している間の右ボタン：動かして離しても、何も実行せず、メニューも増えない")
                view.releaseIfUp(); clockAction.watchTick()
                require(view.pressed, "左ボタンの「押している」扱いは、右ボタンの操作で壊れない（左ボタンは押したままなので、更新や見張りが動いても解けない）")
                buttons = 0; view.releaseIfUp()                                     // 左ボタンも離した：押している扱いを解く
                require(!view.pressed && !view.dragging, "（後片づけ）左ボタンを離したら、押している扱いが解ける")
                ptr = base; press(); drag(0, 60)
                require(view.rightPressed && clockAction.gesture.phase == .dial, "左ボタンを離したあとは、クロックが、いつもどおり使える")
                drag(0, 0); release()                                               // 中央へ戻して離す＝取り消し（実行もメニューも無い）
                require(clockAction.fired.isEmpty && menuCalls == menusS11 + 1, "（後片づけ）取り消した")
                menuCalls = menusS11
            }

            // ---- 壊れた一覧（S-13）：右ボタンを押した瞬間に、吹き出しで一言（10 分に 1 回）。ファイルには触れない ----
            do {
                let goodJSON = try! Data(contentsOf: clockFile), menusS13 = menuCalls
                let junk = Data("{ これは JSON ではない".utf8)
                try! junk.write(to: clockFile)
                func brokenFiles() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: support.path)) ?? []).filter { $0.hasPrefix("clock.broken-") } }
                // この見本の一覧には、文字だけのキーが 1 つ入っている（読めない項目が 1 件）。ここまでに何度か右ボタンを押したが、一言は 1 回だけ出ている（10 分に 1 回）
                require(said.count == 1 && said[0] == ClockLogic.brokenNotice(ClockLogic.Loaded(invalid: 1)), "一部読めない一覧（見本に、文字だけのキーが 1 つ）：右ボタンを何度か押しても、一言は 1 回だけ（10 分に 1 回）")
                said = []; sayOK = true
                noticeNow = noticeNow.addingTimeInterval(601)                       // 10 分を超えたところから、全体が読めない一覧の確認を始める
                ptr = base; press(); release()
                require(said == [ClockLogic.brokenNotice(ClockLogic.Loaded(unreadable: true))!] && said[0].contains("読めませんでした"), "壊れた一覧（全体が読めない）：右ボタンを押すと、吹き出しで一言出る")
                require((try! Data(contentsOf: clockFile)) == junk && brokenFiles().isEmpty, "壊れた一覧：お知らせだけで、ファイルには触れない（バイトまで同じ・別名の退避も作らない）")
                ptr = base; press(); release()
                noticeNow = noticeNow.addingTimeInterval(300); ptr = base; press(); release()
                require(said.count == 1, "壊れた一覧：10 分以内にもう一度押しても、もう出さない（5 分後も）")
                noticeNow = noticeNow.addingTimeInterval(301); ptr = base; press(); release()
                require(said.count == 2, "壊れた一覧：10 分を超えたら、また出す")
                sayOK = false; noticeNow = noticeNow.addingTimeInterval(601); ptr = base; press(); release()
                require(said.count == 3, "（前提）吹き出しを出せない状態で、お知らせを出そうとした")
                sayOK = true; ptr = base; press(); release()
                require(said.count == 4, "壊れた一覧：吹き出しを出せなかったときは、10 分の枠を使い切らない（次に押したとき、すぐ出る）")
                let mixed = Data("{\"up\":{\"name\":\"x\",\"kind\":\"exec\",\"target\":\"/bin/ls\"},\"down\":{\"name\":\"貼り付け\",\"kind\":\"key\",\"target\":\"cmd+v\"}}".utf8)
                try! mixed.write(to: clockFile)
                noticeNow = noticeNow.addingTimeInterval(601); ptr = base; press(); release()
                require(said.count == 5 && said[4].contains("読めなかった項目が 1 件"), "壊れた一覧（一部だけ読めない）：読めなかった件数を言う")
                try! goodJSON.write(to: clockFile)
                noticeNow = noticeNow.addingTimeInterval(601); ptr = base; press(); release()
                require(said.count == 6 && said[5] == ClockLogic.brokenNotice(ClockLogic.Loaded(invalid: 1)), "元の見本の一覧（読めない項目が 1 件）に戻すと、その件数の一言が、また出る")
                let cleanJSON = try! JSONSerialization.data(withJSONObject: ["right": ["name": "コピー", "kind": "key", "target": "cmd+c"]])
                try! cleanJSON.write(to: clockFile)
                noticeNow = noticeNow.addingTimeInterval(601); ptr = base; press(); release()
                require(said.count == 6 && brokenFiles().isEmpty, "全部読める一覧なら、お知らせは出ない（別名の退避も作らない）")
                try! goodJSON.write(to: clockFile)                                  // 後片づけ：元の見本の一覧に戻す
                menuCalls = menusS13; said = []
            }

            // ---- ダイヤル ----
            ptr = base; press(); drag(0, 60)
            require(clockAction.window.isVisible && clockAction.gesture.phase == .dial && clockAction.gesture.dir == 0, "10 以上動かすとダイヤルが出て、上を向く")
            require(abs(clockAction.window.frame.midX - base.x) <= 1 && abs(clockAction.window.frame.midY - base.y) <= 1, "ダイヤルは、押した位置が中心（窓の位置は整数に丸まるので 1 まで許す）")
            require(clockAction.window.ignoresMouseEvents && !clockAction.window.canBecomeKey && clockAction.window.level.rawValue > panel.level.rawValue, "ダイヤルの小窓：クリックは下へ通す・フォーカスを奪わない・キャラより手前")
            require(clockAction.window.dialView.slots[0]?.name == "印をつける" && clockAction.window.dialView.slots[2]?.name == "コピー" && clockAction.window.dialView.slots[6] == nil, "ダイヤルの名前が一覧のとおりの方向に出る（文字だけのキーは空）")
            require(dialImage("build/live-clock-dial-up.png"), "image build/live-clock-dial-up.png（上を向いている）")
            do {
                let o = clockAction.window.frame.origin
                let r = (0..<8).compactMap { clockAction.window.dialView.labelRect($0)?.offsetBy(dx: o.x, dy: o.y) }
                require(r.count == 8, "画面の中ほど：8 方向すべてのラベルが出る")
                var overlaps = 0
                for a in 0..<8 { for b in (a + 1)..<8 where r[a].insetBy(dx: 1, dy: 1).intersects(r[b].insetBy(dx: 1, dy: 1)) { overlaps += 1 } }
                require(clockAction.window.dialView.labelShift() == .zero && overlaps == 0, "画面の中ほど：ラベルはずらさず、重ならない")
            }
            drag(60, -60)
            require(clockAction.gesture.dir == 3 && clockAction.window.dialView.dir == 3, "右下へ動かすと、右下を向く（ダイヤルも同じ）")
            require(dialImage("build/live-clock-dial-downright.png"), "image build/live-clock-dial-downright.png（右下を向いている）")
            drag(0, 14)
            require(clockAction.gesture.dir == nil && clockAction.window.isVisible, "中央の円へ戻ると、方向なし（ダイヤルは出たまま）")
            release()
            require(!clockAction.window.isVisible && clockAction.fired.isEmpty && menuCalls == 4, "中央の円で離すと取り消し：ダイヤルが消え、実行もメニューも無い")

            // ---- 実行：コマンドは確認を通る（断ると走らない・許可すると走る・許可は覚える） ----
            let upEntry = LauncherEntry(name: "印をつける", kind: "script", target: "echo ran > '\(marker.path)'"), upMark = LauncherLogic.scriptMark(upEntry)
            let menuMark = "メニューで許可済みの別の印"                                // クロックで許可する印（upMark）とは別の印。二重に書く変更を見つけるため
            defaults.set([menuMark, upMark], forKey: "launcherApproved")           // 「よく使うもの」のメニューでは、もう許可してある（S-15：クロックでは、初回に確認する）
            try? FileManager.default.removeItem(at: marker)
            gesture(0, 60)
            require(clockAction.fired.count == 1 && clockAction.fired[0].kind == "script" && confirms == ["印をつける"] && menuAsked.isEmpty, "上＝コマンド：「よく使うもの」で許可済みでも、クロックからは初回に確認の画面が呼ばれる（クロック用の画面。メニュー側の画面は呼ばれない）")
            wait(0.6)
            require(!FileManager.default.fileExists(atPath: marker.path), "確認で断ると、コマンドは走らない（メニューで許可済みでも）")
            require((defaults.stringArray(forKey: ClockLogic.approvedKey) ?? []).isEmpty && defaults.stringArray(forKey: "launcherApproved") == [menuMark, upMark], "断ったので、クロックの記録には何も残らず、メニュー側の記録は変わらない")
            clockAction.confirmScript = { e in confirms.append(e.name); return true }
            gesture(0, 60)
            for _ in 0..<40 where !FileManager.default.fileExists(atPath: marker.path) { wait(0.1) }
            require(FileManager.default.fileExists(atPath: marker.path) && confirms.count == 2, "確認で許可すると、コマンドが走る（印のファイルができた）")
            require(defaults.stringArray(forKey: "clockApproved") == [upMark] && defaults.stringArray(forKey: "launcherApproved") == [menuMark, upMark], "許可すると、クロックの記録（clockApproved）に印が残る。メニュー側の記録は、そのまま（増えも減りもしない）")
            try? FileManager.default.removeItem(at: marker)
            gesture(0, 60)
            for _ in 0..<40 where !FileManager.default.fileExists(atPath: marker.path) { wait(0.1) }
            require(FileManager.default.fileExists(atPath: marker.path) && confirms.count == 2, "同じコマンドは、2 回目から確認しない（クロックの記録に残っている）")
            // 二重に書かないことの確認（クロック → メニュー）：メニュー側の記録に、この印が「無い」状態でクロックが許可する。
            // 印がすでにあると、二重に書いても重複が除かれて値が変わらず、見つけられない
            defaults.set([menuMark], forKey: "launcherApproved"); defaults.removeObject(forKey: "clockApproved")
            try? FileManager.default.removeItem(at: marker)
            let askedBefore = confirms.count
            gesture(0, 60)
            for _ in 0..<40 where !FileManager.default.fileExists(atPath: marker.path) { wait(0.1) }
            require(confirms.count == askedBefore + 1 && FileManager.default.fileExists(atPath: marker.path), "（前提）クロックの記録が空なら、初めに 1 度確認が出て、許可するとコマンドが走る")
            require(defaults.stringArray(forKey: "clockApproved") == [upMark] && defaults.stringArray(forKey: "launcherApproved") == [menuMark], "クロックで許可しても、メニューの記録には書かない（メニュー側に無かった印が、増えていない）")
            // 逆向き：クロックで許可したコマンドも、「よく使うもの」のメニューからは、また確認する（記録が別）
            defaults.set([menuMark], forKey: "launcherApproved"); defaults.set(["クロック側の別の印", upMark], forKey: "clockApproved")      // 逆向きの確認のために、両方の記録に別の印を入れる（upMark は、メニュー側にだけ無い）
            try? FileManager.default.removeItem(at: marker)
            _ = launcher.run(upEntry)
            require(menuAsked == ["印をつける"] && !FileManager.default.fileExists(atPath: marker.path), "クロックで許可したコマンドも、メニューからは、また確認する（メニュー側の確認の画面が呼ばれ、断ると走らない）")
            require(defaults.stringArray(forKey: "launcherApproved") == [menuMark] && defaults.stringArray(forKey: "clockApproved") == ["クロック側の別の印", upMark], "メニューで断ったので、メニュー側の記録は増えない。クロックの記録は、そのまま")
            // メニューで許可しても、メニューの記録にだけ印が残る（クロックの記録には書かない）。クロック側に、この印が「無い」状態で確かめる（あると、二重に書いても見えない）
            defaults.set(["クロック側の別の印"], forKey: "clockApproved")
            launcher.confirmScript = { e in menuAsked.append(e.name); return true }
            _ = launcher.run(upEntry)
            for _ in 0..<40 where !FileManager.default.fileExists(atPath: marker.path) { wait(0.1) }
            require(FileManager.default.fileExists(atPath: marker.path) && defaults.stringArray(forKey: "launcherApproved") == [menuMark, upMark], "メニューで許可すると、メニューの記録に印が残り、コマンドが走る")
            require(defaults.stringArray(forKey: "clockApproved") == ["クロック側の別の印"], "メニューで許可しても、クロックの記録には書かない（クロック側に無かった印が、増えていない）")
            launcher.confirmScript = { e in menuAsked.append(e.name); return false }
            menuAsked = []

            // ---- 実行：キー操作 ----
            gesture(60, 0); wait(0.4)
            require(sent.count == 1 && sent[0].code == 8 && sent[0].cmd && !sent[0].shift && !sent[0].ctrl && !sent[0].opt, "右＝コピー：⌘C（キー 8）が送られる")
            gesture(0, -60); wait(0.4)
            require(sent.count == 2 && sent[1].code == 9 && sent[1].cmd, "下＝貼り付け：⌘V（キー 9）が送られる")
            clockAction.trusted = { false }
            gesture(60, 0); wait(0.4)
            require(sent.count == 2 && asked == 1 && prompted == 1 && clockAction.permissionAsked == 1, "許可が無いとき：キーは送らず、説明を出して許可を求める（1 回）")
            gesture(60, 0); wait(0.4)
            require(sent.count == 2 && asked == 1 && prompted == 1, "許可が無いまま、もう一度：説明は出し直さない（起動してから 1 回だけ）")
            clockAction.trusted = { true }
            clockAction.runKey(LauncherEntry(name: "文字", kind: "key", target: "c"))
            clockAction.runKey(LauncherEntry(name: "文字", kind: "key", target: "shift+a"))
            wait(0.3)
            require(sent.count == 2, "送る直前の確かめ：文字だけのキーは、一覧に入っていても送らない")

            // ---- 前にいるのが Deskpet 自身なら、キーは送らない（Deskpet に届いてしまう） ----
            clockAction.selfIsFront = { true }
            gesture(60, 0); wait(0.4)
            require(sent.count == 2, "Deskpet が前にいるとき：キーは送らない（Deskpet 自身に届くので）")
            clockAction.selfIsFront = { false }
            gesture(60, 0); wait(0.4)
            require(sent.count == 3, "ほかのアプリが前にいるときは、ふつうに送る")

            // ---- コマンドの確認のあと、前に使っていたアプリへ戻す（確認の画面は Deskpet を前へ出すので） ----
            var restored: [pid_t] = []
            clockAction.frontApp = { NSRunningApplication.current }       // 前にいたアプリの代役（本物のアプリは前へ出さない）
            clockAction.restoreApp = { restored.append($0.processIdentifier) }
            try? FileManager.default.removeItem(at: marker)
            gesture(0, 60)
            for _ in 0..<40 where !FileManager.default.fileExists(atPath: marker.path) { wait(0.1) }
            require(restored == [NSRunningApplication.current.processIdentifier], "コマンド（上）を実行したあと、前に使っていたアプリへ戻す（1 回）")
            gesture(60, 0); wait(0.4)
            require(restored.count == 1, "キー操作・アプリ・フォルダ・ページのあとは、戻さない（確認の画面を出していないので）")
            clockAction.frontApp = { nil }; clockAction.restoreApp = { _ in }

            // ---- 取り消し・空・取りこぼし ----
            var firedBefore = clockAction.fired.count
            let menusBefore = menuCalls
            gesture(-60, -60)
            require(clockAction.fired.count == firedBefore && menuCalls == menusBefore && !clockAction.window.isVisible, "空の方向（左下）で離す：何も実行せず、メニューも出ない")
            gesture(-60, 0)
            require(clockAction.fired.count == firedBefore && menuCalls == menusBefore, "文字だけのキーを書いた方向（左）は、一覧に入らず空のまま：何も起きない")
            require(clockAction.loaded.invalid == 1 && clockAction.loaded.slots[6] == nil, "その項目は、読めなかった件として数えられる（1 件）")
            ptr = base; press(); drag(60, 0)
            buttons = 0; view.releaseIfUp()
            require(view.rightPressed && clockAction.window.isVisible, "離れたのを見た直後は、まだ取りこぼしと決めない（離す合図は、少し遅れて届くことがある）")
            later(ClockLogic.releaseGrace - 0.1); view.releaseIfUp()
            require(view.rightPressed, "猶予の内（0.2 秒）は、まだ取りこぼしと決めない")
            later(); view.releaseIfUp()
            require(!view.rightPressed && !clockAction.window.isVisible && clockAction.fired.count == firedBefore && menuCalls == menusBefore, "離す合図が届かないまま猶予（0.3 秒）が過ぎたら、右ボタンの押している扱いが解け、実行もメニューも無い")
            view.rightMouseUp(with: ev(.rightMouseUp))
            require(clockAction.fired.count == firedBefore && menuCalls == menusBefore, "あとから離す合図が届いても、何も起きない")
            require(!view.pressed && !view.dragging, "右ボタンの操作は、左ボタンの「押している」扱いに影響しない")
            // 離れたのを先に見ても、合図が猶予の内に届けば、ふつうに扱う（前は、すぐ取りこぼしと決めて、届いた合図を捨てていた）
            ptr = base; press(); buttons = 0; view.releaseIfUp()
            later(ClockLogic.releaseGrace - 0.1)
            release()
            require(menuCalls == menusBefore + 1 && !view.rightPressed, "離れたのを先に見ても、合図が猶予の内に届けば、離したときのメニューがちゃんと出る")
            menuCalls = menusBefore                               // 数え直す（このあとの確認は、menusBefore を基準にしている）
            // 離れたのを見たあと、合図が来ないまま次の右ボタンを押し直したら、猶予は数え直し（前の「離れた時刻」を引きずらない）
            ptr = base; press(); buttons = 0; view.releaseIfUp()      // 1 回目：離れたのを見る
            later(0.2)
            ptr = base; press()                                       // 合図が来ないまま、押し直した（押し直しで、離れた時刻の記録は消える）
            buttons = 0; view.releaseIfUp()                           // 新しい押しも、すぐ離れた（見た時刻は、いま）
            later(0.2); view.releaseIfUp()                            // 前の記録から数えると 0.4 秒（過ぎている）／押し直しから数えると 0.2 秒（まだ猶予の内）
            require(view.rightPressed, "押し直したあとは、猶予を数え直す（前に離れたのを見た時刻から数えて、すぐ取りこぼしにしない）")
            later(); view.releaseIfUp()
            require(!view.rightPressed && menuCalls == menusBefore && clockAction.fired.count == firedBefore, "数え直した猶予が過ぎたら、取りこぼしとして片づく（実行もメニューも無い）")
            ptr = base; press(); drag(60, 0); buttons = 0; view.releaseIfUp()
            later(ClockLogic.releaseGrace - 0.1)
            ptr = CGPoint(x: base.x + 60, y: base.y); view.rightMouseUp(with: ev(.rightMouseUp)); buttons = 0
            require(!view.rightPressed && !clockAction.window.isVisible && clockAction.fired.count == firedBefore + 1, "動かして離したときも、離れたのを先に見ていても、合図が猶予の内に届けば、その方向（右＝キー操作）を実行する")
            firedBefore += 1; wait(0.2)                           // 実行を 1 回足したので、このあとの確認の基準も 1 つ進める
            // 見張り（念のための予備）：タイマーの 1 回分の働きを、直接呼んで確かめる。
            // 本物の「止まっている間は更新を休む」状態で、見張りだけが気づく場面を作ろうとしたが、作れなかった
            // （休みは 0.5 秒続かず、毎回、通常の描画の経路が先にダイヤルを閉じた。8 回試して 0 回）。なので、見張りが必要だとは確かめていない。
            ptr = base; press(); drag(60, 0)
            require(clockAction.window.isVisible && clockAction.watching && view.rightPressed, "見張り：ダイヤルが出ていて、右ボタンを押している扱いで、見張りも動いている")
            clockAction.watchTick()                               // ボタンはまだ押されている
            later(); clockAction.watchTick()                      // 時間がたっても、押したままなら閉じない
            require(view.rightPressed && clockAction.window.isVisible && clockAction.watching, "見張りの 1 回分：ボタンを押したままなら、時間がたっても、ダイヤルを閉じない")
            buttons = 0                                           // ボタンが離れた。離す合図は届かない
            clockAction.watchTick(); later(); clockAction.watchTick()   // 見てから猶予が過ぎたら、片づける
            require(!view.rightPressed && !clockAction.window.isVisible && !clockAction.watching && clockAction.fired.count == firedBefore && menuCalls == menusBefore, "見張りの 1 回分：ボタンが離れていたら、押している扱いとダイヤルを片づけ、見張りも止める（実行もメニューも無い）")

            // 取りこぼしたまま、次の右ボタンをすぐ押したとき：前のダイヤルが、前の位置に残らない
            ptr = base; press(); drag(60, 0)
            require(clockAction.window.isVisible && clockAction.watching, "前のダイヤル：出ていて、見張りも動いている")
            buttons = 0                                           // 離す合図は届かなかった（releaseIfUp もまだ呼ばれていない）
            ptr = CGPoint(x: base.x + 5, y: base.y); press()      // 次の右ボタン
            require(!clockAction.window.isVisible, "取りこぼしたまま次の右ボタンを押すと、前のダイヤルはすぐ消える（動かすまで残らない）")
            buttons = 0; view.releaseIfUp(); later(); view.releaseIfUp()
            require(!view.rightPressed && !clockAction.watching && clockAction.fired.count == firedBefore && menuCalls == menusBefore, "片づけ：押している扱いも見張りも解け、実行もメニューも無い")
            // 離したら見張りは止まる（中央の円の中で離す＝取り消し。実行もメニューも無い）
            ptr = base; press(); drag(15, 0)
            require(clockAction.watching, "押している間は、見張りが動いている")
            release()
            require(!clockAction.watching && clockAction.fired.count == firedBefore && menuCalls == menusBefore, "離すと、見張りは止まる（取り消しなので、実行もメニューも無い）")

            // ---- 右ボタンを押している間は、クリック透過を切り替えない ----
            panel.ignoresMouseEvents = false
            ptr = base; press(); drag(60, 0)
            hitTest(at: CGPoint(x: -9000, y: -9000))
            require(!panel.ignoresMouseEvents, "右ボタンを押している間は、キャラの外へ動かしても、クリック透過に切り替わらない")
            ptr = base; release()
            hitTest(at: CGPoint(x: -9000, y: -9000))
            require(panel.ignoresMouseEvents, "離したあとは、今までどおりキャラの外ならクリック透過に切り替わる（上の確認が本物であること）")

            // ---- 画面のはしでも、ラベルが欠けない ----
            let full = petScreen?.frame ?? vis          // ラベルは画面全体（Dock・メニューバーの上も）に収める
            let corners = [CGPoint(x: full.minX + 3, y: full.minY + 3), CGPoint(x: full.maxX - 3, y: full.minY + 3), CGPoint(x: full.minX + 3, y: full.maxY - 3), CGPoint(x: full.maxX - 3, y: full.maxY - 3)]
            let screenFrames = NSScreen.screens.map { $0.frame.insetBy(dx: 1, dy: 1) }
            for (i, c) in corners.enumerated() {
                ptr = c; press(); ptr = CGPoint(x: c.x + (c.x < full.midX ? 40 : -40), y: c.y + (c.y < full.midY ? 40 : -40)); view.rightMouseDragged(with: ev(.rightMouseDragged))
                let o = clockAction.window.frame.origin, dv = clockAction.window.dialView
                // 動かせる方向は、押した位置から 28 動かした点が、どれかの画面の中にあるか（実装と別に、数で書き直す）
                let want = (0..<8).map { k -> Bool in
                    let a = Double(k) * 45 * Double.pi / 180
                    let p = CGPoint(x: c.x + 28 * CGFloat(sin(a)), y: c.y + 28 * CGFloat(cos(a)))
                    return screenFrames.contains { $0.contains(p) }
                }
                let rects = (0..<8).map { k in dv.labelRect(k).map { $0.offsetBy(dx: o.x, dy: o.y) } }
                let drawn = rects.compactMap { $0 }
                let inside = drawn.allSatisfy { full.insetBy(dx: -0.5, dy: -0.5).contains($0) }
                var overlaps = 0
                for a in 0..<drawn.count { for b in (a + 1)..<drawn.count where drawn[a].insetBy(dx: 1, dy: 1).intersects(drawn[b].insetBy(dx: 1, dy: 1)) { overlaps += 1 } }
                // 本来の方向から大きくずれない：ラベルの中心を、押した位置から見て、元の方向か、そのとなりの向きにある
                let truth = CGPoint(x: c.x, y: c.y)
                let near = (0..<8).allSatisfy { k in
                    guard let r = rects[k] else { return true }
                    guard let sec = ClockLogic.sector(dx: r.midX - truth.x, dy: r.midY - truth.y, dead: 1) else { return true }
                    let d = abs(sec - k); return min(d, 8 - d) <= 1
                }
                require(dv.reachable == want && drawn.count == want.filter { $0 }.count && drawn.count >= 3, "画面の角 \(i + 1)/4：動かせる方向（\(want.filter { $0 }.count) つ）のラベルだけが出る（はしの外へ向かう方向は出さない）")
                require(abs(clockAction.window.frame.midX - c.x) <= 1 && abs(clockAction.window.frame.midY - c.y) <= 1, "画面の角 \(i + 1)/4：ダイヤルの窓が、画面のはしでも押した位置が中心のまま（macOS に動かされていない）")
                require(clockAction.window.isVisible && inside, "画面の角 \(i + 1)/4：出したラベルが、すべて画面の内側に入る")
                require(overlaps == 0, "画面の角 \(i + 1)/4：出したラベルが、互いに重ならない（重なり \(overlaps) 組）")
                require(near, "画面の角 \(i + 1)/4：ラベルが、本来の方向（かそのとなり）から離れすぎていない")
                if i == 1 { require(dialImage("build/live-clock-dial-corner.png"), "image build/live-clock-dial-corner.png（画面の右下のはし）") }
                ptr = c; release()
            }
            // 画面の左のはしの真ん中（キャラが半分隠れて置かれやすい所）
            do {
                let c = CGPoint(x: full.minX + 3, y: full.midY)
                ptr = c; press(); ptr = CGPoint(x: c.x + 40, y: c.y); view.rightMouseDragged(with: ev(.rightMouseDragged))
                let o = clockAction.window.frame.origin, dv = clockAction.window.dialView
                let drawn = (0..<8).compactMap { dv.labelRect($0)?.offsetBy(dx: o.x, dy: o.y) }
                var overlaps = 0
                for a in 0..<drawn.count { for b in (a + 1)..<drawn.count where drawn[a].insetBy(dx: 1, dy: 1).intersects(drawn[b].insetBy(dx: 1, dy: 1)) { overlaps += 1 } }
                require(dv.reachable[6] == false && dv.reachable[2] == true && drawn.count >= 5 && overlaps == 0 && drawn.allSatisfy { full.insetBy(dx: -0.5, dy: -0.5).contains($0) }, "画面の左はしの真ん中：左へ向かう方向は出さず、残りが重ならず画面の内側に入る")
                require(dialImage("build/live-clock-dial-leftedge.png"), "image build/live-clock-dial-leftedge.png（画面の左はしの真ん中）")
                ptr = c; release()
            }

            // ---- メニューの行・設定画面のページ・リセット ----
            let row = allItems(makeMenu()).first { $0.title == "クロックアクションを設定…" }
            require(row != nil && row?.state == .off && row?.target === clockAction && row?.action == #selector(ClockBox.openSettings), "メニューに「クロックアクションを設定…」（印は付けない：押すと切り替わるのではなく、設定画面のページを開く）")
            require(StudioPage.allCases.contains(.clock) && StudioPage.clock.title == "クロックアクション", "設定画面にページ「クロックアクション」がある")
            studio.model.page = .clock
            let host = NSHostingView(rootView: StudioView(m: studio.model))
            host.frame = NSRect(x: 0, y: 0, width: 780, height: 1300)
            let hw = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false); hw.contentView = host
            wait(0.3); host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                if let d = rep.representation(using: .png, properties: [:]) { try! d.write(to: URL(fileURLWithPath: "build/live-clock-page.png")) }
            }
            require(FileManager.default.fileExists(atPath: "build/live-clock-page.png"), "image build/live-clock-page.png（本物のアプリの中の設定ページ）")
            studio.model.resetNew()
            require(!clockAction.enabled && defaults.object(forKey: "clockOn") == nil, "設定のリセットで、クロックはオフ（既定）に戻る")
            require(defaults.object(forKey: "clockApproved") == nil && defaults.object(forKey: "launcherApproved") == nil, "設定のリセットで、クロックの許可の記録も消える（また 1 本ずつ確認する）")
            press()
            require(menuCalls == menusBefore + 1 && !view.rightPressed, "オフに戻すと、また押した瞬間にメニューが出る（今までどおり）")
            buttons = 0
            require(allItems(makeMenu()).first { $0.title == "クロックアクションを設定…" }?.state == .off, "メニューの印は、オフでも付かない（いつも同じ）")
            // 最後に：確認用の履歴（fired）は、長く動かしても増え続けない（100 件まで）。ほかの確認の数え方に響くので、いちばん最後に置く
            clockAction.trusted = { true }
            clockAction.begin(at: base); clockAction.abort()                   // 一覧を読み直す（右＝キー操作を使える状態）
            require(clockAction.loaded.slots[2] != nil, "（前提）履歴の確認に使う、右＝キー操作の方向がある")
            for _ in 0..<105 { clockAction.fire(2) }
            require(clockAction.fired.count == 100, "確認用の履歴は、105 回実行しても 100 件で止まる（\(clockAction.fired.count) 件）")
