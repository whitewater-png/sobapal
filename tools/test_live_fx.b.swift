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

            step(0.2) {
                print("TIME-APP 確認用アプリの動いた時間", String(format: "%.1f", Date().timeIntervalSince(started)), "秒")
                print("OK live-fx"); exit(0)
            }
