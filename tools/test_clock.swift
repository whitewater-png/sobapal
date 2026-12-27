// クロックアクションの純粋部分の確認（Sources/ClockLogic.swift の PURE 部分と、Launcher.swift の PURE 部分）
var ok = 0, ng = 0
func check(_ name: String, _ cond: Bool, _ detail: String = "") {
    if cond { ok += 1; print("OK", name) } else { ng += 1; print("NG", name, detail) }
}
func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
/// 真上を 0 度として時計回りの角度 deg、長さ r のベクトルから向きを出す
func secAt(_ deg: Double, r: Double = 50) -> Int? {
    let a = deg * Double.pi / 180
    return ClockLogic.sector(dx: CGFloat(r * sin(a)), dy: CGFloat(r * cos(a)))
}

// ---------- A 方向（45 度ずつ 8 つ。境目は 22.5 度。中央の円の中は方向なし） ----------
check("A 8 方向の真ん中：上・右上・右・右下・下・左下・左・左上 が 0〜7",
      [(0.0, 50.0), (50, 50), (50, 0), (50, -50), (0, -50), (-50, -50), (-50, 0), (-50, 50)]
        .enumerated().allSatisfy { ClockLogic.sector(dx: CGFloat($0.element.0), dy: CGFloat($0.element.1)) == $0.offset })
check("A 境目の内側と外側：20° は上、25° は右上、65° は右上、70° は右、-20° は上、-25° は左上",
      secAt(20) == 0 && secAt(25) == 1 && secAt(65) == 1 && secAt(70) == 2 && secAt(-20) == 0 && secAt(-25) == 7)
var wrong: [Int] = []
for deg in 0..<360 {
    let want = ((deg * 2 + 45) / 90) % 8      // 22.5 度ずらして 45 度ごと（整数の度は境目に乗らない）
    if secAt(Double(deg)) != want { wrong.append(deg) }
}
check("A 1 度ずつ 360 通りが、すべて正しい向き", wrong.isEmpty, "\(wrong.prefix(10))")
check("A 45 度回すと、向きがちょうど 1 つ進む", (0..<360).allSatisfy { d in secAt(Double(d)).flatMap { s in secAt(Double(d + 45)).map { $0 == (s + 1) % 8 } } == true })
check("A 長さが変わっても向きは同じ（30・100・800）", [30.0, 100, 800].allSatisfy { r in (0..<8).allSatisfy { secAt(Double($0 * 45 + 7), r: r) == $0 } })
check("A 中央の円：25 の長さは方向なし、26 は方向あり", ClockLogic.sector(dx: 0, dy: 25) == nil && ClockLogic.sector(dx: 0, dy: 26) == 0)
check("A 斜めでも、長さで円の内外を決める（18,18＝25.5 は無し、19,19＝26.9 は右上）", ClockLogic.sector(dx: 18, dy: 18) == nil && ClockLogic.sector(dx: 19, dy: 19) == 1)
check("A ちょうど中心・非数・無限大は方向なし（落ちない）", ClockLogic.sector(dx: 0, dy: 0) == nil && ClockLogic.sector(dx: .nan, dy: 5) == nil && ClockLogic.sector(dx: .nan, dy: .nan) == nil)
check("A 円の大きさを引数で変えられる", ClockLogic.sector(dx: 0, dy: 10, dead: 5) == 0 && ClockLogic.sector(dx: 0, dy: 10, dead: 12) == nil)
check("A 方向の名前・番号が 8 つずつで、時計回り", ClockLogic.dirIDs == ["up", "upRight", "right", "downRight", "down", "downLeft", "left", "upLeft"]
      && ClockLogic.dirNames == ["上", "右上", "右", "右下", "下", "左下", "左", "左上"])

// ---------- B ジェスチャの流れ（押す → 動かす → 離す） ----------
func run(_ g: inout ClockGesture, _ steps: [(String, CGPoint)]) -> [ClockGesture.Out] {
    steps.map { s in
        switch s.0 { case "m": return g.move(s.1); case "u": return g.up(s.1); default: return .none }
    }
}
do {   // 動かさずに離す＝メニュー
    var g = ClockGesture(); g.down(pt(100, 100))
    check("B 押しただけ：ダイヤルは出ない", g.phase == .pressed && g.dir == nil)
    check("B 動かさずに離すとメニュー", g.up(pt(100, 100)) == .menu && g.phase == .idle)
}
do {   // 手ぶれ（10 未満）はクリック
    var g = ClockGesture(); g.down(pt(100, 100))
    let o = run(&g, [("m", pt(100, 105)), ("m", pt(103, 102))])
    check("B 10 未満の動きは何も起きない", o == [.none, .none] && g.phase == .pressed)
    check("B そのまま離すとメニュー（手ぶれはクリック）", g.up(pt(104, 103)) == .menu)
}
do {   // 動かしたが中央の円の中で離す＝取り消し（メニューも出さない）
    var g = ClockGesture(); g.down(pt(100, 100))
    let o = g.move(pt(100, 112))
    check("B 10 以上動かすとダイヤルを出す（方向はまだ無い）", o == .showDial && g.phase == .dial && g.dir == nil)
    check("B 円の中で離すと取り消し（メニューも実行も無い）", g.up(pt(100, 112)) == .cancel && g.phase == .idle)
}
do {   // 方向を決めて離す
    var g = ClockGesture(); g.down(pt(100, 100))
    check("B 一気に遠くへ動かすと、出すのと方向が同時に決まる", g.move(pt(100, 140)) == .showDial && g.dir == 0)
    check("B 同じ向きのままなら知らせない", g.move(pt(102, 150)) == .none && g.dir == 0)
    check("B 向きが変わったら知らせる（右上）", g.move(pt(140, 140)) == .dir(1) && g.dir == 1)
    check("B 円へ戻ると方向なしを知らせる", g.move(pt(105, 105)) == .dir(nil) && g.dir == nil)
    check("B また方向へ出して離すと、その方向を実行（右）", g.move(pt(150, 100)) == .dir(2) && g.up(pt(150, 100)) == .fire(2) && g.phase == .idle)
}
do {   // 離した位置で最後に決める（動きの知らせが届かなくても）
    var g = ClockGesture(); g.down(pt(100, 100)); _ = g.move(pt(140, 100))
    check("B 離した位置が優先：最後に右にいても、左で離したら左を実行", g.up(pt(60, 100)) == .fire(6))
}
do {   // 動きの知らせが 1 回も無いまま、遠くで離した
    var g = ClockGesture(); g.down(pt(100, 100))
    check("B 動きの知らせが無くても、遠くで離したら方向を実行（下）", g.up(pt(100, 40)) == .fire(4))
    var h = ClockGesture(); h.down(pt(100, 100))
    check("B 動きの知らせが無く、近くで離したらメニュー", h.up(pt(104, 100)) == .menu)
}
do {   // 取りこぼし・押していないとき
    var g = ClockGesture()
    check("B 押していないのに離しても何も起きない", g.up(pt(1, 1)) == .none && g.move(pt(2, 2)) == .none && g.abort() == .none)
    g.down(pt(0, 0)); _ = g.move(pt(0, 50))
    check("B 離す合図が届かなかったら取り消し（実行しない）", g.abort() == .cancel && g.phase == .idle && g.up(pt(0, 50)) == .none)
    g.down(pt(0, 0))
    check("B 押しただけで取りこぼしても、メニューは出さず取り消し", g.abort() == .cancel && g.phase == .idle)
    g.down(pt(0, 0)); _ = g.move(pt(0, 50)); g.down(pt(500, 500))
    check("B 途中でもう一度押されたら、新しい押しとして最初から（ダイヤルも消える）", g.phase == .pressed && g.dir == nil && g.origin == pt(500, 500))
}
do {   // 決まった道のりを何本も：期待は、道のりだけから別に計算する
    var seed: UInt64 = 0x9E3779B97F4A7C15
    func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
    var bad = 0, menus = 0, fires = 0, cancels = 0
    for _ in 0..<2000 {
        var g = ClockGesture(); let o = pt(rnd() * 2000 - 500, rnd() * 1200 - 200); g.down(o)
        let t = rnd(), spread = t < 0.3 ? 14.0 : (t < 0.5 ? 60.0 : 240.0)     // 手ぶれ（10 を超えない）・円のあたり・大きな動き を混ぜる
        var far = 0.0, last = o
        for _ in 0..<Int(rnd() * 8) {
            last = pt(o.x + (rnd() - 0.5) * spread, o.y + (rnd() - 0.5) * spread)
            far = max(far, hypot(last.x - o.x, last.y - o.y))
            _ = g.move(last)
        }
        let rel = rnd() < 0.5 ? last : pt(o.x + (rnd() - 0.5) * spread, o.y + (rnd() - 0.5) * spread)
        far = max(far, hypot(rel.x - o.x, rel.y - o.y))
        let want: ClockGesture.Out
        if far < 10 { want = .menu }                     // 一度も 10 を超えていない
        else if let d = ClockLogic.sector(dx: rel.x - o.x, dy: rel.y - o.y) { want = .fire(d) }
        else { want = .cancel }
        let got = g.up(rel)
        if got != want || g.phase != .idle { bad += 1 }
        switch got { case .menu: menus += 1; case .fire: fires += 1; case .cancel: cancels += 1; default: break }
    }
    check("B 2000 本の道のりで、離したときの結果が期待と同じ", bad == 0, "\(bad) 本ちがう")
    check("B 3 つの結果（メニュー・実行・取り消し）がどれも十分に出ている（試験が偏っていない）", menus > 100 && fires > 100 && cancels > 100, "menu=\(menus) fire=\(fires) cancel=\(cancels)")
}

// ---------- C キーの書き方と制限 ----------
func chord(_ s: String) -> ClockChord? { ClockKey.parse(s) }
check("C cmd+c → 文字 c のキー(8)に ⌘", chord("cmd+c").map { $0.code == 8 && $0.cmd && !$0.ctrl && !$0.opt && !$0.shift } == true)
check("C 大文字・空白・別名：Cmd+C / ' CMD + c ' / command+c が同じ", ["Cmd+C", " CMD + c ", "command+c", "COMMAND+C"].allSatisfy { chord($0) == chord("cmd+c") && chord($0) != nil })
check("C 修飾キーの別名：ctrl/control, opt/option/alt, shift", chord("control+left") == chord("ctrl+left") && chord("alt+tab") == chord("opt+tab") && chord("option+tab") == chord("opt+tab") && chord("shift+left")?.shift == true)
check("C 並べ方がちがっても同じ：shift+cmd+z と cmd+shift+z と z+cmd+shift", chord("shift+cmd+z") == chord("cmd+shift+z") && chord("z+cmd+shift") == chord("cmd+shift+z") && chord("cmd+shift+z") != nil)
check("C 正規の書き方は ctrl・opt・shift・cmd の順", chord("cmd+shift+opt+ctrl+z")?.canonical == "ctrl+opt+shift+cmd+z" && chord("Cmd+C")?.canonical == "cmd+c")
check("C 表示は記号：⌘C・⇧⌘Z・⌃⌥⇧⌘F5・⌘←", chord("cmd+c")?.display == "⌘C" && chord("shift+cmd+z")?.display == "⇧⌘Z" && chord("ctrl+opt+shift+cmd+f5")?.display == "⌃⌥⇧⌘F5" && chord("cmd+left")?.display == "⌘←")
check("C キーの番号（コピー 8・貼り付け 9・切り取り 7・全選択 0・取り消し 6・左 123・F5 96・Esc 53・Space 49・Return 36・Delete 51）",
      [("cmd+c", 8), ("cmd+v", 9), ("cmd+x", 7), ("cmd+a", 0), ("cmd+z", 6), ("left", 123), ("f5", 96), ("esc", 53), ("cmd+space", 49), ("cmd+return", 36), ("cmd+delete", 51)]
        .allSatisfy { chord($0.0)?.code == UInt16($0.1) })
check("C 修飾キーの印は macOS の値と同じ（⌘ ⇧ ⌃ ⌥）",
      chord("cmd+c")?.flagsRaw == CGEventFlags.maskCommand.rawValue && chord("shift+left")?.flagsRaw == CGEventFlags.maskShift.rawValue
      && chord("ctrl+left")?.flagsRaw == CGEventFlags.maskControl.rawValue && chord("opt+left")?.flagsRaw == CGEventFlags.maskAlternate.rawValue
      && chord("ctrl+opt+shift+cmd+left")?.flagsRaw == (CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue | CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue))
let allowed = ["cmd+v", "cmd+a", "ctrl+left", "shift+right", "shift+up", "f5", "f20", "esc", "cmd+space", "ctrl+space", "cmd+return", "cmd+delete", "cmd+1", "ctrl+tab", "cmd+up",
               "pageup", "pagedown", "home", "end", "ctrl+opt+shift+cmd+f20", "ctrl+a", "cmd+forwarddelete", "cmd+0", "cmd+9", "opt+delete", "opt+left", "opt+return", "opt+tab", "opt+forwarddelete",
               "shift+cmd+z", "opt+cmd+left"]
check("C 使えるもの \(allowed.count) 通りがすべて読める", allowed.allSatisfy { chord($0) != nil }, "\(allowed.filter { chord($0) == nil })")
let refused = ["", " ", "c", "shift+c", "1", "return", "delete", "space", "tab", "shift+return", "shift+delete", "shift+space", "shift+tab", "forwarddelete", "enter",
               "cmd", "cmd+", "+c", "cmd++c", "cmd+cmd+c", "cmd+c+v", "cmd+ctrl", "cmd+shift", "cmd+unknown", "cmd+あ", "cmd+c d", "cmd+\u{0}c", "cmd+c\n", "f21", "f0",
               "opt+z", "opt+1", "opt+space", "shift+opt+a", "opt+shift+7", "shift+opt+space", "opt+e", "cmd+-", "cmd+=", "cmd+;", "cmd+[", "cmd+,", "cmd+.", "cmd+/", "cmd+\\", "cmd+`", "cmd+'", "shift+1", "shift+a", "a+b", "ctrl+opt+shift+cmd", String(repeating: "cmd+", count: 3000) + "c"]
