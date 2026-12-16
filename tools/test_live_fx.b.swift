            // ===== 案 25 音楽が鳴ると揺れる（鳴っているかは外から与える。時計と限度は試験用に差し替え）=====
            var musicClock = 100.0
            var faceClock = 500.0                                            // 表情の時計（案 30）。音楽の確認のつかみでも使う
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
                let vis = panel.occlusionState.contains(.visible) && perSec > 5          // 窓がほかの窓に隠れている（または描画が来ない）と、SpriteKit は描かず、予備のタイマー（約 4 回/秒）だけで進む
                if !vis { print("SKIP fx25: 窓が隠れている・描画が来ない間は描く回数が少ない（\(String(format: "%.1f", perSec)) 回/秒）ので、揺れの大きさ・回数の下限は見ない（上限は見る）") }
                require(!vis || (hi >= 0.03 && lo <= -0.03), "fx25: 体が左右に揺れる（\(String(format: "%.3f", lo))〜\(String(format: "%.3f", hi)) rad）")
                require(hi <= CGFloat(MusicBox.amp) + 0.001 && lo >= -CGFloat(MusicBox.amp) - 0.001, "fx25: 揺れは小さい（最大 \(MusicBox.amp) rad ＝ 約 2.6 度）")
                require(perSec <= 30, "fx25: 描く回数は 30 回/秒以下（\(String(format: "%.1f", perSec)) 回/秒）")
                require(!vis || music.noteCount >= 1, "fx25: ときどき ♪ を出す（\(music.noteCount) 個）")
                let imgs = [shotPos, shotNeg, shotNote].compactMap { $0 }
                require(!vis || imgs.count == 3, "fx25: 画像（右に傾いた・左に傾いた・♪ が出ている）を撮れた（\(imgs.count)/3）")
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

            // ===== 案 25 揺れてはいけない場面を 1 つずつ（査読 F2・F5）=====
            // 外から与えられる場面だけ実際に作る。チャット中・離席で眠っている・投げて飛んでいる最中は外から作れない
            // → MusicLogic.Situation の 1 項目ずつの試験（tools/test_fx.swift）で見る
            func expectBlocked(_ name: String, on: () -> Void, off: () -> Void) {
                on(); music.poll()
                require(!music.swaying && fx.rotation == 0, "fx25: \(name)では止まる")
                off(); music.poll()
                require(music.swaying, "fx25: \(name)が終わると、鳴り続けていればまた揺れる")
            }
            let pressEvent = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            step(0.1) { [self] in
                music.forced = true; music.micForced = nil; music.poll()                  // 鳴り始め
                musicClock += 31; music.poll()
                require(music.swaying, "fx25: （準備）鳴り続けて 31 秒たつと揺れる")
                expectBlocked("散歩中", on: { animate("walk", duration: 60, step: { _ in }) }, off: { cancelAnimation("walk") })
                expectBlocked("窓へ移動中", on: { animate("flight", duration: 60, step: { _ in }) }, off: { cancelAnimation("flight") })
                expectBlocked("ポモドーロの集中", on: { pomodoro.begin() }, off: { pomodoro.stop(); scene.play(.idle) })
                require(pomodoro.running == false, "fx25: （後始末）ポモドーロを止めた")
                expectBlocked("キャラを押している間", on: { view.mouseDown(with: pressEvent) }, off: { view.releaseIfUp() })
                // マイク・カメラが使用中（通話の判定 45 秒を待たない）。通話の設定・邪魔しないモードを切っていても同じ
                defaults.set(false, forKey: "quiet"); defaults.set(false, forKey: "quietCall"); quiet.refreshNow(); music.poll()
                require(!quiet.holding && !quiet.call.inCall && music.swaying, "fx25: （準備）邪魔しないモードも通話の判定も切ってある")
                expectBlocked("マイク・カメラが使用中（通話の設定・邪魔しないモードを切っていても）", on: { music.micForced = true }, off: { music.micForced = false })
                music.forced = false; music.poll()                                                         // いったん鳴りやめる（数え直し）
                music.micForced = true; music.forced = true; music.poll()                                  // 通話のはじめ：出力もマイクも使い始めた
                musicClock += 100; music.poll()
                require(!music.swaying, "fx25: マイクが使用中のあいだは、鳴り続けて 100 秒たっても始めない（通話のはじめの 15〜20 秒に揺れない）")
                music.micForced = false; music.poll()
                require(music.swaying, "fx25: マイクが空いたら、鳴り続けているぶんですぐ揺れる")
                defaults.removeObject(forKey: "quiet"); defaults.removeObject(forKey: "quietCall"); quiet.refreshNow()
            }

            // ===== R1 本当の経路：forced なし（実測の道）のまま、機器の読み取りだけを差し替えて、マイクが使用中なら揺れないこと =====
            // 差し替えるのは music.outputProbe / micProbe（背景キューで呼ぶ読み取り。既定は MusicProbe.outputRunning / CallProbe.inUse）。時計は純粋時計（5 秒ずつ 110 秒ぶん）
            var rClock = 5000.0, outCalls = 0, micCalls = 0, rProbe0 = 0, rMic0 = 0
            let rLock = NSLock()
            let stuck = DispatchSemaphore(value: 0)
            step(0.1) { [self] in
                music.forced = false; music.micForced = nil; music.poll(); fx.clear()                   // いったん鳴りやめる（数え直し）
                music.clock = { rClock }
                music.outputProbe = { rLock.lock(); outCalls += 1; rLock.unlock(); return true }          // 出力：使用中
                music.micProbe = { rLock.lock(); micCalls += 1; rLock.unlock(); return true }             // マイク：使用中
                defaults.set(false, forKey: "quiet"); defaults.set(false, forKey: "quietCall"); quiet.refreshNow()   // 邪魔しないモードも通話の判定も切る（マイクの読み取りだけで止まること）
                music.forced = nil                                                                      // 実測の道（forced なし）
                rProbe0 = music.probeCount
            }
            for _ in 0..<22 { step(0.08) { [self] in rClock += 5; music.poll() } }                       // 5 秒ずつ 110 秒ぶん
            step(0.3) { [self] in
                rLock.lock(); let o = outCalls, m = micCalls; rLock.unlock()
                require(music.forced == nil && rClock >= 5110, "fx25 R1: （準備）forced なしのまま、純粋時計で 110 秒たった（時計 \(rClock)）")
                require(!music.swaying, "fx25 R1: 実測の道で「出力 使用中・マイク 使用中」が 110 秒続いても、揺れ始めない（通話のはじめの 15〜20 秒に揺れない）")
                require(music.probeCount - rProbe0 >= 15 && o >= 15, "fx25 R1: 機器の読み取りが繰り返し行われている（読んだ回数 \(music.probeCount - rProbe0)・出力 \(o) 回）")
                require(m >= 15, "fx25 R1: 出力が使用中のあいだは、マイクの読み取りも行われている（\(m) 回。マイクの結果を使わない・読まない形に壊すとここで落ちる）")
                rMic0 = m
                music.micProbe = { rLock.lock(); micCalls += 1; rLock.unlock(); return false }            // マイクが空いた
                rClock += 5; music.poll()
            }
            step(0.3) { [self] in
                require(music.swaying && micCalls > rMic0, "fx25 R1: マイクが空くと、鳴り続けているぶんすぐ揺れ始める（同じ実測の道）")
                // S5・R4：背景の読み取りが戻らないとき（coreaudiod が詰まる）でも、5 秒たてば「読めなかった」とみなして揺れが止まる
                music.outputProbe = { stuck.wait(); return true }
                rClock += 5; music.poll()                                                               // 新しい読み取りを始める（戻ってこない）
                rClock += 2; music.poll()
                require(music.swaying, "fx25 S5: 読み取りが戻らなくても、2 秒ではまだ止めない")
                rClock += 6; music.poll()
                require(!music.swaying, "fx25 S5: 読み取りが 5 秒戻らなければ「読めなかった」とみなして揺れが止まる")
                stuck.signal()                                                                          // 詰まりを解く
            }
            step(0.3) { [self] in
                music.outputProbe = { MusicProbe.outputRunning() }; music.micProbe = { CallProbe.inUse() }   // 後始末：既定の読み取りに戻す
                music.forced = false; music.micForced = nil; music.poll(); fx.clear()
                music.clock = { musicClock }
                defaults.removeObject(forKey: "quiet"); defaults.removeObject(forKey: "quietCall"); quiet.refreshNow()
                music.forced = true; music.micForced = false; music.poll(); musicClock += 31; music.poll()   // 次の確認のために、鳴り続けて揺れている状態に戻す
                require(music.swaying, "fx25 R1: （後始末）読み取りを既定に戻し、揺れている状態に戻した")
            }

            // ===== 合流で壊れやすい 2 点（REPORT §5-3）=====
            // (1) touch（案 24）が view.onDragStart を包んでも、びっくり（案 30）と touch の傾きの両方が動く
            // (2) 音楽の揺れの最中につかんでも、傾きを書くのが重ならない（つかんだ瞬間に揺れが止まり、放して戻している間は揺れ・照れの揺すりが書かない）
            // ※ 本物のドラッグ（view.dragging）は、実際にマウスを動かさないと作れない。ここでは押した状態（pressed）と、touch が傾きを書く関数を直接呼ぶ。
            //   押した状態は描くたびに App が解く（マウスのボタンは実際には押されていないため）ので、つかんでいる間の確認は押した直後の同期の部分と touch 側の傾きに絞る
            var tiltSamples: [(z: CGFloat, tilt: Double)] = [], dragX = 800.0, dragT0 = 0.0, dragSampler: Timer?, zBefore: CGFloat = 0, probe0 = 0
            step(0.1) { [self] in
                require(music.swaying, "fx25: （準備）揺れている最中")
                faces.cancel(); fx.clear(); faces.clock = { faceClock }                   // （この時点では表情をまだ一度も出していない＝lastKind が .startled なら、このつかみで出た）
                view.mouseDown(with: pressEvent)                                          // 本物の押し方（pressed）
                view.onDragStart?()                                                       // App の本物の処理（touch の傾き・ホバー・待ちをやめる）＋ fx の包み（びっくり・揺れを止める）
                require(faces.lastKind == .startled, "fx30: touch が onDragStart を包んでも、つかむとびっくりが出る（合流後）")
                require(!music.swaying && fx.rotation == 0, "fx25: つかんだ瞬間に揺れが止まる（0.5 秒の見直しを待たない）")
                music.forced = false; music.poll()                                         // 曲はいったん終わったことにする（確認用アプリは押した状態をすぐ解くので、つかんでいる間に揺れが戻らないように）
                dragT0 = CACurrentMediaTime()
                dragSampler = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [self] _ in
                    let nowT = CACurrentMediaTime(); dragX = 800 - 700 * (nowT - dragT0)                // 左へ 700pt/s で動かし続ける（時刻から位置を決める＝タイマーが遅れても速さは同じ）
                    toss.track(CGPoint(x: dragX, y: 300), now: nowT)
                    toss.frame(nowT)                                                     // 窓が隠れていて描画が来ない間も傾きが進むよう、こちらからも 1 回進める（本番の frame hook と同じ関数）
                    tiltSamples.append((scene.pet.zRotation, toss.tilt))
                }
            }
            // 標本が 12 個（傾きが十分に立ち上がる数。8 個では立ち上がりの途中）たまるまで最大 2 秒待つ。機器が忙しくてタイマーが遅れると標本が少なく、速さが出ず傾きが 0 のままになる＝偶発の失敗の元（R3）
            stepWait(2.0, { tiltSamples.count >= 12 }) { [self] enough in
                dragSampler?.invalidate()
                let maxTilt = tiltSamples.map { abs($0.tilt) }.max() ?? 0
                print("LIVE つかんでいる間の傾き：標本 \(tiltSamples.count) 個、touch の傾き 最大 \(String(format: "%.3f", maxTilt)) rad")
                if enough { require(maxTilt >= 0.03, "fx25: つかんで動かすと touch の傾きが付く（標本 \(tiltSamples.count) 個・最大 \(String(format: "%.3f", maxTilt)) rad。touch の動きは変わらない）") }
                else { print("SKIP fx25: 機器が忙しく、2 秒待っても標本が \(tiltSamples.count) 個（12 個未満）しか取れなかったので、touch の傾きの下限は見ない（傾きの値＝touch の値は見る）") }
                require(tiltSamples.allSatisfy { abs(Double($0.z) - $0.tilt) < 1e-5 }, "fx25: つかんでいる間の傾きは touch の値そのもの（\(tiltSamples.count) 個の標本）")
                // 放す：傾きを 0.25 秒で戻す（touch の Toss.settleTilt）。そのあいだ、揺れや照れの揺すりは傾きを書かず、揺れ始めもしない
                music.forced = true; music.poll(); musicClock += 31                        // 鳴り直して 31 秒たった
                toss.settleTilt()
                require(isAnimating("toss-settle"), "fx25: 放すと touch が傾きを戻し始める（toss-settle）")
                music.poll()
                require(!music.swaying, "fx25: 傾きを戻している間は揺れ始めない")
                zBefore = scene.pet.zRotation
                fx.setShake(0.03); fx.setSway(0.04)
                require(scene.pet.zRotation == zBefore && abs(zBefore) > 0.01, "fx25: 傾きを戻している間は、揺れ・照れの揺すりが傾きを書かない（touch の戻しだけ。\(String(format: "%.3f", Double(zBefore))) rad のまま）")
                fx.setShake(0); fx.setSway(0)
            }
            step(0.8) { [self] in                                                        // 戻しの tween は 0.25 秒（窓が隠れていて描画が約 4 回/秒でも終わる長さ）
                require(!isAnimating("toss-settle") && scene.pet.zRotation == 0, "fx25: 0.25 秒で傾きが 0 に戻る（touch の動き）")
                music.poll()
                require(music.swaying, "fx25: 戻し終わると、鳴り続けていればまた揺れる")
            }
            step(0.2) { [self] in
                music.forced = false; music.micForced = nil; music.poll(); fx.clear()
                require(!music.swaying && !hasFrameHooks && scene.pet.zRotation == 0, "fx25: 音が止まると揺れも止まり、frame hook も残らない")
                // 実測の読み取りは背景キューで行い、main へ返す（鳴っているかは環境しだいなので、値は見ない）
                probe0 = music.probeCount
                music.forced = nil; music.poll()
            }
            step(0.5) { [self] in
                require(music.probeCount > probe0, "fx25: 実測（forced なし）は背景キューで読んで main へ返す（読んだ回数 \(music.probeCount)）")
                music.forced = false; music.micForced = nil; music.poll(); fx.clear()
                require(!music.swaying, "fx25: （後始末）鳴っていないことにして止める")
            }

            // ===== 案 30 照れ・びっくりの表情（絵が無いときの代わり → 絵を置いたとき → 形が合わないとき）=====
            func nextFace() { faceClock += 3 }                               // 続けて出さない決まり（2.5 秒）を試験では時計を進めて越える
            func avg(_ img: CGImage, _ cx: Int, _ cy: Int, _ half: Int = 3) -> (Int, Int, Int) {     // 画像の左上原点の (cx, cy) まわりの平均色
                let a = pixels(img); var r = 0, g = 0, b = 0, n = 0
                for y in max(0, cy - half)...min(img.height - 1, cy + half) { for x in max(0, cx - half)...min(img.width - 1, cx + half) {
                    let i = (y * img.width + x) * 4; r += Int(a[i]); g += Int(a[i + 1]); b += Int(a[i + 2]); n += 1 } }
                return (r / n, g / n, b / n)
            }
            /// 体の真ん中あたりの平均色（画像の大きさ＝画面の倍率（1 倍・2 倍）に合わせる）
            func bodyCenter(_ img: CGImage) -> (Int, Int, Int) {
                let k = Double(img.width) / Double(petSize.width)
                return avg(img, Int(Double(img.width) / 2), Int(Double(petSize.height) / 2 * k + 40 * k / 2 * 1.0), Int(max(1, (3 * k / 2).rounded())))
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
            var bodyKids0 = 0, hopMax: CGFloat = 0, shakeMax: CGFloat = 0, face0 = 0
            var faceSampler: Timer?
            step(0.3) { [self] in
                require(!faces.hasArt && !FileManager.default.fileExists(atPath: facesPNG.path), "fx30: 表情の絵（sheet.faces.png）が無いときは読み込まない")
                fx.clear(); scene.play(.idle); defaults.set(false, forKey: "seasonal"); season.refresh()     // 帽子は外して確かめる（頬を隠さないよう）
                gazeOn = false; scene.gaze = nil; scene.body.zRotation = 0                                    // 目で追う（マウスの位置で体が傾く）を切る＝環境やマウスの位置に左右されない
                faceClock = 1000; faces.clock = { faceClock }                                // 音楽の確認のつかみ（500）より後の時刻から
                if let s = snap() { shyShots.append(s) }
                bodyKids0 = scene.body.children.count
                require(faces.play(.shy) && faces.lastMode == "fallback" && faces.lastKind == .shy, "fx30: 絵が無いとき、照れは代わりの飾り（頬と揺れ）で出る")
                require(scene.body.children.count == bodyKids0 + 1, "fx30: 頬の節点（楕円 2 つの入れ物）が body に付く")
                require(!faces.play(.shy), "fx30: 続けては出さない（2.5 秒あける）")
                faceSampler = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [self] _ in shakeMax = max(shakeMax, abs(fx.rotation)) }
            }
            step(0.3) { [self] in
                // 頬の確かめ：同じ瞬間（同じコマ・同じ傾き）の絵を、頬を出したまま／頬の入れ物を隠して 2 枚撮り、頬の位置で「桃色が足された」ことを見る
                // （別の瞬間の絵と比べない＝待機のコマ・目で追う・マウスの位置に左右されない。肌の色が暗くても明るくても、足された桃色の割合で見る）
                guard let blush = faces.blushNode, blush.children.count == 2, let withBlush = snap() else { require(false, "fx30: 頬の節点が取れて、絵が撮れる"); return }
                if blush.alpha < 0.05 && !windowVisible() { print("SKIP fx30: 窓が隠れていて描画が来ず、頬がまだ出ていない（alpha \(blush.alpha)）ので、頬の画素の確認は飛ばす"); return }
                blush.isHidden = true
                guard let without = snap() else { require(false, "fx30: 頬を隠した絵が撮れる"); return }
                blush.isHidden = false
                shyShots.append(withBlush)
                let a = pixels(withBlush), b = pixels(without)
                let kx = Double(withBlush.width) / Double(scene.size.width), ky = Double(withBlush.height) / Double(scene.size.height)
                var boxes: [(x0: Int, x1: Int, y0: Int, y1: Int)] = []
                for n in blush.children {
                    let c = scene.convert(n.position, from: blush)
                    let hw = Double(n.xScale) / 2 * kx + 2, hh = Double(n.yScale) / 2 * ky + 2
                    let px = Double(c.x) * kx, py = (Double(scene.size.height) - Double(c.y)) * ky          // 画像は左上が原点
                    boxes.append((Int(px - hw), Int(px + hw), Int(py - hh), Int(py + hh)))
                }
                let pinkRGB = (255.0, 133.0, 153.0)                                                          // 頬の色（1.0, 0.52, 0.60）
                var added = 0, closer = 0, sumT = 0.0, outside = 0
                for y in 0..<withBlush.height { for x in 0..<withBlush.width {
                    let i = (y * withBlush.width + x) * 4
                    let d = max(abs(Int(a[i]) - Int(b[i])), abs(Int(a[i + 1]) - Int(b[i + 1])), abs(Int(a[i + 2]) - Int(b[i + 2])), abs(Int(a[i + 3]) - Int(b[i + 3])))
                    guard d > 2 else { continue }
                    guard boxes.contains(where: { x >= $0.x0 && x <= $0.x1 && y >= $0.y0 && y <= $0.y1 }) else { outside += 1; continue }
                    guard b[i + 3] >= 200 else { continue }                                                  // 体の上の画素だけ（透明な所に重なった分は数えない）
                    let br = Double(b[i]), bg = Double(b[i + 1]), bb = Double(b[i + 2])
                    let vr = pinkRGB.0 - br, vg = pinkRGB.1 - bg, vb = pinkRGB.2 - bb, len2 = vr * vr + vg * vg + vb * vb
                    guard len2 > 40 * 40 else { continue }                                                   // もともと桃色に近い所は比べにくい
                    let dr = Double(a[i]) - br, dg = Double(a[i + 1]) - bg, db = Double(a[i + 2]) - bb
                    added += 1; sumT += (dr * vr + dg * vg + db * vb) / len2                                 // 桃色へ何割寄ったか
                    if (pinkRGB.0 - Double(a[i])) * (pinkRGB.0 - Double(a[i])) + (pinkRGB.1 - Double(a[i + 1])) * (pinkRGB.1 - Double(a[i + 1])) + (pinkRGB.2 - Double(a[i + 2])) * (pinkRGB.2 - Double(a[i + 2])) < len2 { closer += 1 }
                } }
                let t = added > 0 ? sumT / Double(added) : 0
                print("LIVE 頬：変わった画素（頬の位置・体の上）\(added) 個、うち桃色に近づいた \(closer) 個、桃色の足され方の平均 \(String(format: "%.2f", t))（1 で真っ桃色）、頬の外で変わった画素 \(outside) 個")
                require(added >= px(30), "fx30: 頬の位置の画素が変わっている（桃色が足された。\(added) 個）")
                require(Double(closer) >= Double(added) * 0.9, "fx30: 変わった画素のほとんどが桃色に近づいている（\(closer)/\(added)）")
                require(t >= 0.05 && t <= 0.5, "fx30: ただし目立ちすぎない（薄い桃色。足された割合 \(String(format: "%.2f", t)) が 0.05〜0.5）")
                require(outside <= 8, "fx30: 同じ瞬間の 2 枚なので、頬の外はほぼ変わらない（\(outside) 画素）")
            }
            step(0.35) { [self] in if let s = snap() { shyShots.append(s) } }
            step(0.6) { [self] in
                faceSampler?.invalidate()
                require((!windowVisible() || shakeMax >= 0.015) && shakeMax <= 0.05 + 0.001, "fx30: 小さく揺れる（最大 \(String(format: "%.3f", shakeMax)) rad）")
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
                    require(!windowVisible() || count(s) { r, g, b in r > 220 && g > 80 && g < 130 && b < 100 } >= px(30), "fx30: 画像に「！」（橙）が写っている")
                }
            }
            step(0.3) { [self] in if let s = snap() { startleShots.append(s) } }
            step(0.8) { [self] in
                faceSampler?.invalidate()
                require((!windowVisible() || hopMax >= 6) && hopMax <= 9.5, "fx30: 小さく跳ねる（最大 \(String(format: "%.1f", hopMax)) pt）")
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
                    let c = bodyCenter(s)                                                   // 体の真ん中あたり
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
                    let c = bodyCenter(s), lf = faces.lastFrame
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
