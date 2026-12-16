            // ===== 案 25 音楽が鳴ると揺れる（鳴っているかは外から与える。時計と限度は試験用に差し替え）=====
            var musicClock = 100.0
            var rots: [CGFloat] = [], shotPos: CGImage?, shotNeg: CGImage?, shotNote: CGImage?
            var sampler: Timer?
            var f0 = 0
            step(0.1) { [self] in
                fx.clear(); scene.play(.idle)
                music.clock = { musicClock }
                music.forced = false; music.poll()
                require(!music.swaying, "fx25: 鳴っていなければ揺れない")
                music.forced = true; music.poll()                       // 鳴り始め（100）
                musicClock = 125; music.poll()
                require(!music.swaying, "fx25: 25 秒続いただけでは揺れない")
                musicClock = 131; music.poll()
                require(music.swaying && hasFrameHooks, "fx25: 外から「鳴っている」を与えて 31 秒たつと揺れ始める（frame hook で描く）")
                require(!hasTweens, "fx25: 揺れている間も 60 回/秒にはしない（tween を使わない）")
                f0 = frameCount
                sampler = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [self] _ in
                    let r = fx.rotation
                    rots.append(r)
                    if r > 0.035, shotPos == nil { shotPos = snap() }
                    if r < -0.035, shotNeg == nil { shotNeg = snap() }
                    if shotNote == nil, fx.activeCount > 0, music.noteCount > 0, let n = fx.layer.children.first, n.alpha > 0.9 { shotNote = snap() }
                }
            }
            step(2.6) { [self] in
                sampler?.invalidate()
                let hi = rots.max() ?? 0, lo = rots.min() ?? 0
                let perSec = Double(frameCount - f0) / 2.6
                print("LIVE 揺れ：傾き \(lo)〜\(hi) rad（最大 \(MusicBox.amp)）、描いた回数 \(frameCount - f0) 回 = \(String(format: "%.1f", perSec)) 回/秒、♪ \(music.noteCount) 個")
                require(hi >= 0.03 && lo <= -0.03, "fx25: 体が左右に揺れる（\(String(format: "%.3f", lo))〜\(String(format: "%.3f", hi)) rad）")
                require(hi <= CGFloat(MusicBox.amp) + 0.001 && lo >= -CGFloat(MusicBox.amp) - 0.001, "fx25: 揺れは小さい（最大 \(MusicBox.amp) rad ＝ 約 2.6 度）")
                require(perSec <= 30 && perSec > 5, "fx25: 描く回数は 30 回/秒以下（\(String(format: "%.1f", perSec)) 回/秒）")
                require(music.noteCount >= 1, "fx25: ときどき ♪ を出す（\(music.noteCount) 個）")
                let imgs = [shotPos, shotNeg, shotNote].compactMap { $0 }
                require(imgs.count == 3, "fx25: 画像（右に傾いた・左に傾いた・♪ が出ている）を撮れた（\(imgs.count)/3）")
                save(imgs, "music")
                // 3 分で止める（時計を進める）
                musicClock = 131 + 179; music.poll()
                require(music.swaying, "fx25: 179 秒ではまだ揺れている")
                musicClock = 131 + 181; music.poll()
                require(!music.swaying && fx.rotation == 0 && scene.pet.zRotation == 0, "fx25: 3 分で止まり、傾きが 0 に戻る")
                musicClock = 131 + 181 + 1700; music.poll()
                require(!music.swaying, "fx25: 止めたあと 30 分は（鳴り続けていても）出さない")
                musicClock = 131 + 181 + 1801; music.poll()
                require(music.swaying, "fx25: 30 分たつと、鳴り続けていればまた揺れる")
                // 揺れてはいけない場面で止まる
                signals.inject("work", session: "fx-music"); music.poll()
                require(!music.swaying && fx.rotation == 0, "fx25: 作業中（Claude Code などの合図）では止まる")
                signals.inject("idle", session: "fx-music"); music.poll()
                require(music.swaying, "fx25: 作業が終わると、鳴り続けていればまた揺れる")
                signals.inject("waiting", session: "fx-music"); music.poll()
                require(!music.swaying, "fx25: 確認待ちでは止まる")
                signals.inject("idle", session: "fx-music"); music.poll()
                require(music.swaying, "fx25: 確認待ちが解けると揺れる")
                scene.setSleeping(true); music.poll()
                require(!music.swaying, "fx25: 眠っている間は止まる")
                scene.setSleeping(false); music.poll()
                require(music.swaying, "fx25: 起きると揺れる")
                scene.play(.right); music.poll()
                require(!music.swaying, "fx25: 歩いている間は止まる")
                scene.play(.idle); music.poll()
                require(music.swaying, "fx25: 歩き終えると揺れる")
                defaults.set(true, forKey: "petStill"); refreshAppearance(); music.poll()
                require(!music.swaying, "fx25: じっとしている設定では止まる")
                defaults.set(false, forKey: "petStill"); refreshAppearance(); music.poll()
                require(music.swaying, "fx25: 戻すと揺れる")
                defaults.set(false, forKey: "musicSway"); music.poll()
                require(!music.swaying, "fx25: 設定 musicSway をオフにすると止まる")
                defaults.set(true, forKey: "musicSway"); music.poll()
                require(!music.swaying, "fx25: オンに戻した直後は、また 30 秒続いてから揺れる（オフで数え直し）")
                musicClock += 31; music.poll()
                require(music.swaying, "fx25: 30 秒たつと揺れる")
                quiet.zoomRunning = { false }; quiet.call.forced = true; quiet.refreshNow()
            }
            step(0.7) { [self] in
                music.poll()
                require(quiet.holding && !music.swaying, "fx25: 邪魔しないモード中（通話中）は止まる")
                quiet.call.forced = false; quiet.refreshNow()
            }
            step(0.7) { [self] in
                music.poll()
                require(!quiet.holding && music.swaying, "fx25: 邪魔しないモードが終わると揺れる")
                music.forced = false; music.poll()
                require(!music.swaying && fx.rotation == 0, "fx25: 音が止まると揺れも止まる")
                fx.clear()
                require(!hasFrameHooks, "fx25: 止めたあと frame hook が残らない")
            }

            // ===== 案 30 照れ・びっくりの表情（絵が無いときの代わり → 絵を置いたとき → 形が合わないとき）=====
            var faceClock = 1000.0
            func nextFace() { faceClock += 3 }                               // 続けて出さない決まり（2.5 秒）を試験では時計を進めて越える
            func avg(_ img: CGImage, _ cx: Int, _ cy: Int, _ half: Int = 3) -> (Int, Int, Int) {     // 画像の左上原点の (cx, cy) まわりの平均色
                let a = pixels(img); var r = 0, g = 0, b = 0, n = 0
                for y in max(0, cy - half)...min(img.height - 1, cy + half) { for x in max(0, cx - half)...min(img.width - 1, cx + half) {
                    let i = (y * img.width + x) * 4; r += Int(a[i]); g += Int(a[i + 1]); b += Int(a[i + 2]); n += 1 } }
                return (r / n, g / n, b / n)
            }
            func faceColor(_ r: Int, _ c: Int) -> (Int, Int, Int) { r == 0 ? (30 + 28 * c, 200, 255 - 28 * c) : (255, 220 - 20 * c, 40) }
            func writeFaces(_ name: String, w: Int, h: Int, cols: Int, rows: Int) {
                let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                let cw = w / cols, ch = h / rows
                for r in 0..<rows { for c in 0..<cols {
                    let k = faceColor(r, c)
                    ctx.setFillColor(CGColor(red: CGFloat(k.0) / 255, green: CGFloat(k.1) / 255, blue: CGFloat(k.2) / 255, alpha: 1))
                    ctx.fill(CGRect(x: c * cw, y: h - (r + 1) * ch, width: cw, height: ch))
                } }
                try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: Bundle.main.resourceURL!.appendingPathComponent(name))
            }
            let facesPNG = Bundle.main.resourceURL!.appendingPathComponent("sheet.faces.png")
            var shyShots: [CGImage] = [], startleShots: [CGImage] = [], artShots: [CGImage] = []
            var cheekBase = (0, 0, 0), bodyKids0 = 0, hopMax: CGFloat = 0, shakeMax: CGFloat = 0, face0 = 0
            var faceSampler: Timer?
            step(0.3) { [self] in
                require(!faces.hasArt && !FileManager.default.fileExists(atPath: facesPNG.path), "fx30: 表情の絵（sheet.faces.png）が無いときは読み込まない")
                fx.clear(); scene.play(.idle); defaults.set(false, forKey: "seasonal"); season.refresh()     // 帽子は外して確かめる（頬を隠さないよう）
                faces.clock = { faceClock }
                if let s = snap() {
                    let head = scene.headPoint(row: 0, col: 0), c = FacesPure.cheeks(headX: Double(head.x), headY: Double(head.y), width: Double(petSize.width), height: Double(petSize.height))
                    cheekBase = avg(s, Int((c.left.x + Double(petSize.width) / 2) * 2), Int((Double(petSize.height) - c.left.y) * 2))
                    shyShots.append(s)
                }
                bodyKids0 = scene.body.children.count
                require(faces.play(.shy) && faces.lastMode == "fallback" && faces.lastKind == .shy, "fx30: 絵が無いとき、照れは代わりの飾り（頬と揺れ）で出る")
                require(scene.body.children.count == bodyKids0 + 1, "fx30: 頬の節点（楕円 2 つの入れ物）が body に付く")
                require(!faces.play(.shy), "fx30: 続けては出さない（2.5 秒あける）")
                faceSampler = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [self] _ in shakeMax = max(shakeMax, abs(fx.rotation)) }
            }
            step(0.3) { [self] in
                if let s = snap() {
                    shyShots.append(s)
                    let head = scene.headPoint(row: 0, col: 0), c = FacesPure.cheeks(headX: Double(head.x), headY: Double(head.y), width: Double(petSize.width), height: Double(petSize.height))
                    let now = avg(s, Int((c.left.x + Double(petSize.width) / 2) * 2), Int((Double(petSize.height) - c.left.y) * 2))
                    print("LIVE 頬の色（左）：飾りなし \(cheekBase) → 照れ \(now)")
                    require(cheekBase.1 - now.1 >= 8, "fx30: 画像の頬のあたりが桃色に染まっている（G が \(cheekBase.1) → \(now.1)）")
                    require(cheekBase.1 - now.1 <= 70, "fx30: ただし目立ちすぎない（薄い桃色。G の下がりは 70 以下）")
                }
            }
            step(0.35) { [self] in if let s = snap() { shyShots.append(s) } }
            step(0.6) { [self] in
                faceSampler?.invalidate()
                require(shakeMax >= 0.015 && shakeMax <= 0.05 + 0.001, "fx30: 小さく揺れる（最大 \(String(format: "%.3f", shakeMax)) rad）")
                require(scene.body.children.count == bodyKids0 && fx.rotation == 0, "fx30: 1 秒ほどで頬が消え、傾きも 0 に戻る")
                if let s = snap() { shyShots.append(s) }
                save(shyShots, "shy")
                nextFace()
                require(faces.play(.startled) && faces.lastMode == "fallback" && faces.lastKind == .startled, "fx30: 絵が無いとき、びっくりは代わりの飾り（跳ねて「！」）で出る")
                require(fx.activeCount >= 2, "fx30: 「！」と跳ねの動き（\(fx.activeCount) 件）")
                faceSampler = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [self] _ in hopMax = max(hopMax, scene.body.position.y) }
            }
            step(0.22) { [self] in
                if let s = snap() {
                    startleShots.append(s)
                    require(count(s) { r, g, b in r > 220 && g > 80 && g < 130 && b < 100 } >= 30, "fx30: 画像に「！」（橙）が写っている")
                }
            }
            step(0.3) { [self] in if let s = snap() { startleShots.append(s) } }
            step(0.8) { [self] in
                faceSampler?.invalidate()
                require(hopMax >= 6 && hopMax <= 9.5, "fx30: 小さく跳ねる（最大 \(String(format: "%.1f", hopMax)) pt）")
                require(scene.body.position.y == 0 && fx.activeCount == 0, "fx30: 1 秒ほどで跳ねも「！」も終わる")
                save(startleShots, "startle")
                // 呼ばれ方：なでる 3 回目・長押し・ドラッグ開始・誕生日
                nextFace(); fx.stroked(count: 3)
                require(faces.lastKind == .shy, "fx30: なでる反応が 3 回目（fx.stroked(count: 3)）で照れる")
                nextFace(); companion.press()
                require(faces.lastKind == .startled, "fx30: 長押し（Companion.press）でびっくりする")
                nextFace(); faces.cancel(); fx.clear()
                _ = faces.play(.shy); faces.cancel()
                nextFace(); view.onDragStart?(); stopStroll()
                require(faces.lastKind == .startled, "fx30: ドラッグ開始でびっくりする（もとの処理も呼ばれる。つかんだ動き \(scene.motion)）")
                faces.cancel(); fx.clear(); scene.play(.idle)
                nextFace(); faces.cancel()
                let cal = Calendar.current.dateComponents([.month, .day], from: Date())
                _ = BondStore.setBirthday(defaults, month: cal.month!, day: cal.day!)
                _ = faces.play(.startled); faces.cancel(); nextFace()
                require(bond.celebrate() && faces.lastKind == .shy, "fx30: 誕生日（bond.celebrate）で照れる")
                faces.cancel(); fx.clear()
                // 出してはいけないとき
                nextFace(); defaults.set(true, forKey: "petStill"); refreshAppearance()
                require(!faces.play(.shy) && !faces.play(.startled), "fx30: じっとしている設定では出ない")
                defaults.set(false, forKey: "petStill"); refreshAppearance()
                defaults.set(false, forKey: "fxDecor"); require(!faces.play(.shy), "fx30: 設定 fxDecor オフでは出ない"); defaults.set(true, forKey: "fxDecor")
                // 表情の絵を置く（8 コマ × 2 行、1 倍）
                defaults.set(true, forKey: "seasonal"); season.dateOverride = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12)); season.refresh()
                writeFaces("sheet.faces.png", w: 1536, h: 416, cols: 8, rows: 2)
                require(faces.reload() && faces.hasArt, "fx30: sheet.faces.png（8 コマ × 2 行）を置くと読み込む")
                nextFace(); bodyKids0 = scene.pet.children.count
                require(faces.play(.shy) && faces.lastMode == "art" && scene.body.isHidden, "fx30: 絵があれば絵で出す（元の絵は隠れる）")
                require(season.node?.parent !== scene.body && season.node != nil, "fx30: 帽子は重ねた絵のほうへ移る（元の絵と一緒に隠れない）")
                face0 = 0
            }
            step(0.3) { [self] in
                if let s = snap() {
                    artShots.append(s)
                    let c = avg(s, Int(petSize.width), Int(petSize.height) + 40)           // 体の真ん中あたり（左上原点・2 倍の画素）
                    let lf = faces.lastFrame
                    let ok = (max(0, lf - 1)...min(7, lf + 1)).contains { abs(faceColor(0, $0).0 - c.0) < 22 && abs(faceColor(0, $0).1 - c.1) < 22 && abs(faceColor(0, $0).2 - c.2) < 22 }
                    print("LIVE 表情の絵：いまのコマ \(lf)、体の真ん中の色 \(c)")
                    require(ok, "fx30: 画像の体の真ん中が、表情の絵の 1 行目（照れ）のコマの色になっている")
                    face0 = lf
                }
            }
            step(0.4) { [self] in
                if let s = snap() { artShots.append(s) }
                require(faces.lastFrame > face0, "fx30: コマが進む（\(face0) → \(faces.lastFrame)）")
            }
            step(0.6) { [self] in
                require(!scene.body.isHidden && scene.pet.children.count == bodyKids0 && season.node?.parent === scene.body, "fx30: 1 秒ほどで元の絵に戻り、重ねた絵は外れ、帽子も戻る")
                nextFace()
                require(faces.play(.startled) && faces.lastMode == "art", "fx30: びっくり（2 行目）も絵で出る")
            }
            step(0.3) { [self] in
                if let s = snap() {
                    artShots.append(s)
                    let c = avg(s, Int(petSize.width), Int(petSize.height) + 40), lf = faces.lastFrame
                    let ok = (max(0, lf - 1)...min(7, lf + 1)).contains { abs(faceColor(1, $0).0 - c.0) < 22 && abs(faceColor(1, $0).1 - c.1) < 22 && abs(faceColor(1, $0).2 - c.2) < 22 }
                    require(ok, "fx30: 画像の体の真ん中が、2 行目（びっくり）のコマの色になっている（\(c)）")
                }
                save(artShots, "face-art")
            }
            step(1.0) { [self] in
                require(!scene.body.isHidden, "fx30: 終わると元の絵に戻る")
                // 形が合わない絵・16 コマの絵
                writeFaces("sheet.faces.png", w: 100, h: 100, cols: 1, rows: 1)
                require(!faces.reload() && !faces.hasArt, "fx30: 形が合わない絵（100×100）は読み込まず、今まで通り（壊さない）")
                nextFace(); require(faces.play(.shy) && faces.lastMode == "fallback", "fx30: 形が合わないときは代わりの飾りで出る")
                faces.cancel(); fx.clear()
                writeFaces("sheet.faces.png", w: 3072, h: 832, cols: 16, rows: 2)
                require(faces.reload() && faces.hasArt, "fx30: 16 コマ × 2 行（2 倍）も読み込める")
                try? Data("こわれた".utf8).write(to: facesPNG)
                require(!faces.reload() && !faces.hasArt, "fx30: 壊れたファイルは読み込まず、今まで通り")
                try? FileManager.default.removeItem(at: facesPNG)
                require(!faces.reload() && !faces.hasArt, "fx30: ファイルを消すと絵なしに戻る")
                season.dateOverride = nil; defaults.removeObject(forKey: "seasonal"); defaults.set(false, forKey: "petStill")
            }

            // ===== 設定画面のカード（動き・おしゃべり）=====
            step(0.2) { [self] in
                let model = studio.model
                require(model.bool("fxDecor") && model.bool("musicSway") && model.bool("seasonal"), "fx: 設定の既定はすべてオン（fxDecor・musicSway・seasonal）")
                model.set("fxDecor", false); require(!fx.enabled, "fx: 設定画面のスイッチ fxDecor が fx.enabled に反映される")
                model.set("fxDecor", true)
                model.set("musicSway", false); require(!music.enabled, "fx: musicSway が music.enabled に反映される")
                model.set("musicSway", true)
                model.set("seasonal", false); require(!season.enabled, "fx: seasonal が season.enabled に反映される")
                model.set("seasonal", true)
                let host = NSHostingView(rootView: StudioView(m: model))
                host.frame = NSRect(x: 0, y: 0, width: 780, height: 980)
                let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.contentView = host
                model.page = .motion
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(2) }
                host.cacheDisplay(in: host.bounds, to: rep)
                guard let data = rep.representation(using: .png, properties: [:]), data.count > 10000 else { exit(3) }
                try! data.write(to: URL(fileURLWithPath: "build/live-fx-card" + tag + ".png"))
                print("OK image build/live-fx-card\(tag).png", data.count, "bytes")
            }

            step(0.2) {
                print("TIME-APP 確認用アプリの動いた時間", String(format: "%.1f", Date().timeIntervalSince(started)), "秒")
                print("OK live-fx"); exit(0)
            }