check("C 使えないもの \(refused.count) 通りがすべて断られる（文字そのもの・Return/Delete/Space/Tab 単独・修飾キーだけ・知らないキー・二重）", refused.allSatisfy { chord($0) == nil }, "\(refused.filter { chord($0) != nil })")
do {   // 制限の中身：⌘⌃⌥ を含まないと送れるのは操作キーだけ
    let plainOK = ["esc", "left", "right", "up", "down", "home", "end", "pageup", "pagedown", "shift+left"] + (1...20).map { "f\($0)" }
    check("C ⌘⌃⌥ なしで使えるのは、Esc・矢印・Home/End・PageUp/Down・F1〜F20 だけ", plainOK.allSatisfy { chord($0) != nil })
    let letters = "abcdefghijklmnopqrstuvwxyz0123456789".map { String($0) }
    check("C 英字と数字は、⌘ か ⌃ があれば使える。⌥ だけ・Shift だけ・なしは使えない（記号や大文字が入力されてしまうため）",
          letters.allSatisfy { chord("cmd+\($0)") != nil && chord("ctrl+\($0)") != nil && chord("shift+cmd+\($0)") != nil && chord("opt+cmd+\($0)") != nil
                               && chord("opt+\($0)") == nil && chord("shift+opt+\($0)") == nil && chord($0) == nil && chord("shift+\($0)") == nil })
    check("C Space も同じ：⌘ か ⌃ があれば使える。⌥ だけ・なしは使えない", chord("cmd+space") != nil && chord("ctrl+space") != nil && chord("opt+space") == nil && chord("space") == nil)
    check("C Return・Tab・Delete・ForwardDelete は、⌘⌃⌥ のどれかがあれば使える。Shift だけ・なしは使えない",
          ["return", "tab", "delete", "forwarddelete"].allSatisfy { k in chord("cmd+\(k)") != nil && chord("ctrl+\(k)") != nil && chord("opt+\(k)") != nil && chord(k) == nil && chord("shift+\(k)") == nil })
    check("C 英字・数字のキーの番号が重ならない", Set(letters.compactMap { chord("cmd+\($0)")?.code }).count == letters.count)
}
check("C 長さの上限：空白で水増しした書き方は断る（中身は正しくても）。ふつうの余白は通す",
      chord("cmd+" + String(repeating: " ", count: ClockKey.maxLength) + "c") == nil && chord("cmd+c" + String(repeating: " ", count: ClockKey.maxLength)) == nil
      && chord("  cmd + c  ") != nil && "cmd+c".count < ClockKey.maxLength)
check("C 失敗の種類：英字・数字・Space で ⌘⌃ が無い→⌘ か ⌃ が要る／Return 等で ⌘⌃⌥ が無い→修飾キーが要る／知らないキー・二重→書き方",
      ClockKey.analyze("c") == .failure(.needsCommandOrControl) && ClockKey.analyze("shift+a") == .failure(.needsCommandOrControl) && ClockKey.analyze("opt+z") == .failure(.needsCommandOrControl)
      && ClockKey.analyze("space") == .failure(.needsCommandOrControl) && ClockKey.analyze("1") == .failure(.needsCommandOrControl)
      && ClockKey.analyze("return") == .failure(.needsModifier) && ClockKey.analyze("shift+delete") == .failure(.needsModifier)
      && ClockKey.analyze("cmd+unknown") == .failure(.syntax) && ClockKey.analyze("cmd+cmd+c") == .failure(.syntax) && ClockKey.analyze("") == .failure(.syntax))
check("C 危ない組み合わせに注意が出る（⌘Q・⌘W・⌘⌫・⇧⌘⌫・⌃⌘Q・⌥⌘Esc・⇧⌘Q）", ["cmd+q", "cmd+w", "cmd+delete", "shift+cmd+delete", "ctrl+cmd+q", "opt+cmd+esc", "shift+cmd+q"].allSatisfy { ClockLogic.danger($0) != nil })
check("C ふつうの組み合わせには出ない（コピー・貼り付け・保存・元に戻す）", ["cmd+c", "cmd+v", "cmd+s", "cmd+z", "cmd+shift+z", "f5"].allSatisfy { ClockLogic.danger($0) == nil })
check("C 危ない判定は書き方に左右されない（Q+Cmd・COMMAND+q）", ClockLogic.danger("Q+Cmd") != nil && ClockLogic.danger("COMMAND+q") != nil && ClockLogic.danger("読めない") == nil)
check("C すぐ選べる組み合わせ（プリセット）は、すべて読めて、危なくない", ClockLogic.keyPresets.count >= 6 && ClockLogic.keyPresets.allSatisfy { chord($0.chord) != nil && ClockLogic.danger($0.chord) == nil && !$0.name.isEmpty && $0.name.count <= ClockLogic.nameLimit })

// ---------- D 一覧の読み込み ----------
func js(_ o: Any) -> Data { try! JSONSerialization.data(withJSONObject: o) }
func e(_ n: String, _ k: String, _ t: String) -> [String: Any] { ["name": n, "kind": k, "target": t] }
do {
    var l = ClockLogic.load(nil)
    check("D ファイルが無ければ 8 つとも空で、注意なし", l.slots.count == 8 && l.slots.allSatisfy { $0 == nil } && l.invalid == 0 && l.unknown == 0 && !l.unreadable && ClockLogic.notices(l).isEmpty)
    l = ClockLogic.load(js(["up": e("コピー", "key", "cmd+c"), "down": e("貼り付け", "key", "cmd+v"), "left": e("計算機", "app", "/System/Applications/Calculator.app"),
                              "upLeft": e("下", "folder", "~/Downloads"), "right": e("ページ", "url", "https://www.apple.com/jp/"), "downRight": e("日付", "script", "date | pbcopy")]))
    check("D 方向の名前どおりの場所に入る（上=0・右=2・右下=3・下=4・左=6・左上=7）", l.slots[0]?.name == "コピー" && l.slots[4]?.name == "貼り付け" && l.slots[6]?.kind == "app" && l.slots[7]?.kind == "folder" && l.slots[2]?.kind == "url" && l.slots[3]?.kind == "script")
    check("D 書いていない方向は空のまま", l.slots[1] == nil && l.slots[5] == nil && l.invalid == 0 && l.unknown == 0)
    check("D key の中身は書いたとおり残す（書き換えない）", ClockLogic.load(js(["up": e("コピー", "key", "Cmd + C")])).slots[0]?.target == "Cmd + C")
}
check("D 配列・壊れた JSON・空・大きすぎるものは読めない扱い", ClockLogic.load(Data("[1]".utf8)).unreadable && ClockLogic.load(Data("{ broken".utf8)).unreadable && ClockLogic.load(Data()).unreadable
      && ClockLogic.load(Data(count: ClockLogic.maxFileSize + 1)).unreadable && ClockLogic.load(Data("null".utf8)).unreadable)
check("D 読めない扱いでも、8 つの空の枠は返す（落ちない）", ClockLogic.load(Data("[1]".utf8)).slots.count == 8)
do {
    let bad: [(String, [String: Any])] = [
        ("知らない種類", ["up": e("a", "exec", "/bin/ls")]), ("名前が空", ["up": e("", "key", "cmd+c")]), ("名前が空白と改行だけ", ["up": e(" \n ", "key", "cmd+c")]),
        ("名前が 13 文字", ["up": e(String(repeating: "あ", count: 13), "key", "cmd+c")]), ("キーが文字だけ", ["up": e("a", "key", "c")]), ("キーが読めない", ["up": e("a", "key", "cmd+zzz")]),
        ("url が javascript", ["up": e("a", "url", "javascript:alert(1)")]), ("url が file", ["up": e("a", "url", "file:///etc/passwd")]), ("app が .app でない", ["up": e("a", "app", "/tmp/run.command")]),
        ("パスが相対", ["up": e("a", "folder", "Downloads")]), ("コマンドに NUL", ["up": e("a", "script", "echo \u{0}")]), ("コマンドが空", ["up": e("a", "script", "  ")]),
        ("値が数字", ["up": 5]), ("値が null", ["up": NSNull()]), ("値が配列", ["up": [1, 2]]), ("target が数字", ["up": ["name": "a", "kind": "key", "target": 5]]),
    ]
    for (label, obj) in bad {
        let l = ClockLogic.load(js(obj))
        check("D 飛ばして数える：\(label)", l.invalid == 1 && l.slots[0] == nil && !l.unreadable, "invalid=\(l.invalid) slot=\(String(describing: l.slots[0]))")
    }
    check("D 12 文字ちょうどの名前は通る", ClockLogic.load(js(["up": e(String(repeating: "あ", count: 12), "key", "cmd+c")])).slots[0] != nil)
    check("D 名前の制御文字・向きを変える記号は除く", ClockLogic.load(js(["up": e("コ\u{202E}ピ\n", "key", "cmd+c")])).slots[0]?.name == "コピ")
    let l = ClockLogic.load(js(["center": e("a", "key", "cmd+c"), "UP": e("a", "key", "cmd+c"), "up": e("a", "key", "cmd+c"), "": e("a", "key", "cmd+c")]))
    check("D 知らない方向の名前は飛ばして数える（大文字ちがいも別物）", l.unknown == 3 && l.slots[0] != nil && l.invalid == 0, "unknown=\(l.unknown)")
    let m = ClockLogic.load(js(["up": e("a", "exec", "x"), "down": e("b", "key", "cmd+v"), "foo": 1]))
    check("D 壊れた件があっても、読める件は残る", m.slots[4]?.name == "b" && m.invalid == 1 && m.unknown == 1)
    check("D 注意の文：読めない・飛ばした件数・知らない方向", ClockLogic.notices(ClockLogic.Loaded(slots: Array(repeating: nil, count: 8), invalid: 2, unknown: 1, unreadable: true)).count == 3
          && ClockLogic.notices(ClockLogic.Loaded(slots: Array(repeating: nil, count: 8), invalid: 2, unknown: 0, unreadable: false)).first?.contains("2") == true)
}

// ---------- E 書き出しと見本 ----------
let sample = ClockLogic.sample
check("E 見本は 8 つとも入っていて、全部この検証を通る（腐らない）", sample.count == 8 && sample.allSatisfy { $0 != nil } && sample.allSatisfy { s in s.flatMap { ClockLogic.entry(from: ["name": $0.name, "kind": $0.kind, "target": $0.target]) } == s })
check("E 見本のキーは危なくない・名前は 12 文字まで", sample.compactMap { $0 }.filter { $0.kind == "key" }.allSatisfy { ClockLogic.danger($0.target) == nil } && sample.compactMap { $0 }.allSatisfy { $0.name.count <= ClockLogic.nameLimit })
check("E 見本は上=コピー・下=貼り付け", sample[0]?.target == "cmd+c" && sample[4]?.target == "cmd+v")
let enc = ClockLogic.encode(sample)
check("E 書き出して読み戻すと同じ", ClockLogic.load(enc).slots == sample && ClockLogic.load(enc).invalid == 0)
check("E もう一度書き出しても同じバイト（順番が決まっている）", ClockLogic.encode(ClockLogic.load(enc).slots) == enc)
check("E 空の方向は書かない", String(decoding: ClockLogic.encode([sample[0], nil, nil, nil, nil, nil, nil, nil]), as: UTF8.self).components(separatedBy: "\"kind\"").count == 2)
let bigSlots = (0..<8).map { i in LauncherEntry(name: "大\(i)", kind: "script", target: String(repeating: "😀", count: LauncherLogic.scriptLimit)) as LauncherEntry? }
let bigData = ClockLogic.encode(bigSlots)
check("E 8 件 × コマンドの上限（2000 文字）を絵文字で書いても、書いたファイルが読める大きさに収まり、読み戻せる", bigData.count <= ClockLogic.maxFileSize && ClockLogic.load(bigData).slots == bigSlots && !ClockLogic.load(bigData).unreadable, "\(bigData.count) / \(ClockLogic.maxFileSize)")
check("E 全部空なら空の {} を書く（読み戻しても空）", ClockLogic.load(ClockLogic.encode(Array(repeating: nil, count: 8))).slots.allSatisfy { $0 == nil } && !ClockLogic.load(ClockLogic.encode(Array(repeating: nil, count: 8))).unreadable)
check("E 日本語はそのまま読める形で書く（\\u 記号にしない）", String(decoding: enc, as: UTF8.self).contains("コピー"))

// ---------- F 設定画面の入力の確かめ（保存してよいか。理由の文） ----------
func chk(_ n: String, _ k: String, _ t: String) -> (entry: LauncherEntry?, problem: String?) { ClockLogic.check(name: n, kind: k, target: t) }
check("F 正しい入力は通り、理由は無い", chk("コピー", "key", "cmd+c").entry == LauncherEntry(name: "コピー", kind: "key", target: "cmd+c") && chk("コピー", "key", "cmd+c").problem == nil)
check("F 名前が空：表示名を入れる", chk("", "key", "cmd+c").problem?.contains("表示名") == true && chk("  ", "key", "cmd+c").entry == nil)
check("F 名前が長い：12 文字まで", chk(String(repeating: "あ", count: 13), "key", "cmd+c").problem?.contains("12") == true)
check("F 種類が空：種類を選ぶ", chk("a", "", "x").problem?.contains("種類") == true && chk("a", "exec", "x").entry == nil)
check("F キー：英字だけ・⌥ だけは「⌘ か ⌃」が要る／Return 等だけは「⌘⌃⌥」が要る／読めないは書き方",
      chk("a", "key", "c").problem?.contains("⌘（cmd）か ⌃（ctrl）") == true && chk("a", "key", "opt+z").problem?.contains("⌘（cmd）か ⌃（ctrl）") == true
      && chk("a", "key", "return").problem?.contains("⌥（opt）") == true && chk("a", "key", "return").problem?.contains("⌘（cmd）か ⌃（ctrl）") == false
      && chk("a", "key", "zzz+q").problem?.contains("読めません") == true && chk("a", "key", "").problem != nil)
