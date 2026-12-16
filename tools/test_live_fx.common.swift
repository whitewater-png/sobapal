            setvbuf(stdout, nil, _IOLBF, 0)                                   // 1 行ずつ出す（途中で落ちても、どこまで進んだか残る）
            let started = Date()
            // 窓がほかの窓に隠れていると、確認用アプリは App Nap で眠って、タイマーが大きく遅れる（0.03 秒のタイマーが 0.35 秒に 3 回など）。確認のあいだだけ眠らせない
            let napGuard = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "deskpet fx live check")
            Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in _ = napGuard }              // napGuard を確認が終わるまで持ち続ける
            let tag = ProcessInfo.processInfo.environment["FX_TAG"] ?? ""     // 16 コマの絵のときの画像名の後ろ
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded（\(scene.sheet.cols) 列 × \(scene.sheet.rows) 行）")
            idleTimer?.invalidate(); chatTimer?.invalidate(); stopStroll()      // 勝手に歩き出したり話したりしない（確認を乱さない）
            defaults.set(false, forKey: "petStill"); defaults.set(false, forKey: "petEco"); refreshAppearance()
            require(!mo.reduced && !mo.eco && !mo.concealed, "fx: 飾りを出してよい状態（じっとしていない・省エネでない・隠れていない）")

            // ---- 画像と画素の道具 ----
            func snap() -> CGImage? { view.texture(from: scene)?.cgImage() }
            /// 画素の数で見る確認の基準は、画面の倍率 2 倍のとき。1 倍の画面（外付けのモニターなど）では面積が 1/4 になるので、その分だけ基準を下げる
            let areaK: Double = { guard let s = snap() else { return 1 }; let k = Double(s.width) / Double(petSize.width) / 2; return min(1, k * k) }()
            /// 窓がほかの窓に隠れていないか。隠れていると SpriteKit の描画が来ず（予備のタイマーで約 4 回/秒）、描画に頼る確認は進まない。そのときは「飛ばした」と出す
            func windowVisible() -> Bool { panel.occlusionState.contains(.visible) }
            func px(_ n: Int) -> Int { max(1, Int((Double(n) * areaK).rounded())) }
            func pixels(_ img: CGImage) -> [UInt8] {
                var a = [UInt8](repeating: 0, count: img.width * img.height * 4)
                a.withUnsafeMutableBytes { b in
                    let c = CGContext(data: b.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                }
                return a
            }
            /// 条件に合う画素の数（r g b は 0〜255、不透明なものだけ）
            func count(_ img: CGImage, _ ok: (Int, Int, Int) -> Bool) -> Int {
                let a = pixels(img); var n = 0
                for i in stride(from: 0, to: a.count, by: 4) where a[i + 3] > 200 && ok(Int(a[i]), Int(a[i + 1]), Int(a[i + 2])) { n += 1 }
                return n
            }
            func pink(_ r: Int, _ g: Int, _ b: Int) -> Bool { r > 230 && g > 90 && g < 170 && b > 120 && b < 200 }
            /// 何枚かを横に並べて 1 枚の PNG に（背景は薄い灰色。窓の外は写らないので、窓の中に収まっているかも見える）
            func save(_ imgs: [CGImage], _ name: String, scale: CGFloat = 2) {
                guard let f = imgs.first else { return }
                let gap = 10, w = f.width, h = f.height
                let W = (w + gap) * imgs.count + gap, H = h + 2 * gap
                let ctx = CGContext(data: nil, width: Int(CGFloat(W) * scale / 2), height: Int(CGFloat(H) * scale / 2), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.scaleBy(x: scale / 2, y: scale / 2)
                ctx.setFillColor(CGColor(red: 0.90, green: 0.91, blue: 0.94, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
                ctx.interpolationQuality = .high
                for (i, im) in imgs.enumerated() {
                    let r = CGRect(x: gap + i * (w + gap), y: gap, width: w, height: h)
                    ctx.setFillColor(CGColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1)); ctx.fill(r)
                    ctx.draw(im, in: r)
                }
                guard let out = ctx.makeImage(), let data = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]), data.count > 3000 else { print("FAIL image", name); exit(3) }
                let path = "build/live-fx-" + name + tag + ".png"
                try! data.write(to: URL(fileURLWithPath: path))
                print("OK image", path, data.count, "bytes", out.width, "x", out.height)
            }
            print("LIVE 窓の大きさ", petSize, "頭の位置（idle の先頭コマ）", scene.headPoint(row: 0, col: 0), "idle の頭の枠の上端からの割合", scene.sheet.headGap[0][0])

            // 起動のあいさつの吹き出し（1 秒後に出る）は消しておく（吹き出しが出ている間は「止まっている間は描かない」が止めないため）
            step(1.0) { [self] in bubble.hide() }
            step(0.4) { }