check("F url：http か https", chk("a", "url", "ftp://x.example").problem?.contains("http") == true && chk("a", "url", "https://example.com").entry != nil)
check("F app：.app の場所", chk("a", "app", "/tmp/a.command").problem?.contains(".app") == true && chk("a", "app", "/Applications/Safari.app").entry != nil)
check("F folder：/ か ~ で始める", chk("a", "folder", "Downloads").problem?.contains("/") == true && chk("a", "folder", "~/Downloads").entry != nil)
check("F script：空は理由つきで断る・全文のまま通す（改行を許す）", chk("a", "script", "").problem?.contains("コマンド") == true && chk("a", "script", "echo a\necho b").entry?.target == "echo a\necho b")
check("F 通ったものは、一覧の検証でも同じように通る（画面と読み込みで食い違わない）",
      [("a", "key", "cmd+v"), ("a", "app", "/Applications/Safari.app"), ("a", "folder", "/tmp"), ("a", "url", "https://example.com"), ("a", "script", "ls")]
        .allSatisfy { t in chk(t.0, t.1, t.2).entry.flatMap { ClockLogic.entry(from: ["name": $0.name, "kind": $0.kind, "target": $0.target]) } == chk(t.0, t.1, t.2).entry })
check("F 一覧の検証で断られるものは、画面でも断られる", [("a", "key", "c"), ("a", "url", "javascript:1"), ("a", "app", "/x/y"), ("a", "folder", "x"), ("", "key", "cmd+c")].allSatisfy { chk($0.0, $0.1, $0.2).entry == nil && chk($0.0, $0.1, $0.2).problem != nil })
check("F 種類の名前（画面に出す）が 6 つそろっている", ClockLogic.kinds == ["app", "folder", "url", "script", "key", "deskpet"] && ClockLogic.kinds.allSatisfy { !ClockLogic.kindTitle($0).isEmpty })

// ---------- G ファイルへの保存（退避つき） ----------
let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("clocktest-\(getpid())-\(UUID().uuidString)", isDirectory: true)
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }
func names(_ d: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []).sorted() }
do {
    let d = tmp.appendingPathComponent("a"); let f = d.appendingPathComponent("clock.json")
    check("G 無いファイルを読むと空", ClockStore.read(f).slots.allSatisfy { $0 == nil } && !ClockStore.read(f).unreadable)
    check("G 保存先のフォルダが無くても作って書ける", ClockStore.write(sample, to: f) && ClockStore.read(f).slots == sample)
    check("G 初めての保存では退避ファイルを作らない（元が無いので）", names(d) == ["clock.json"], "\(names(d))")
    let before = try! Data(contentsOf: f)
    var s2 = sample; s2[0] = LauncherEntry(name: "別", kind: "key", target: "cmd+x")
    check("G 2 回目の保存：新しい中身が読み戻せる", ClockStore.write(s2, to: f) && ClockStore.read(f).slots == s2)
    check("G 前の版が clock.json.bak に残る（バイトまで同じ）", (try? Data(contentsOf: d.appendingPathComponent("clock.json.bak"))) == before)
    check("G 正常な一覧のときは「壊れていた」退避を作らない・一時ファイルも残らない", names(d) == ["clock.json", "clock.json.bak"], "\(names(d))")
}
do {
    let d = tmp.appendingPathComponent("b"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let f = d.appendingPathComponent("clock.json")
    let broken = js(["up": e("x", "exec", "/bin/ls"), "down": e("貼り付け", "key", "cmd+v"), "mystery": 1])
    try! broken.write(to: f)
    check("G 読めない項目が混ざった状態を読むと、飛ばした件数が出る", ClockStore.read(f).invalid == 1 && ClockStore.read(f).unknown == 1)
    check("G 保存できる", ClockStore.write(sample, to: f, now: Date(timeIntervalSince1970: 1_800_000_000)))
    let kept = names(d).filter { $0.hasPrefix("clock.broken-") }
    check("G 読めなかった中身を含む元のファイルが、バイトまで同じまま別名で残る", kept.count == 1 && (try? Data(contentsOf: d.appendingPathComponent(kept[0]))) == broken, "\(names(d))")
    check("G 退避の名前に日時が入る", kept.first?.hasPrefix("clock.broken-") == true && kept.first?.hasSuffix(".json") == true && (kept.first?.count ?? 0) > "clock.broken-.json".count)
    _ = ClockStore.write(sample, to: f, now: Date(timeIntervalSince1970: 1_800_000_000))
    check("G 退避の対象は「読めなかった中身がある元のファイル」だけ（2 回目の保存では増えない）", names(d).filter { $0.hasPrefix("clock.broken-") }.count == 1, "\(names(d))")
    try! broken.write(to: f)
    _ = ClockStore.write(sample, to: f, now: Date(timeIntervalSince1970: 1_800_000_000))
    let kept2 = names(d).filter { $0.hasPrefix("clock.broken-") }
    check("G 同じ秒にもう一度壊れたものを保存しても、前の退避を上書きしない（番号を足して 2 つ残る）", kept2.count == 2 && kept2.allSatisfy { (try? Data(contentsOf: d.appendingPathComponent($0))) == broken }, "\(names(d))")
}
do {
    let d = tmp.appendingPathComponent("c"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let f = d.appendingPathComponent("clock.json")
    let junk = Data("{ これは JSON ではない".utf8); try! junk.write(to: f)
    check("G 読めないファイルを読むと、読めない扱い（中身は消さない）", ClockStore.read(f).unreadable && (try? Data(contentsOf: f)) == junk)
    check("G 読めないファイルへ保存する前に、元を別名で残す", ClockStore.write(sample, to: f) && names(d).filter { $0.hasPrefix("clock.broken-") }.count == 1
          && (try? Data(contentsOf: d.appendingPathComponent(names(d).first { $0.hasPrefix("clock.broken-") }!))) == junk && ClockStore.read(f).slots == sample)
    let big = d.appendingPathComponent("big.json"); try! Data(count: ClockLogic.maxFileSize + 10).write(to: big)
    check("G 大きすぎるファイルは読まない（読めない扱い）", ClockStore.read(big).unreadable)
    check("G 書けない場所へは false を返して落ちない", !ClockStore.write(sample, to: URL(fileURLWithPath: "/dev/null/x/clock.json")))
    check("G 全部空で保存すると {} になり、読み戻しても空（保存で消せる）", ClockStore.write(Array(repeating: nil, count: 8), to: f) && ClockStore.read(f).slots.allSatisfy { $0 == nil } && !ClockStore.read(f).unreadable)
}

// ---------- H キー配列（英字・数字は、いまの配列でその文字が出るキーへ。別のキーを送らない） ----------
// 正解は、実装の表ではなく、macOS に入っている本物の配列データ（US・Dvorak・French・German・Colemak）と、配列の並びの知識から決める
func layoutData(_ id: String) -> Data? {
    let list = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    for s in list {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID),
              (Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? String) == id,
              let d = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { continue }
        return Unmanaged<CFData>.fromOpaque(d).takeUnretainedValue() as Data
    }
    return nil
}
let kb = UInt32(LMGetKbdType())
let us = layoutData("com.apple.keylayout.US"), dv = layoutData("com.apple.keylayout.Dvorak"), fr = layoutData("com.apple.keylayout.French")
let de = layoutData("com.apple.keylayout.German"), co = layoutData("com.apple.keylayout.Colemak"), dq = layoutData("com.apple.keylayout.DVORAK-QWERTYCMD")
check("H（前提）この Mac に、US・Dvorak・French・German・Colemak の配列データがある", us != nil && dv != nil && fr != nil && de != nil && co != nil, "us=\(us != nil) dv=\(dv != nil) fr=\(fr != nil) de=\(de != nil) co=\(co != nil)")
func res(_ key: String, _ data: Data?, cmd: Bool = true) -> UInt16? {
    guard let data, let c = ClockKey.parse("cmd+\(key)") else { return nil }
    return ClockLayout.resolve(defaultCode: c.code, key: key, command: cmd, layoutData: data, keyboardType: kb)
}
if let us {
    // 実装の表（ClockKey の番号）が、本物の US 配列と食い違っていない：英字 26・数字 10 のすべて
    let all = Array("abcdefghijklmnopqrstuvwxyz0123456789").map { String($0) }
    let wrong = all.filter { k in
        guard let c = ClockKey.parse("cmd+\(k)") else { return true }
        return ClockLayout.character(code: c.code, layoutData: us, keyboardType: kb, command: false) != k
    }
    check("H キーの番号の表は、本物の US 配列と全部（36 個）合っている", wrong.isEmpty, "合わない: \(wrong)")
    check("H US 配列では、36 個すべてが、表の番号のまま（変わらない）", all.allSatisfy { res($0, us) == ClockKey.parse("cmd+\($0)")?.code })
}
check("H Dvorak：x→11・c→34・v→47・z→44（QWERTY の番号のまま送ると、別のキーになる）", res("x", dv) == 11 && res("c", dv) == 34 && res("v", dv) == 47 && res("z", dv) == 44, "\(String(describing: res("x", dv))) \(String(describing: res("c", dv))) \(String(describing: res("v", dv))) \(String(describing: res("z", dv)))")
check("H Dvorak：a は同じ場所（0）、s は ; の場所（41）", res("a", dv) == 0 && res("s", dv) == 41)
check("H French（AZERTY）：a→12・z→13・q→0・w→6・m→41", res("a", fr) == 12 && res("z", fr) == 13 && res("q", fr) == 0 && res("w", fr) == 6 && res("m", fr) == 41, "\(String(describing: res("a", fr))) \(String(describing: res("z", fr))) \(String(describing: res("q", fr))) \(String(describing: res("w", fr))) \(String(describing: res("m", fr)))")
check("H German（QWERTZ）：z→16・y→6（y と z が入れ替わる）", res("z", de) == 16 && res("y", de) == 6)
check("H Colemak：x・c・v・z は同じ場所（7・8・9・6）、d は g の場所（5）", res("x", co) == 7 && res("c", co) == 8 && res("v", co) == 9 && res("z", co) == 6 && res("d", co) == 5)
check("H French：数字は ⇧ なしでは出ない配列なので、見つからず nil（別のキーを送らない）", res("1", fr) == nil && res("7", fr) == nil)
check("H 配列データが無い・壊れている（空）ときは nil（落ちない）", ClockLayout.resolve(defaultCode: 8, key: "c", command: true, layoutData: Data(), keyboardType: kb) == nil)
if let dq {
    // 「Dvorak - QWERTY ⌘」は、⌘ を押したときだけ QWERTY の並びになる配列：⌘C は QWERTY の c の場所（8）。⌃ だけのときは Dvorak の c（34）
    check("H Dvorak-QWERTY⌘：⌘ ありなら c→8、⌘ なしなら c→34", res("c", dq, cmd: true) == 8 && res("c", dq, cmd: false) == 34, "\(String(describing: res("c", dq, cmd: true))) \(String(describing: res("c", dq, cmd: false)))")
}
check("H 英字・数字でないキー（矢印・Space・Return・F キー）は、配列に関係なく表の番号のまま",
      ["left", "right", "up", "down", "space", "f5", "home", "esc"].allSatisfy { k in
          guard let c = ClockKey.parse("cmd+\(k)") else { return false }
          return ClockLayout.sendCode(c, layoutData: { dv }, currentLayoutData: { nil }, keyboardType: kb) == c.code && ClockLayout.sendCode(c, layoutData: { nil }, currentLayoutData: { nil }, keyboardType: kb) == c.code })
check("H 英字・数字で、配列データを取れないときは送らない（nil）", { guard let c = ClockKey.parse("cmd+c") else { return false }; return ClockLayout.sendCode(c, layoutData: { nil }, currentLayoutData: { nil }, keyboardType: kb) == nil }())
check("H ClockLayout.sendCode：Dvorak の ⌘X は 11、⌃A は a の場所のまま 0", { guard let x = ClockKey.parse("cmd+x"), let a = ClockKey.parse("ctrl+a") else { return false }
    return ClockLayout.sendCode(x, layoutData: { dv }, currentLayoutData: { nil }, keyboardType: kb) == 11 && ClockLayout.sendCode(a, layoutData: { dv }, currentLayoutData: { nil }, keyboardType: kb) == 0 }())

// ---------- I 方向の入口・危ない注意の文・記号・境界・別名 ----------
check("I 数が壊れて届いても、方向なしで落ちない（無限大・非数の組み合わせ 6 通り）",
      [(CGFloat.infinity, CGFloat.nan), (.nan, .infinity), (.infinity, .infinity), (-.infinity, 5), (5, -.infinity), (.nan, .nan)].allSatisfy { ClockLogic.sector(dx: $0.0, dy: $0.1) == nil })
func dangerHas(_ k: String, _ words: [String]) -> Bool { guard let d = ClockLogic.danger(k) else { return false }; return words.allSatisfy { d.contains($0) } }
check("I 危ない組み合わせの注意の文が、それぞれ別の内容（⌘Q 終了・⌘W 閉じる・⌘⌫ ゴミ箱・⇧⌘⌫ 空にする・⌃⌘Q ロック・⇧⌘Q ログアウト・⌥⇧⌘Q ログアウト・⌥⌘Esc 強制終了）",
      dangerHas("cmd+q", ["終了"]) && dangerHas("cmd+w", ["閉じ"]) && dangerHas("cmd+delete", ["ゴミ箱"]) && dangerHas("shift+cmd+delete", ["ゴミ箱", "空"])
      && dangerHas("ctrl+cmd+q", ["ロック"]) && dangerHas("shift+cmd+q", ["ログアウト"]) && dangerHas("opt+shift+cmd+q", ["ログアウト"]) && dangerHas("opt+cmd+esc", ["強制終了"]))
check("I ⇧⌘⌫ の文は ⌘⌫ の文と別（取り違えない）", ClockLogic.danger("shift+cmd+delete") != ClockLogic.danger("cmd+delete") && ClockLogic.danger("cmd+q") != ClockLogic.danger("cmd+w"))
check("I 同じ種類の、Shift・⌥ を足した組み合わせにも注意が出る（⇧⌘W・⌥⌘W・⌥⌘Q・⌥⌘⌫・⌥⇧⌘⌫）",
      dangerHas("shift+cmd+w", ["閉じ"]) && dangerHas("opt+cmd+w", ["閉じ"]) && dangerHas("opt+cmd+q", ["終了"]) && dangerHas("opt+cmd+delete", ["削除"]) && dangerHas("opt+shift+cmd+delete", ["確認"]))
check("I ターミナルの中断・終わり（⌃C・⌃D）と、送信になりうる ⌘Return にも注意が出る", dangerHas("ctrl+c", ["中断"]) && dangerHas("ctrl+d", ["終わり"]) && dangerHas("cmd+return", ["送信"]))
check("I ふつうの組み合わせには、注意が出ない（⌘A・⌘F・⌥⌘F・⌃A・⌃←・⇧⌘Z・⌘Return 以外の Return 系・F5）", ["cmd+a", "cmd+f", "opt+cmd+f", "ctrl+a", "ctrl+left", "shift+cmd+z", "opt+return", "f5", "cmd+h", "cmd+m"].allSatisfy { ClockLogic.danger($0) == nil })
check("I 記号の表示：Return ↩・Delete ⌫・ForwardDelete ⌦・Tab ⇥・Esc ⎋・Space・Home・End・PageUp・PageDown・矢印",
      ["return": "⌘↩", "delete": "⌘⌫", "forwarddelete": "⌘⌦", "tab": "⌘⇥", "esc": "⌘⎋", "space": "⌘Space", "home": "⌘Home", "end": "⌘End", "pageup": "⌘PageUp", "pagedown": "⌘PageDown", "up": "⌘↑", "down": "⌘↓", "right": "⌘→"]
        .allSatisfy { ClockKey.parse("cmd+\($0.key)")?.display == $0.value })
check("I 注意の文（一覧の読み込み）：3 つが、それぞれの内容を言う（読めない・読めなかった項目の件数・知らない方向の件数）", {
    let n = ClockLogic.notices(ClockLogic.Loaded(slots: Array(repeating: nil, count: 8), invalid: 3, unknown: 5, unreadable: true))
    return n.count == 3 && n[0].contains("読めませんでした") && n[1].contains("読めなかった項目") && n[1].contains("3") && n[2].contains("知らない方向") && n[2].contains("5") }())
check("I キーの別名：escape→esc・backspace→delete・del→delete・fdelete→forwarddelete・pgup→pageup・pgdn→pagedown・pgdown→pagedown",
      ["escape": "esc", "backspace": "delete", "del": "delete", "fdelete": "forwarddelete", "pgup": "pageup", "pgdn": "pagedown", "pgdown": "pagedown"].allSatisfy { ClockKey.parse("cmd+\($0.key)")?.key == $0.value })
check("I 修飾キーの別名：command・control・option・alt", ClockKey.parse("command+control+option+c")?.canonical == "ctrl+opt+cmd+c" && ClockKey.parse("alt+cmd+c")?.canonical == "opt+cmd+c")
check("I 境界：ちょうど 10 動かすとダイヤルが出る・9.9 では出ない／ちょうど中央の円の外（26）は方向あり、25.9 は無し", {
    var g = ClockGesture(); g.down(pt(0, 0)); let a = g.move(pt(9.9, 0))
    var h = ClockGesture(); h.down(pt(0, 0)); let b = h.move(pt(10, 0))
    return a == .none && b != .none && ClockLogic.sector(dx: 26, dy: 0) == 2 && ClockLogic.sector(dx: 25.9, dy: 0) == nil }())
check("I 境界：表示名ちょうど 12 文字は受け、13 文字は断る（画面の確かめ）", ClockLogic.check(name: String(repeating: "あ", count: ClockLogic.nameLimit), kind: "key", target: "cmd+c").entry != nil
      && ClockLogic.check(name: String(repeating: "あ", count: ClockLogic.nameLimit + 1), kind: "key", target: "cmd+c").entry == nil)

// ---------- J ファイル：知らない方向だけの壊れ方・退避できないとき・.bak の世代・シンボリックリンク・大きさのちょうど ----------
do {
    let d = tmp.appendingPathComponent("j1"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let f = d.appendingPathComponent("clock.json")
    // 知らない方向の名前だけが混ざったファイル（読めなかった項目は無い）
    try! js(["up": e("ok", "key", "cmd+c"), "center": e("x", "key", "cmd+v")]).write(to: f)
    let l = ClockStore.read(f)
    check("J（前提）知らない方向だけが混ざっている（読めなかった項目は 0 件・知らない方向 1 件）", l.unknown == 1 && l.invalid == 0 && !l.unreadable, "\(l)")
    check("J 知らない方向だけの壊れ方でも、保存の前に元を別名で残す", ClockStore.write(sample, to: f) && names(d).filter { $0.hasPrefix("clock.broken-") }.count == 1, "\(names(d))")
}
do {
    // 退避の名前（clock.broken-<日時>.json と -2〜-99）を全部ふさぐ → 退避できない → 保存しない。元のファイルは変わらない
    let d = tmp.appendingPathComponent("j2"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let f = d.appendingPathComponent("clock.json")
    let junk = Data("{ これは JSON ではない".utf8); try! junk.write(to: f)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let fm = DateFormatter(); fm.locale = Locale(identifier: "en_US_POSIX"); fm.dateFormat = "yyyyMMdd-HHmmss"; let stamp = fm.string(from: now)
    for n in 1...99 { try! Data("x".utf8).write(to: d.appendingPathComponent("clock.broken-\(stamp)" + (n == 1 ? "" : "-\(n)") + ".json")) }
    check("J 退避の名前が全部ふさがっていると、保存せず false を返す（元のファイルは、そのまま）", !ClockStore.write(sample, to: f, now: now) && (try? Data(contentsOf: f)) == junk)
}
do {
    let d = tmp.appendingPathComponent("j3"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let f = d.appendingPathComponent("clock.json")
    var v1 = sample; v1[0] = LauncherEntry(name: "一", kind: "key", target: "cmd+a")
    var v2 = sample; v2[0] = LauncherEntry(name: "二", kind: "key", target: "cmd+s")
    var v3 = sample; v3[0] = LauncherEntry(name: "三", kind: "key", target: "cmd+d")
    _ = ClockStore.write(v1, to: f); _ = ClockStore.write(v2, to: f); let afterV2 = try! Data(contentsOf: f); _ = ClockStore.write(v3, to: f)
    check("J 3 回続けて保存しても、.bak は、いつも直前の版（2 回目の中身）になる", (try? Data(contentsOf: f.appendingPathExtension("bak"))) == afterV2 && ClockStore.read(f.appendingPathExtension("bak")).slots[0]?.name == "二")
}
do {
    let d = tmp.appendingPathComponent("j4"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    let real = d.appendingPathComponent("real.json"), link = d.appendingPathComponent("clock.json")
    _ = ClockStore.write(sample, to: real)
    try! FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    var s2 = sample; s2[1] = LauncherEntry(name: "リンク", kind: "key", target: "cmd+l")
    check("J シンボリックリンクの clock.json に保存しても、リンクは外れず、リンク先に書かれる", ClockStore.write(s2, to: link)
          && (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == real.path && ClockStore.read(real).slots[1]?.name == "リンク")
    check("J そのとき .bak と退避は、リンクではなく、ふつうのファイル", (try? FileManager.default.destinationOfSymbolicLink(atPath: real.appendingPathExtension("bak").path)) == nil && FileManager.default.fileExists(atPath: real.appendingPathExtension("bak").path))
    let dang = d.appendingPathComponent("dangling.json"), target = d.appendingPathComponent("later.json")
    try! FileManager.default.createSymbolicLink(at: dang, withDestinationURL: target)
    check("J 宙に浮いたリンク（先が無い）に保存すると、リンクを残して、先に書く", ClockStore.write(sample, to: dang) && (try? FileManager.default.destinationOfSymbolicLink(atPath: dang.path)) == target.path && ClockStore.read(target).slots == sample)
}
do {
    let d = tmp.appendingPathComponent("j5"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    let exact = d.appendingPathComponent("exact.json"), over = d.appendingPathComponent("over.json")
    let body = Data(("{" + String(repeating: " ", count: ClockLogic.maxFileSize - 2) + "}").utf8)
    try! body.write(to: exact); try! (body + Data(" ".utf8)).write(to: over)
    check("J 大きさがちょうど上限（\(ClockLogic.maxFileSize) バイト）のファイルは読め、1 バイト大きいと読めない", body.count == ClockLogic.maxFileSize && !ClockStore.read(exact).unreadable && ClockStore.read(over).unreadable)
    check("J 純粋な読み込み（load）でも、上限ちょうどは読め、1 バイト大きいと読めない", !ClockLogic.load(body).unreadable && ClockLogic.load(body + Data(" ".utf8)).unreadable)
}

// ---------- K 前にいるアプリの配列が、ASCII の配列と違うとき（ロシア語などで使っているとき）／キーのイベントを送らずに作って確かめる ----------
let ru = layoutData("com.apple.keylayout.Russian"), abc = layoutData("com.apple.keylayout.ABC")
check("K（前提）Russian・ABC・Dvorak-QWERTY⌘ の配列データがこの Mac にある（無いと、下の確認が黙って飛ぶので、ここで知らせる）", ru != nil && abc != nil && dq != nil, "ru=\(ru != nil) abc=\(abc != nil) dq=\(dq != nil)")
func sc(_ s: String, ascii: Data?, front: Data?) -> UInt16? {
    guard let c = ClockKey.parse(s) else { return nil }
    return ClockLayout.sendCode(c, layoutData: { ascii }, currentLayoutData: { front }, keyboardType: kb)
}
if let us, let fr, let dv, let ru {
    let all = Array("abcdefghijklmnopqrstuvwxyz0123456789").map { String($0) }
    check("K ASCII の配列が US で、前にいるアプリがロシア語：36 個すべて、US の番号のまま送れる（どちらの表でも同じ文字）", all.allSatisfy { sc("cmd+\($0)", ascii: us, front: ru) == ClockKey.parse("cmd+\($0)")?.code })
    check("K ASCII の配列が French（AZERTY）で、前にいるアプリがロシア語：a・z・q・w・m は、別のキーになるので送らない（nil）", ["a", "z", "q", "w", "m"].allSatisfy { sc("cmd+\($0)", ascii: fr, front: ru) == nil })
    check("K 同じ French で、前がロシア語でも、どちらの表でも同じ文字になる英字（例：c・v・x）は送れる", ["c", "v", "x"].allSatisfy { sc("cmd+\($0)", ascii: fr, front: ru) == ClockLayout.resolve(defaultCode: ClockKey.parse("cmd+\($0)")!.code, key: $0, command: true, layoutData: fr, keyboardType: kb) })
    check("K ASCII の配列が Dvorak で、前がロシア語：x は Dvorak では 11 だが、ロシア語の ⌘ の表では別の文字なので、送らない（nil）", sc("cmd+x", ascii: dv, front: ru) == nil)
    check("K 前にいるアプリの配列が ASCII の配列と同じとき、確かめを足さずに、そのまま送れる（Dvorak の x は 11）", sc("cmd+x", ascii: dv, front: dv) == 11 && sc("cmd+x", ascii: dv, front: nil) == 11)
    check("K 英字・数字でないキー（左矢印）は、前にいる配列に関係なく、表の番号のまま", sc("cmd+left", ascii: fr, front: ru) == ClockKey.parse("cmd+left")?.code)
}
if let dq {
    check("K Dvorak-QWERTY⌘ が ASCII の配列で、前がロシア語：⌘ つきの c は 8（QWERTY の位置）で、ロシア語の ⌘ の表とも合うので送れる", ru != nil && sc("cmd+c", ascii: dq, front: ru) == 8)
    // ⌃ だけ（⌘ なし）のとき、この配列の ⌃ の表は、修飾なしの表（c は 34）と並びが違う（34 は ⌃I）。OS が ⌃ の表を読むなら、34 を送ると ⌃I（Tab）になる。
    // どちらの読み方でも間違えないよう、⌃ だけの英字は、両方の表で同じ文字になるときだけ送り、食い違えば送らない（R3-01）
    check("K Dvorak-QWERTY⌘：⌘C は QWERTY の位置（8）で送れる。⌃C は、⌃ の表と修飾なしの表で位置が違うので、送らない（nil）。同じ配列が前でも同じ",
          sc("cmd+c", ascii: dq, front: dq) == 8 && sc("ctrl+c", ascii: dq, front: dq) == nil && sc("ctrl+c", ascii: dq, front: nil) == nil,
          "\(String(describing: sc("cmd+c", ascii: dq, front: dq))) \(String(describing: sc("ctrl+c", ascii: dq, front: dq)))")
    check("K Dvorak-QWERTY⌘：⌃ と ⌘ の両方（⌃⌘C）は、⌘ の表で引くので、8 で送れる（⌘ の表は QWERTY の並び）", sc("ctrl+cmd+c", ascii: dq, front: nil) == 8)
}
// ⌃ だけの英字：この Mac の ASCII 入力の配列を全部使って、「送るなら、その配列の ⌃ の表でも、頼んだ制御文字になる」ことを確かめる（R3-01）
func inputLayouts(asciiOnly: Bool) -> [(id: String, data: Data)] {
    var out: [(String, Data)] = []
    for s in TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource] {
        guard let t = TISGetInputSourceProperty(s, kTISPropertyInputSourceType),
              (Unmanaged<AnyObject>.fromOpaque(t).takeUnretainedValue() as? String) == (kTISTypeKeyboardLayout as String),
              let i = TISGetInputSourceProperty(s, kTISPropertyInputSourceID), let d = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData),
              let id = Unmanaged<AnyObject>.fromOpaque(i).takeUnretainedValue() as? String else { continue }
        if asciiOnly {
            guard let a = TISGetInputSourceProperty(s, kTISPropertyInputSourceIsASCIICapable),
                  CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(a).takeUnretainedValue()) else { continue }
        }
        out.append((id, Unmanaged<CFData>.fromOpaque(d).takeUnretainedValue() as Data))
    }
    return out
}
func asciiLayouts() -> [(id: String, data: Data)] { inputLayouts(asciiOnly: true) }
let allAscii = asciiLayouts()
let allLayouts = inputLayouts(asciiOnly: false)        // 非 ASCII の配列（ロシア語など）も含む
check("K ⌃（前提）この Mac に、ASCII 入力の配列が 10 個以上ある（0 個だと、下の確認が何も見ずに通ってしまう）", allAscii.count >= 10, "\(allAscii.count)")
var ctrlBad: [String] = [], ctrlSent = 0, ctrlRefused = 0
for (id, data) in allAscii {
    for u in "abcdefghijklmnopqrstuvwxyz".unicodeScalars {
        let k = String(u), ctrlCh = String(UnicodeScalar(u.value - 0x60)!)
        guard let ch = ClockKey.parse("ctrl+\(k)") else { continue }
        if let code = ClockLayout.sendCode(ch, layoutData: { data }, currentLayoutData: { nil }, keyboardType: kb) {
            ctrlSent += 1
            if ClockLayout.character(code: code, layoutData: data, keyboardType: kb, command: false, control: true) != ctrlCh
                || ClockLayout.character(code: code, layoutData: data, keyboardType: kb, command: false) != k { ctrlBad.append("\(id):\(k)") }
        } else { ctrlRefused += 1 }
    }
}
check("K ⌃ だけの英字：ASCII 入力の全配列（\(allAscii.count) 個）× a〜z で、送るなら、⌃ の表でも修飾なしの表でも頼んだ文字（食い違う組 0）", ctrlBad.isEmpty && ctrlSent > 1000, "bad=\(ctrlBad.prefix(5)) sent=\(ctrlSent) refused=\(ctrlRefused)")
check("K ⌃ だけの英字：ふつうの配列（US・ABC・Dvorak・French・German・Colemak）では、26 文字とも送れる（使えなくなっていない）",
      ["com.apple.keylayout.US", "com.apple.keylayout.ABC", "com.apple.keylayout.Dvorak", "com.apple.keylayout.French", "com.apple.keylayout.German", "com.apple.keylayout.Colemak"].allSatisfy { id in
          guard let d = allAscii.first(where: { $0.id == id })?.data else { return false }
          return "abcdefghijklmnopqrstuvwxyz".allSatisfy { ClockLayout.sendCode(ClockKey.parse("ctrl+\($0)")!, layoutData: { d }, currentLayoutData: { nil }, keyboardType: kb) != nil } })
if let us, let ru {
    check("K ⌃ だけの英字：ASCII が US で、前がロシア語：⌃C は 8 で送れる（ロシア語の ⌃ の表でも同じ制御文字）", sc("ctrl+c", ascii: us, front: ru) == 8)
    check("K ⌃ と数字：制御文字が決まっていないので、これまでどおり、US では 18（⌃1）で送れる", sc("ctrl+1", ascii: us, front: nil) == 18)
}
// 前にいる配列の ⌃ の表（ASCII の配列の ⌃ の表とは別に見る）
if let us, let dv {
    check("K ⌃ だけの英字：ASCII が US で前が Dvorak（8 は Dvorak では j）なら、前の配列の ⌃ の表で別の制御文字なので送らない（nil）。逆（ASCII が Dvorak で前が US）も送らない",
          sc("ctrl+c", ascii: us, front: dv) == nil && sc("ctrl+c", ascii: dv, front: us) == nil)
}
let lith = allAscii.first { l in ClockLayout.character(code: 8, layoutData: l.data, keyboardType: kb, command: false, control: true) != "\u{03}"
    && ClockLayout.character(code: 8, layoutData: l.data, keyboardType: kb, command: true) == "c" }
check("K ⌃（前提）この Mac に、「⌘ の表では 8 が c だが、⌃ の表では ⌃C を出さない」配列がある（Lithuanian など。無いと、下の確認が空になる）", lith != nil, "\(lith?.id ?? "なし")")
if let us, let lith {
    check("K ⌃ だけの英字：前の配列（\(lith.id)）は ⌘ の表では合っても、⌃ の表で制御文字を出さないなら、⌃C は送らない（nil）。⌘C は送れる（8）",
          sc("ctrl+c", ascii: us, front: lith.data) == nil && sc("cmd+c", ascii: us, front: lith.data) == 8)
}
// 前にいる配列の「修飾なしの表」も見る（R4-02）：その配列で別の英小文字になる番号は送らない（どちらの表を読まれても、別の制御文字にならない）
let abcL = allAscii.first { $0.id == "com.apple.keylayout.ABC" }, polish = allAscii.first { $0.id == "com.apple.keylayout.Polish" }
check("K ⌃（前提）ABC と Polish の配列がある", abcL != nil && polish != nil)
if let abcL, let polish {
    // Polish では、番号 16（ABC の y）の修飾なしの表は z、⌃ の表は ⌃Y（0x19）。⌃ の表だけを見ると送ってしまうが、修飾なしの表なら別の英字（z）
    let pcode16 = ClockLayout.character(code: 16, layoutData: polish.data, keyboardType: kb, command: false)
    let pctrl16 = ClockLayout.character(code: 16, layoutData: polish.data, keyboardType: kb, command: false, control: true)
    check("K ⌃（前提）Polish の番号 16 は、修飾なしの表で z・⌃ の表で ⌃Y（この組が、下の確認の根拠）", pcode16 == "z" && pctrl16 == "\u{19}", "\(String(describing: pcode16)) \(String(describing: pctrl16))")
    check("K ⌃ だけの英字：ASCII が ABC で前が Polish：⌃Y は送らない（前の配列の修飾なしの表で別の英字になる）。⌃C は送れる（8）",
          sc("ctrl+y", ascii: abcL.data, front: polish.data) == nil && sc("ctrl+c", ascii: abcL.data, front: polish.data) == 8)
}
// 全配列の組（ASCII の配列 A × 前の配列 L）で：送るなら、A・L の ⌃ の表で頼んだ制御文字、L の修飾なしの表で別の英小文字にならない
var pairBad: [String] = [], pairSent = 0
for a in allAscii {
    for l in allAscii where l.data != a.data {
        for u in "abcdefghijklmnopqrstuvwxyz".unicodeScalars {
            let k = String(u), cc = String(UnicodeScalar(u.value - 0x60)!)
            guard let ch = ClockKey.parse("ctrl+\(k)"),
                  let code = ClockLayout.sendCode(ch, layoutData: { a.data }, currentLayoutData: { l.data }, keyboardType: kb) else { continue }
            pairSent += 1
            let lc = ClockLayout.character(code: code, layoutData: l.data, keyboardType: kb, command: false, control: true)
            let lp = ClockLayout.character(code: code, layoutData: l.data, keyboardType: kb, command: false)
            if lc != cc || (lp != k && (lp?.unicodeScalars.count == 1) && (0x61...0x7A).contains(lp!.unicodeScalars.first!.value)) { pairBad.append("\(a.id)×\(l.id):\(k)") }
        }
    }
}
check("K ⌃ だけの英字：ASCII の全配列 × 前の ASCII の配列の全組 × a〜z で、送るものは、前の配列の ⌃ の表で頼んだ制御文字、前の配列の修飾なしの表で別の英小文字にならない",
      pairBad.isEmpty && pairSent > 100000, "bad=\(pairBad.prefix(5)) sent=\(pairSent)")
// ⌘＋英字（B5-01）：前の配列の確かめは「前の配列の ⌘ の表」。⌃ だけのときの確かめ（修飾なしの表）を、⌘ に広げてはいけない
// （「Dvorak - QWERTY ⌘」は、⌘ のときだけ QWERTY の並びなので、広げると、⌘C など 20 文字が、ふつうの配列から送れなくなる）
let dqL = allAscii.first { $0.id == "com.apple.keylayout.DVORAK-QWERTYCMD" }
check("K ⌘（前提）Dvorak - QWERTY ⌘ の配列がある", dqL != nil)
if let us, let dqL {
    check("K ⌘＋英字：ASCII が US で、前が Dvorak - QWERTY ⌘：⌘C は 8 で送れる（前の配列の修飾なしの表で j になっても、⌘ の表では c なので断らない）", sc("cmd+c", ascii: us, front: dqL.data) == 8)
}
var cmdPairBad: [String] = [], cmdPairSent = 0
for a in allAscii {
    for l in allAscii where l.data != a.data {
        for u in "abcdefghijklmnopqrstuvwxyz".unicodeScalars {
            let k = String(u)
            guard let ch = ClockKey.parse("cmd+\(k)") else { continue }
            let got = ClockLayout.sendCode(ch, layoutData: { a.data }, currentLayoutData: { l.data }, keyboardType: kb)
            // 独立な正解：A の ⌘ の表で引いた番号が、前の配列の ⌘ の表でも同じ文字なら、その番号。そうでなければ送らない（前の配列の修飾なしの表は見ない）
            let code = ClockLayout.resolve(defaultCode: ch.code, key: k, command: true, layoutData: a.data, keyboardType: kb)
            let expect: UInt16? = code.flatMap { ClockLayout.character(code: $0, layoutData: l.data, keyboardType: kb, command: true) == k ? $0 : nil }
            if got != nil { cmdPairSent += 1 }
            if got != expect { cmdPairBad.append("\(a.id)×\(l.id):\(k)") }
        }
    }
}
check("K ⌘＋英字：ASCII の全配列 × 前の ASCII の配列の全組 × a〜z で、結果が独立な正解（A の ⌘ の表の番号が、前の配列の ⌘ の表でも同じ文字なら送る）と同じ（⌘ に、⌃ の確かめを広げていない）",
      cmdPairBad.isEmpty && cmdPairSent > 100000, "bad=\(cmdPairBad.prefix(5)) sent=\(cmdPairSent)")
// ⌃⇧・⌃⌥ ＋ 英字は、⌃ だけのときと同じ表で確かめる（文書に書いた。OS が読む表は未確認）。前の配列があるときも（B5-02）
var shiftPairBad: [String] = []
for a in allAscii {
    for l in allAscii where l.data != a.data {
        for u in "abcdefghijklmnopqrstuvwxyz".unicodeScalars {
            let k = String(u)
            let base = ClockLayout.sendCode(ClockKey.parse("ctrl+\(k)")!, layoutData: { a.data }, currentLayoutData: { l.data }, keyboardType: kb)
            for v in ["ctrl+shift+\(k)", "ctrl+opt+\(k)"] where ClockLayout.sendCode(ClockKey.parse(v)!, layoutData: { a.data }, currentLayoutData: { l.data }, keyboardType: kb) != base { shiftPairBad.append("\(a.id)×\(l.id):\(v)") }
        }
    }
}
check("K ⌃⇧・⌃⌥ ＋ 英字：前の配列があるときも、全組 × a〜z で、⌃ だけのときと同じ結果（⌃⇧・⌃⌥ のときだけ、前の配列の確かめを変えない）", shiftPairBad.isEmpty, "bad=\(shiftPairBad.prefix(5))")
if let us, let lith {
    check("K ⌃⇧・⌃⌥ ＋ 英字：ASCII が US で前が \(lith.id)（⌃ の表で制御文字を出さない）：⌃⇧C・⌃⌥C も送らない（nil）", sc("ctrl+shift+c", ascii: us, front: lith.data) == nil && sc("ctrl+opt+c", ascii: us, front: lith.data) == nil)
}
if let abcL, let polish {
    check("K ⌃⇧・⌃⌥ ＋ 英字：ASCII が ABC で前が Polish：⌃⇧Y・⌃⌥Y も送らない（nil）", sc("ctrl+shift+y", ascii: abcL.data, front: polish.data) == nil && sc("ctrl+opt+y", ascii: abcL.data, front: polish.data) == nil)
}
// ⌃⇧・⌃⌥ ＋ 英字は、⌃ だけのときと同じ表で確かめる（全配列・前の配列なし）
check("K ⌃⇧・⌃⌥ ＋ 英字：全配列 × a〜z で、⌃ だけのときと同じ結果（同じ番号、または同じく送らない）",
      allAscii.allSatisfy { lay in "abcdefghijklmnopqrstuvwxyz".allSatisfy { k in
          let base = ClockLayout.sendCode(ClockKey.parse("ctrl+\(k)")!, layoutData: { lay.data }, currentLayoutData: { nil }, keyboardType: kb)
          return ClockLayout.sendCode(ClockKey.parse("ctrl+shift+\(k)")!, layoutData: { lay.data }, currentLayoutData: { nil }, keyboardType: kb) == base
              && ClockLayout.sendCode(ClockKey.parse("ctrl+opt+\(k)")!, layoutData: { lay.data }, currentLayoutData: { nil }, keyboardType: kb) == base } })
// 配列を取る 2 つの関数（TIS）：取れること・ASCII 入力の配列の 1 つと同じこと（常に nil・別の配列を返す、が起きない）
let curData = ClockLayout.currentLayoutData(), frontData = ClockLayout.frontLayoutData()
check("K 配列の取得：いまの ASCII 入力の配列が取れて、この Mac の ASCII 入力の配列の 1 つと同じ（常に nil にならない）", curData != nil && allAscii.contains { $0.data == curData! })
check("K 配列の取得：前にいるアプリの配列が取れる（常に nil にならない。nil だと、前の配列の確かめが黙って外れる）", frontData != nil && frontData!.count >= MemoryLayout<UCKeyboardLayout>.size)
check("K 配列の取得：前にいるアプリの配列は、この Mac の入力の配列（非 ASCII を含む全部）の 1 つとバイトが同じで、実際に文字を引ける（0 埋めやゴミを返さない）",
      frontData != nil && allLayouts.contains { $0.data == frontData! } && ClockLayout.character(code: 0, layoutData: frontData!, keyboardType: kb, command: false) != nil)
check("K 配列の取得：いまの ASCII 入力の配列も、実際に文字を引ける（0 埋めやゴミを返さない）", curData != nil && ClockLayout.character(code: 0, layoutData: curData!, keyboardType: kb, command: false) != nil)
check("K ⌘ も付くとき（⌃⌘ ＋ 英数字）は、⌃ の表の確かめをしない：全配列 × 36 文字で、⌃⌘K の結果が ⌘K の結果と同じ（⌃ の表が制御文字を出さない配列でも断らない）",
      ctrlRefused > 0 && allAscii.allSatisfy { lay in Array("abcdefghijklmnopqrstuvwxyz0123456789").allSatisfy { k in
          ClockLayout.sendCode(ClockKey.parse("ctrl+cmd+\(k)")!, layoutData: { lay.data }, currentLayoutData: { nil }, keyboardType: kb)
              == ClockLayout.sendCode(ClockKey.parse("cmd+\(k)")!, layoutData: { lay.data }, currentLayoutData: { nil }, keyboardType: kb) } })
if let abc {
    // ABC は、どのキーボードの種類でも、36 個すべて表の番号のまま
    let all = Array("abcdefghijklmnopqrstuvwxyz0123456789").map { String($0) }
    let kbs: [UInt32] = [40, 41, 42, 43, 44, 45, 46, 47, 48]
    check("K ABC：キーボードの種類 \(kbs.count) 通りで、36 個すべて表の番号のまま（文書の「ABC では、これまでどおり」の確認）",
          kbs.allSatisfy { t in all.allSatisfy { k in ClockLayout.resolve(defaultCode: ClockKey.parse("cmd+\(k)")!.code, key: k, command: true, layoutData: abc, keyboardType: t) == ClockKey.parse("cmd+\(k)")?.code } })
}
func evs(_ s: String, data: Data?, front: Data? = nil) -> (down: CGEvent, up: CGEvent)? {
    guard let c = ClockKey.parse(s) else { return nil }
    return ClockLayout.events(for: c, layoutData: { data }, currentLayoutData: { front }, keyboardType: kb)
}
func code(_ e: CGEvent) -> Int64 { e.getIntegerValueField(.keyboardEventKeycode) }
let maskAll: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
if let us, let dv {
    let e1 = evs("cmd+c", data: us)
    check("K イベント：⌘C（US）は、キー 8 で、⌘ だけが付き（Shift・⌃・⌥ は付かない）、押す→離す の順", e1 != nil && code(e1!.down) == 8 && code(e1!.up) == 8
          && e1!.down.flags.intersection(maskAll) == .maskCommand && e1!.up.flags.intersection(maskAll) == .maskCommand && e1!.down.type == .keyDown && e1!.up.type == .keyUp)
    // 作れなかった（nil）ときも落ちずに NG を出す（! で落ちると、あとの確認が全部走らない）
    func kc(_ s: String, _ d: Data?, up: Bool = false, front: Data? = nil) -> Int64 { evs(s, data: d, front: front).map { code(up ? $0.up : $0.down) } ?? -1 }
    func fl(_ s: String, _ d: Data?) -> CGEventFlags? { evs(s, data: d)?.down.flags }
    check("K イベント：⌘X は、US ではキー 7、Dvorak ではキー 11（配列に合わせて送る。QWERTY の番号のまま送らない）。押す側も離す側も同じ番号", kc("cmd+x", us) == 7 && kc("cmd+x", dv) == 11 && kc("cmd+x", dv, up: true) == 11 && kc("cmd+x", us, up: true) == 7)
    let chars36 = Array("abcdefghijklmnopqrstuvwxyz0123456789").map { String($0) }
    check("K イベント：Dvorak で、36 個すべて作れて、押す側と離す側が同じキー番号（片方だけ別のキーになる、が起きない）", chars36.allSatisfy { kc("cmd+\($0)", dv) >= 0 && kc("cmd+\($0)", dv) == kc("cmd+\($0)", dv, up: true) })
    let extra: CGEventFlags = [.maskAlphaShift, .maskSecondaryFn, .maskNumericPad, .maskHelp]
    check("K イベント：修飾キーは、頼んだものだけ。CapsLock・fn・テンキー・ヘルプの印は付かない（押す側も離す側も）", ["cmd+c", "ctrl+a", "opt+cmd+left", "ctrl+opt+shift+cmd+f5", "f5"].allSatisfy { s in
        guard let e = evs(s, data: us) else { return false }
        return e.down.flags.intersection(extra).isEmpty && e.up.flags.intersection(extra).isEmpty && e.down.flags.intersection(maskAll) == e.up.flags.intersection(maskAll) })
    let e2 = evs("ctrl+opt+shift+cmd+f5", data: us)
    check("K イベント：⌃⌥⇧⌘F5 は、キー 96 で、4 つの修飾キーがすべて付く", e2 != nil && code(e2!.down) == 96 && e2!.down.flags.intersection(maskAll) == maskAll)
    check("K イベント：修飾キーを 1 つずつ確かめる（⌃A は ⌃ だけ・⌥⌘←は ⌥ と ⌘ だけ・⇧⌘Z は ⇧ と ⌘ だけ）",
          fl("ctrl+a", us)?.intersection(maskAll) == .maskControl
          && fl("opt+cmd+left", us)?.intersection(maskAll) == [.maskAlternate, .maskCommand]
          && fl("shift+cmd+z", us)?.intersection(maskAll) == [.maskShift, .maskCommand])
}
check("K イベント：配列のデータを取れないとき、英字は作らない（nil）が、矢印・F キーは作れる", evs("cmd+c", data: nil) == nil && evs("cmd+left", data: nil) != nil && evs("f5", data: nil) != nil)
check("K イベント：配列に無い文字（French の数字）は作らない（nil）", fr != nil && evs("cmd+1", data: fr) == nil)
// 送る手順（send）：押す→離すの順に 2 つだけ渡し、できたら true。作れなければ何も渡さず false（V01）
if let us, let fr, let ru {
    func rec(_ s: String, _ d: Data?, front: Data? = nil) -> (ok: Bool, types: [CGEventType], codes: [Int64]) {
        var got: [CGEvent] = []
        let ok = ClockLayout.send(ClockKey.parse(s)!, layoutData: { d }, currentLayoutData: { front }, keyboardType: kb, post: { got.append($0) })
        return (ok, got.map { $0.type }, got.map { code($0) })
    }
    let r1 = rec("cmd+c", us)
    check("K 送る手順：⌘C は、キー 8 を、押す（keyDown）→離す（keyUp）の順に 2 つだけ渡し、true を返す", r1.ok && r1.types == [.keyDown, .keyUp] && r1.codes == [8, 8], "\(r1)")
    let r2 = rec("cmd+c", nil)
    check("K 送る手順：配列が取れないとき、何も渡さず、false を返す", !r2.ok && r2.types.isEmpty, "\(r2)")
    let r3 = rec("cmd+a", fr, front: ru)
    check("K 送る手順：前にいる配列と食い違う（French×ロシア語の ⌘A）とき、何も渡さず、false を返す", !r3.ok && r3.types.isEmpty, "\(r3)")
    let r4 = rec("left", nil)
    check("K 送る手順：矢印キーは、配列が取れなくても、2 つ渡して true（番号は 123）", r4.ok && r4.types == [.keyDown, .keyUp] && r4.codes == [123, 123], "\(r4)")
}
// 前にいる配列の引き渡し（R2-01 を、events まで通して確かめる）
if let fr, let ru, let us {
    check("K イベント：ASCII が French で前がロシア語：⌘A は作らない（nil。別のキーになるので）が、⌘C は作れる", evs("cmd+a", data: fr, front: ru) == nil && evs("cmd+c", data: fr, front: ru) != nil)
    check("K イベント：前にいる配列が取れない（nil）ときは、確かめを足さず、ASCII の配列だけで作る（French の ⌘A は作れる）。この動きを固定する", evs("cmd+a", data: fr, front: nil) != nil && evs("cmd+a", data: fr, front: fr) != nil)
    check("K イベント：ASCII が US で前がロシア語：⌘A・⌘Z は作れる（過剰に断らない）", evs("cmd+a", data: us, front: ru) != nil && evs("cmd+z", data: us, front: ru) != nil)
}

// ---------- L 操作キーの番号（試験側に独立に書いた表と、全件突き合わせる）・重複・長さ・境界・ダイヤルのクリック・定番と見本 ----------
let opCodes: [String: Int] = ["return": 36, "tab": 48, "space": 49, "delete": 51, "esc": 53, "forwarddelete": 117, "left": 123, "right": 124, "down": 125, "up": 126,
                              "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
                              "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
                              "f13": 105, "f14": 107, "f15": 113, "f16": 106, "f17": 64, "f18": 79, "f19": 80, "f20": 90]
check("L 操作キー（Return・Tab・Space・Delete・Esc・ForwardDelete・矢印・Home/End・PageUp/Down・F1〜F20 の 34 個）の番号が、独立に書いた表と全部合う",
      opCodes.count == 34 && opCodes.allSatisfy { ClockKey.parse("cmd+\($0.key)")?.code == UInt16($0.value) }, "\(opCodes.filter { ClockKey.parse("cmd+\($0.key)")?.code != UInt16($0.value) }.map { $0.key })")
check("L 同じ修飾キーの二重（shift+shift・ctrl+ctrl・opt+opt・cmd+cmd）は書き方がちがう", ["shift+shift+cmd+c", "ctrl+ctrl+a", "opt+opt+cmd+c", "cmd+cmd+c"].allSatisfy { ClockKey.parse($0) == nil })
let pad64 = "cmd+c" + String(repeating: " ", count: ClockKey.maxLength - 5)
check("L 書き方の長さ：ちょうど \(ClockKey.maxLength) 文字は読め、1 文字多いと読めない（上限そのものも 64）", ClockKey.maxLength == 64 && pad64.count == 64 && ClockKey.parse(pad64) != nil && ClockKey.parse(pad64 + " ") == nil)
check("L 名前が長いときの理由：「いま 13 文字」と、いまの数を言う（上限の数ではない）", ClockLogic.check(name: String(repeating: "あ", count: 13), kind: "key", target: "cmd+c").problem?.contains("いま 13 文字") == true)
check("L 境界：ちょうど 10 動いて、中央の円の中で離すと、取り消し（メニューではない）。9.9 なら、ふつうの右クリック（メニュー）", {
    var a = ClockGesture(); a.down(pt(0, 0)); let r10 = a.up(pt(10, 0))
    var b = ClockGesture(); b.down(pt(0, 0)); let r99 = b.up(pt(9.9, 0))
    return r10 == .cancel && r99 == .menu }())
let ds: CGFloat = 280, dc = ds / 2
check("L ダイヤルのクリック：上・右上・右・右下・下・左下・左・左上が、それぞれ 0〜7（上をクリックすると上が選ばれる。上下が逆でない）",
      [(dc, dc - 100), (dc + 70, dc - 70), (dc + 100, dc), (dc + 70, dc + 70), (dc, dc + 100), (dc - 70, dc + 70), (dc - 100, dc), (dc - 70, dc - 70)]
        .enumerated().allSatisfy { ClockLogic.dialPick(x: $0.element.0, y: $0.element.1, size: ds) == $0.offset })
check("L ダイヤルのクリック：中央の円の中・円の外は、どの方向でもない（取り消しの円は、画面の円と同じ大きさの比）", ClockLogic.dialPick(x: dc, y: dc, size: ds) == nil
      && ClockLogic.dialPick(x: dc + 27, y: dc, size: ds) == nil && ClockLogic.dialPick(x: dc + 28, y: dc, size: ds) == 2 && ClockLogic.dialPick(x: 0, y: 0, size: ds) == nil && ClockLogic.dialPick(x: ds, y: ds, size: ds) == nil)
check("L ダイヤルのクリック：円の線のちょうど上（右端）は選べる（2）。ほんの少し外は選べない（円の判定の <= を < にしない）", ClockLogic.dialPick(x: ds, y: dc, size: ds) == 2 && ClockLogic.dialPick(x: ds + 0.0001, y: dc, size: ds) == nil && ClockLogic.dialPick(x: dc, y: 0, size: ds) == 0 && ClockLogic.dialPick(x: dc, y: -0.0001, size: ds) == nil)
check("L ダイヤルのクリック：円の外のはし（半径の 1.1 倍・1.3 倍）も選べない（円の大きさを広げない）", ClockLogic.dialPick(x: dc + dc * 1.1, y: dc, size: ds) == nil && ClockLogic.dialPick(x: dc + dc * 1.3, y: dc, size: ds) == nil && ClockLogic.dialPick(x: dc, y: dc - dc * 1.1, size: ds) == nil)
check("L ダイヤルのクリック：大きさが変わっても同じ（半分の大きさでも、上は 0・右は 2）", ClockLogic.dialPick(x: 70, y: 20, size: 140) == 0 && ClockLogic.dialPick(x: 120, y: 70, size: 140) == 2)
let expectPresets: [(String, String)] = [("コピー", "cmd+c"), ("貼り付け", "cmd+v"), ("切り取り", "cmd+x"), ("すべて選択", "cmd+a"), ("元に戻す", "cmd+z"), ("やり直し", "shift+cmd+z"), ("保存", "cmd+s"), ("検索", "cmd+f"), ("新規", "cmd+n")]
check("L 定番のキー：名前と組み合わせの対応が、独立に書いた表と同じ（コピーを選ぶと ⌘C）", ClockLogic.keyPresets.count == expectPresets.count && zip(ClockLogic.keyPresets, expectPresets).allSatisfy { $0.name == $1.0 && $0.chord == $1.1 })
let expectSample: [(String, String, String)] = [("コピー", "key", "cmd+c"), ("切り取り", "key", "cmd+x"), ("すべて選択", "key", "cmd+a"), ("元に戻す", "key", "cmd+z"), ("貼り付け", "key", "cmd+v"), ("やり直し", "key", "shift+cmd+z"),
                                                 ("計算機", "app", "/System/Applications/Calculator.app"), ("ダウンロード", "folder", "~/Downloads")]
check("L 見本：8 つの名前・種類・中身が、独立に書いた表と同じ（上＝コピー・下＝貼り付け・左＝計算機・左上＝ダウンロード）",
      ClockLogic.sample.count == 8 && zip(ClockLogic.sample, expectSample).allSatisfy { $0?.name == $1.0 && $0?.kind == $1.1 && $0?.target == $1.2 })

// ---------- N 離す合図を待つ秒数（R2-05：配線の動きは確認用アプリの試験が見る。ここでは、値が妥当な範囲にあることだけを固定する） ----------
check("N 離す合図を待つ秒数は、0.1〜1 秒の間（0 に戻すと、合図が先に来る場合を取りこぼしと見分けられない。1 秒を超えると、動かし終えたあとの片づけが遅れる）", ClockLogic.releaseGrace >= 0.1 && ClockLogic.releaseGrace <= 1.0, "\(ClockLogic.releaseGrace)")

// ---------- M リンク（相対・連鎖・フォルダ自身がリンク）と、行き先がフォルダのとき ----------
do {
    let fm = FileManager.default
    let root = tmp.appendingPathComponent("m1"); try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    func mk(_ p: String) -> URL { let u = root.appendingPathComponent(p); try? fm.createDirectory(at: u, withIntermediateDirectories: true); return u }
    var s2 = sample; s2[3] = LauncherEntry(name: "リンク先", kind: "key", target: "cmd+l")
    func linkDest(_ u: URL) -> String? { try? fm.destinationOfSymbolicLink(atPath: u.path) }
    // (1) 相対リンク：app/clock.json -> ../dotfiles/clock.json
    let app = mk("rel/app"), dot = mk("rel/dotfiles")
    try! fm.createSymbolicLink(atPath: app.appendingPathComponent("clock.json").path, withDestinationPath: "../dotfiles/clock.json")
    check("M 相対リンク（../dotfiles/clock.json）：リンクは残り、リンク先に書かれ、リンクのあるフォルダに余計なものが増えない",
          ClockStore.write(s2, to: app.appendingPathComponent("clock.json")) && linkDest(app.appendingPathComponent("clock.json")) == "../dotfiles/clock.json"
          && ClockStore.read(dot.appendingPathComponent("clock.json")).slots == s2 && names(app) == ["clock.json"] && !fm.fileExists(atPath: root.appendingPathComponent("rel/dotfiles/dotfiles").path), "\(names(app)) \(names(dot))")
    // (2) 連鎖：a.json -> b.json -> c.json（本物）
    let ch = mk("chain")
    try! fm.createSymbolicLink(atPath: ch.appendingPathComponent("b.json").path, withDestinationPath: "c.json")
    try! fm.createSymbolicLink(atPath: ch.appendingPathComponent("a.json").path, withDestinationPath: "b.json")
    check("M 連鎖のリンク（a → b → c）：2 段ともリンクのまま、いちばん先（c）に書かれる", ClockStore.write(s2, to: ch.appendingPathComponent("a.json"))
          && linkDest(ch.appendingPathComponent("a.json")) == "b.json" && linkDest(ch.appendingPathComponent("b.json")) == "c.json" && ClockStore.read(ch.appendingPathComponent("c.json")).slots == s2)
    // (3) フォルダ自身がリンク＋その中の相対リンク（dotfiles を stow などで置いた形）
    let real = mk("dot/pkgA/deskpet"), shared = mk("dot/pkgA/shared"), lib = mk("lib/AppSupport")
    try! fm.createSymbolicLink(atPath: lib.appendingPathComponent("deskpet").path, withDestinationPath: real.path)
    try! fm.createSymbolicLink(atPath: real.appendingPathComponent("clock.json").path, withDestinationPath: "../shared/clock.json")
    check("M フォルダ自身がリンクで、その中が相対リンク（../shared/clock.json）：OS が指す先（本物のフォルダの隣）に書かれ、リンクの隣に新しいフォルダを作らない",
          ClockStore.write(s2, to: lib.appendingPathComponent("deskpet/clock.json")) && ClockStore.read(shared.appendingPathComponent("clock.json")).slots == s2
          && !fm.fileExists(atPath: lib.appendingPathComponent("shared").path), "shared=\(names(shared)) lib=\(names(lib))")
    // (4) 行き先がフォルダ：何もしない（フォルダごとの複製・.bak・退避を作らない）
    let d4 = mk("dir"), tgt = mk("dir/target")
    try! Data("x".utf8).write(to: tgt.appendingPathComponent("inner.txt"))
    try! fm.createSymbolicLink(atPath: d4.appendingPathComponent("clock.json").path, withDestinationPath: "target")
    check("M clock.json がフォルダへのリンクのとき、保存は false で、何も増えない（.bak も退避も、フォルダごとの複製も作らない）",
          !ClockStore.write(s2, to: d4.appendingPathComponent("clock.json")) && names(d4) == ["clock.json", "target"] && names(tgt) == ["inner.txt"], "\(names(d4)) \(names(tgt))")
    // (5) リンクでない、素のフォルダ（clock.json という名前のフォルダ）：何もしない。すでにある .bak（直前の版）は、断ったあとも消えない
    let d5 = mk("plaindir"), plain = mk("plaindir/clock.json")
    try! Data("y".utf8).write(to: plain.appendingPathComponent("inner.txt"))
    try! Data("古い版".utf8).write(to: d5.appendingPathComponent("clock.json.bak"))
    check("M clock.json という名前のフォルダ（リンクでない）のとき、保存は false で、何も増えない（フォルダごとの複製も .bak も作らない）。すでにある .bak は消えない",
          !ClockStore.write(s2, to: d5.appendingPathComponent("clock.json")) && names(d5) == ["clock.json", "clock.json.bak"] && names(plain) == ["inner.txt"]
          && (try? Data(contentsOf: d5.appendingPathComponent("clock.json.bak"))) == Data("古い版".utf8), "\(names(d5)) \(names(plain))")
    // (6) リンクの段数：8 段までは本物に書く／9 段以上と輪は、何もせず false（リンクを壊さない）
    func chain(_ n: Int, _ dir: String) -> (head: URL, real: URL, links: [URL]) {
        let d = mk(dir), real = d.appendingPathComponent("real.json")
        try! ClockLogic.encode(sample).write(to: real)
        var links: [URL] = []
        for i in 1...n { links.append(d.appendingPathComponent("l\(i).json")) }
        for (i, l) in links.enumerated() { try! fm.createSymbolicLink(atPath: l.path, withDestinationPath: i + 1 < links.count ? links[i + 1].lastPathComponent : real.lastPathComponent) }
        return (links[0], real, links)
    }
    let c8 = chain(8, "hop8")
    check("M リンク 8 段（l1 → … → l8 → real）：ちょうど 8 段は、本物（real.json）に書かれ、リンクは全部残る", ClockStore.write(s2, to: c8.head) && ClockStore.read(c8.real).slots == s2 && c8.links.allSatisfy { linkDest($0) != nil })
    let c9 = chain(9, "hop9"), before9 = try! Data(contentsOf: c9.real)
    let bak9 = c9.links[8].appendingPathExtension("bak")                      // 断る場所（9 本目）に、すでにある直前の版
    try! Data("古い版 9".utf8).write(to: bak9)
    check("M リンク 9 段：何もせず false。本物は変わらず、9 本ともリンクのまま（リンクがふつうのファイルに置き換わらない）、.bak も増えず、すでにある .bak は消えない",
          !ClockStore.write(s2, to: c9.head) && (try! Data(contentsOf: c9.real)) == before9 && c9.links.allSatisfy { linkDest($0) != nil } && names(c9.real.deletingLastPathComponent()).count == 11
          && (try? Data(contentsOf: bak9)) == Data("古い版 9".utf8), "\(names(c9.real.deletingLastPathComponent()))")
    // R4-01：同じ URL の値を使い回しても、「ふつうのファイルか」は呼ぶたびに調べる（URL の値の resourceValues は、答えを使い回す）
    let swap = mk("swap"), swapFile = swap.appendingPathComponent("x.json")
    try! Data("a".utf8).write(to: swapFile)
    let beforeSwap = ClockStore.isRegularFile(swapFile)
    try! fm.removeItem(at: swapFile); try! fm.createDirectory(at: swapFile, withIntermediateDirectories: true)
    check("M ふつうのファイルか：同じ URL の値でも、ファイルがフォルダに入れ替わったら、次の問い合わせで false（前の答えを使い回さない）", beforeSwap && !ClockStore.isRegularFile(swapFile))
    // I-3：大きすぎる（256,000 バイト超）ファイルを保存で直したあと、同じ URL の値で読み戻せる（古い大きさを使い回さない）
    let bigDir = mk("big"), bigFile = bigDir.appendingPathComponent("clock.json")
    try! Data(repeating: 0x20, count: 300_000).write(to: bigFile)
    check("M ファイルの大きさ：300,000 バイトのファイルは 300000。無い場所は nil（呼ぶたびに調べる）", ClockStore.fileSize(bigFile) == 300_000 && ClockStore.fileSize(bigDir.appendingPathComponent("無い.json")) == nil)
    let bigBefore = ClockStore.read(bigFile).unreadable
    let bigWrote = ClockStore.write(s2, to: bigFile)
    let bigAfter = ClockStore.read(bigFile)
    check("M 大きすぎるファイル：読めない（unreadable）→ 保存で直す → 同じ URL の値で読み戻せて、内容が合う（古い大きさを使い回さない）。元の大きなファイルは別名で残る",
          bigBefore && bigWrote && !bigAfter.unreadable && bigAfter.slots == s2 && names(bigDir).contains { $0.hasPrefix("clock.broken-") }, "\(bigBefore) \(bigWrote) \(bigAfter.unreadable) \(names(bigDir))")
    let lp = mk("loop")
    try! fm.createSymbolicLink(atPath: lp.appendingPathComponent("a.json").path, withDestinationPath: "b.json")
    try! fm.createSymbolicLink(atPath: lp.appendingPathComponent("b.json").path, withDestinationPath: "a.json")
    check("M リンクが輪（a → b → a）：何もせず false。2 本ともリンクのまま・何も増えない", !ClockStore.write(s2, to: lp.appendingPathComponent("a.json")) && linkDest(lp.appendingPathComponent("a.json")) == "b.json" && linkDest(lp.appendingPathComponent("b.json")) == "a.json" && names(lp) == ["a.json", "b.json"], "\(names(lp))")
    check("M ふつうの保存（まだ何も無い・ふつうのファイルがある）は、これまでどおり成功する", {
        let d = mk("normal"), f = d.appendingPathComponent("clock.json")
        let first = ClockStore.write(s2, to: f), second = ClockStore.write(sample, to: f)
        return first && second && ClockStore.read(f).slots == sample && fm.fileExists(atPath: f.appendingPathExtension("bak").path) }())
}

// ---- P：コマンドの許可の記録をクロック用に分ける（S-15）／壊れた一覧のお知らせ（S-13） ----
do {
    check("P 許可の記録の名前：クロックの記録は clockApproved で、「よく使うもの」の launcherApproved とは別", ClockLogic.approvedKey == "clockApproved" && ClockLogic.approvedKey != "launcherApproved")
    let e = LauncherEntry(name: "印をつける", kind: "script", target: "echo ran")
    let menuMsg = LauncherLogic.approvalMessage(e), clockMsg = LauncherLogic.approvalMessage(e, fromClock: true)
    check("P 確認の本文：「よく使うもの」（既定）は、これまでの文のまま（次から確認しない・ほかのファイルの中身は確かめない）",
          menuMsg == LauncherLogic.approvalMessage(e, fromClock: false)
          && menuMsg.contains("「実行する」を押すと、名前も内容も変えないかぎり、次から確認しません。内容が呼ぶほかのファイルの中身は、確かめません。")
          && !menuMsg.contains("クロックアクション"))
    check("P 確認の本文：クロックから出すときは、クロックでだけ次から確認しないこと、「よく使うもの」のメニューからはまた確認することを言う",
          clockMsg.contains("クロックアクションでは、次から確認しません") && clockMsg.contains("「よく使うもの」のメニューからは、また確認します")
          && clockMsg.contains("内容が呼ぶほかのファイルの中身は、確かめません") && clockMsg.contains("「印をつける」を実行します"))
    check("P 確認の本文：クロックでも、名前・文字数・行数・全文が下の欄にあることは変わらない", clockMsg.contains("下の欄が、実行する内容の全文です") && clockMsg.contains("8 文字") && clockMsg.contains("1 行"))
    check("P 確認の本文：「あなた」を使わない", !menuMsg.contains("あなた") && !clockMsg.contains("あなた"))
    // （記録が別々の場所に残ること自体は、本物の設定の記録を読む確認用アプリの試験 tools/live_clock_body.swift で確かめる）

    // お知らせの間隔（10 分）
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    check("P お知らせの間隔：10 分（600 秒）ちょうどは、まだ（超えてから）。601 秒で出す", !ClockLogic.noticeDue(last: t0, now: t0.addingTimeInterval(600)) && ClockLogic.noticeDue(last: t0, now: t0.addingTimeInterval(601)))
    check("P お知らせの間隔：直後・数分後は出さない／まだ一度も出していない（distantPast）なら出す", !ClockLogic.noticeDue(last: t0, now: t0) && !ClockLogic.noticeDue(last: t0, now: t0.addingTimeInterval(120)) && ClockLogic.noticeDue(last: .distantPast, now: t0))
    check("P お知らせの間隔：時計を戻されて、前の時刻が先の時刻になっていても、出せなくならない", ClockLogic.noticeDue(last: t0.addingTimeInterval(3600), now: t0))
    // 壊れた一覧のお知らせの文
    check("P 壊れた一覧：何も問題が無ければ、お知らせは無い", ClockLogic.brokenNotice(ClockLogic.Loaded()) == nil)
    var bad = ClockLogic.Loaded(); bad.unreadable = true
    let m1 = ClockLogic.brokenNotice(bad) ?? ""
    check("P 壊れた一覧：ファイル全体が読めないとき、そう言い、設定で確かめられることを添える", m1.contains("読めませんでした") && m1.contains("設定の「クロックアクション」") && m1.hasPrefix("クロックアクション："), m1)
    bad = ClockLogic.Loaded(); bad.invalid = 2
    let m2 = ClockLogic.brokenNotice(bad) ?? ""
    check("P 壊れた一覧：読めなかった項目の件数を言う（2 件）", m2.contains("読めなかった項目が 2 件") && m2.contains("設定の「クロックアクション」"), m2)
    bad = ClockLogic.Loaded(); bad.unknown = 1
    let m3 = ClockLogic.brokenNotice(bad) ?? ""
    check("P 壊れた一覧：知らない方向の名前の件数を言う（1 件）", m3.contains("知らない方向の名前が 1 件"), m3)
    bad = ClockLogic.Loaded(); bad.invalid = 1; bad.unknown = 3
    let m4 = ClockLogic.brokenNotice(bad) ?? ""
    check("P 壊れた一覧：両方あれば、両方の件数を言い、文は「クロックアクション：…。…。設定の…」の形（区切りは「。」）",
          m4 == "クロックアクション：読めなかった項目が 1 件あります。知らない方向の名前が 3 件あります。設定の「クロックアクション」で確かめられます。", m4)
    // 吹き出しを出せるか：邪魔しないモード中と、ほかの知らせが上書き禁止で出ている間は、出せない（出せないのに枠を使わないため）
    check("P お知らせを出せる：どちらでもないときだけ出せる", ClockLogic.canNotice(quiet: false, locked: false))
    check("P お知らせを出せない：邪魔しないモード中", !ClockLogic.canNotice(quiet: true, locked: false))
    check("P お知らせを出せない：ほかの知らせが上書き禁止で出ている間", !ClockLogic.canNotice(quiet: false, locked: true))
    check("P お知らせを出せない：両方のとき", !ClockLogic.canNotice(quiet: true, locked: true))
    check("P 壊れた一覧：長すぎない（吹き出しに収まる 100 文字以内）・「あなた」を使わない", [m1, m2, m3, m4].allSatisfy { $0.count <= 100 && !$0.contains("あなた") }, "\([m1, m2, m3, m4].map { $0.count })")
    var ok1 = ClockLogic.Loaded(); ok1.slots[0] = LauncherEntry(name: "コピー", kind: "key", target: "cmd+c")
    check("P 壊れた一覧：読めた項目があるだけなら、お知らせは無い", ClockLogic.brokenNotice(ok1) == nil)
}

// ---- Q：Deskpet 内蔵アクション（kind: deskpet）と前面アプリ別プロファイル（apps） ----
do {
    let expectedIDs = [
        "chat", "keep-clipboard", "keep-paste", "pomodoro", "memo", "hide",
        "ai-clipboard", "ai-polish", "ai-translate", "ocr-clipboard", "pocket", "settings",
        "meltype-quick-add", "meltype-dict", "meltype-judge", "meltype-reconvert",
        "meltype-toggle-live", "meltype-toggle-zenzai", "meltype-level-cycle",
        "meltype-learn-en", "meltype-learn-jp", "meltype-domains",
    ]
    check("Q 内蔵アクション：許可された 7 種類の ID がすべて揃い、名前は 12 文字以内・説明もある",
          ClockLogic.deskpetActionIDs == expectedIDs
          && ClockLogic.deskpetActions.allSatisfy { !$0.name.isEmpty && $0.name.count <= ClockLogic.nameLimit && !$0.detail.isEmpty })
    check("Q 内蔵アクション：7 種類すべて entry と check を通る（前後の空白は整える）",
          expectedIDs.allSatisfy { id in
              let r = chk("操作", "deskpet", " \(id) ")
              let e = ClockLogic.entry(from: ["name": "操作", "kind": "deskpet", "target": id])
              return r.entry == LauncherEntry(name: "操作", kind: "deskpet", target: id) && r.problem == nil && e == r.entry
          })
    check("Q 内蔵アクション：未知の target・空・大文字違いは entry / check で安全に弾く",
          ["", "   ", "unknown", "Chat", "reboot", "keep"].allSatisfy { bad in
              ClockLogic.entry(from: ["name": "操作", "kind": "deskpet", "target": bad]) == nil
              && chk("操作", "deskpet", bad).entry == nil
              && chk("操作", "deskpet", bad).problem?.contains("Deskpet") == true
          })
    let deskpetJSON: [String: Any] = [
        "up": ["name": "AIと話す", "kind": "deskpet", "target": "chat"],
        "right": ["name": "壊れ", "kind": "deskpet", "target": "not-exist"],
        "down": ["name": "隠れる", "kind": "deskpet", "target": "hide"],
    ]
    let dl = ClockLogic.load(try! JSONSerialization.data(withJSONObject: deskpetJSON))
    check("Q 内蔵アクション：load で有効なものは読み、未知の target は invalid として飛ばす",
          dl.slots[0] == LauncherEntry(name: "AIと話す", kind: "deskpet", target: "chat")
          && dl.slots[2] == nil
          && dl.slots[4] == LauncherEntry(name: "隠れる", kind: "deskpet", target: "hide")
          && dl.invalid == 1 && dl.unknown == 0 && !dl.unreadable)

    // 前面アプリ別プロファイル（apps）
    let safariUp = LauncherEntry(name: "新しいタブ", kind: "key", target: "cmd+t")
    let safariRight = LauncherEntry(name: "AIに送る", kind: "deskpet", target: "ai-clipboard")
    let prUp = LauncherEntry(name: "カット", kind: "key", target: "cmd+k")
    let baseUp = LauncherEntry(name: "コピー", kind: "key", target: "cmd+c")
    let baseDown = LauncherEntry(name: "貼り付け", kind: "key", target: "cmd+v")
    let profileJSON: [String: Any] = [
        "up": ["name": baseUp.name, "kind": baseUp.kind, "target": baseUp.target],
        "down": ["name": baseDown.name, "kind": baseDown.kind, "target": baseDown.target],
        "apps": [
            "com.apple.Safari": [
                "up": ["name": safariUp.name, "kind": safariUp.kind, "target": safariUp.target],
                "right": ["name": safariRight.name, "kind": safariRight.kind, "target": safariRight.target],
            ],
            "com.adobe.PremierePro.24": [
                "up": ["name": prUp.name, "kind": prUp.kind, "target": prUp.target],
            ],
        ],
    ]
    let pl = ClockLogic.load(try! JSONSerialization.data(withJSONObject: profileJSON))
    check("Q アプリ別プロファイル：apps キーは unknown に数えず、共通スロットとアプリ別スロットを両方読む",
          pl.slots[0] == baseUp && pl.slots[4] == baseDown
          && pl.appSlots["com.apple.Safari"]?[0] == safariUp
          && pl.appSlots["com.apple.Safari"]?[2] == safariRight
          && pl.appSlots["com.adobe.PremierePro.24"]?[0] == prUp
          && pl.invalid == 0 && pl.unknown == 0 && !pl.unreadable)

    let resolvedNil = ClockLogic.resolveSlots(base: pl.slots, appSlots: pl.appSlots, bundleID: nil)
    let resolvedOther = ClockLogic.resolveSlots(base: pl.slots, appSlots: pl.appSlots, bundleID: "com.apple.Finder")
    let resolvedSafari = ClockLogic.resolveSlots(base: pl.slots, appSlots: pl.appSlots, bundleID: "com.apple.Safari")
    let resolvedPr = ClockLogic.resolveSlots(base: pl.slots, appSlots: pl.appSlots, bundleID: "com.adobe.PremierePro.24")
    check("Q resolveSlots：bundleID が nil または未登録なら共通スロットをそのまま返す",
          resolvedNil == pl.slots && resolvedOther == pl.slots)
    check("Q resolveSlots：Safari では上・右だけ上書きし、下は共通スロットを継承・未設定方向は nil",
          resolvedSafari[0] == safariUp && resolvedSafari[2] == safariRight && resolvedSafari[4] == baseDown && resolvedSafari[6] == nil)
    check("Q resolveSlots：Premiere では上だけ上書きし、下は共通スロットを継承・右は nil",
          resolvedPr[0] == prUp && resolvedPr[2] == nil && resolvedPr[4] == baseDown)

    // apps 内の不正なエントリ・未知の方向・非辞書
    let badAppsJSON: [String: Any] = [
        "up": ["name": "コピー", "kind": "key", "target": "cmd+c"],
        "apps": [
            "com.apple.Safari": [
                "up": ["name": "壊れ", "kind": "deskpet", "target": "nope"],
                "bogusDir": ["name": "変", "kind": "key", "target": "cmd+v"],
                "down": ["name": "メモ", "kind": "deskpet", "target": "memo"],
            ],
            "": ["up": ["name": "空ID", "kind": "key", "target": "cmd+c"]],
        ],
    ]
    let bl = ClockLogic.load(try! JSONSerialization.data(withJSONObject: badAppsJSON))
    check("Q アプリ別プロファイル：apps 内の不正・未知の方向・空 bundleID を飛ばして数え、有効な項目は残す",
          bl.appSlots["com.apple.Safari"]?[4] == LauncherEntry(name: "メモ", kind: "deskpet", target: "memo")
          && bl.appSlots["com.apple.Safari"]?[0] == nil
          && bl.invalid == 2 && bl.unknown == 1 && !bl.unreadable)
    let nonDictApps = ClockLogic.load(try! JSONSerialization.data(withJSONObject: ["apps": ["not", "a", "dict"]]))
    check("Q アプリ別プロファイル：apps が辞書でないときは invalid に数えて落ちない",
          nonDictApps.appSlots.isEmpty && nonDictApps.invalid == 1 && !nonDictApps.unreadable)

    // encode & ClockStore.write が apps を壊さず保持する
    let encodedNoApps = ClockLogic.encode(pl.slots)
    check("Q encode：appSlots が空なら apps キーを書かない（後方互換）",
          !String(decoding: encodedNoApps, as: UTF8.self).contains("\"apps\""))
    let encodedWithApps = ClockLogic.encode(pl.slots, appSlots: pl.appSlots)
    let roundTripped = ClockLogic.load(encodedWithApps)
    check("Q encode：appSlots 付きで書き出して読み戻すと一致する",
          roundTripped.slots == pl.slots && roundTripped.appSlots == pl.appSlots && roundTripped.invalid == 0 && roundTripped.unknown == 0)

    let pd = tmp.appendingPathComponent("profiles")
    try? FileManager.default.createDirectory(at: pd, withIntermediateDirectories: true)
    let pf = pd.appendingPathComponent("clock.json")
    let wroteInitial = ClockStore.write(pl.slots, appSlots: pl.appSlots, to: pf)
    var updatedBase = pl.slots
    updatedBase[6] = LauncherEntry(name: "ポモドーロ", kind: "deskpet", target: "pomodoro")
    let wroteBaseOnly = ClockStore.write(updatedBase, to: pf)
    let afterSave = ClockStore.read(pf)
    check("Q ClockStore.write：共通 8 方向だけを上書き保存しても既存の apps セクションが消えずに保持される",
          wroteInitial && wroteBaseOnly
          && afterSave.slots == updatedBase
          && afterSave.appSlots == pl.appSlots)
}

// ---- R：トラックパッド 2 本指移動（ClockTrackpad） ----
do {
    let dRightNat = ClockTrackpad.fingerDelta(deltaX: 10, deltaY: 0, inverted: true)
    let dUpNat = ClockTrackpad.fingerDelta(deltaX: 0, deltaY: -10, inverted: true)
    check("R トラックパッド（ナチュラル ON）：右・上の指移動が +x・+y になる",
          dRightNat.dx > 0 && dRightNat.dy == 0 && dUpNat.dx == 0 && dUpNat.dy > 0)
    let dRightStd = ClockTrackpad.fingerDelta(deltaX: -10, deltaY: 0, inverted: false)
    let dUpStd = ClockTrackpad.fingerDelta(deltaX: 0, deltaY: 10, inverted: false)
    check("R トラックパッド（ナチュラル OFF）：右・上の指移動が +x・+y になる",
          dRightStd.dx > 0 && dRightStd.dy == 0 && dUpStd.dx == 0 && dUpStd.dy > 0)
    let dNan = ClockTrackpad.fingerDelta(deltaX: .nan, deltaY: .infinity, inverted: true)
    check("R トラックパッド：NaN / 無限大はゼロになる", dNan == .zero)
    let big = ClockTrackpad.accumulate(CGVector(dx: 100, dy: 0), add: CGVector(dx: 500, dy: 0))
    check("R トラックパッド：累積は maxRadius 以内に収まる",
          abs(hypot(big.dx, big.dy) - ClockTrackpad.maxRadius) < 0.01 && big.dx > 0)
    var g = ClockGesture()
    let origin = CGPoint(x: 300, y: 300)
    g.down(origin)
    var off = CGVector.zero
    off = ClockTrackpad.accumulate(off, add: ClockTrackpad.fingerDelta(deltaX: 0, deltaY: -30, inverted: true))
    let o1 = g.move(CGPoint(x: origin.x + off.dx, y: origin.y + off.dy))
    let o2 = g.up(CGPoint(x: origin.x + off.dx, y: origin.y + off.dy))
    check("R トラックパッド：2 本指で上へ動かして離すと、ダイヤルが出て上（0）が実行される",
          o1 == .showDial && o2 == .fire(0))
    let dFlipY = ClockTrackpad.fingerDelta(deltaX: 10, deltaY: -10, inverted: true, invertY: true)
    check("R トラックパッド（上下反転 ON）：左右（dx）はそのまま・上下（dy）だけ逆になる",
          dFlipY.dx > 0 && dFlipY.dy < 0)
}

print("ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
