#!/bin/bash
# Launch a uniquely identified test copy; no installation, login item, hooks or network.
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/deskpet-check.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
cp work/sheet.webp assets/lines.json "$B/Resources/"
python3 - "$T" <<'PY'
from pathlib import Path
import sys
s=Path('Sources/main.swift').read_text()
start=s.index('        signals.start();');end=s.index('\n    }',start)
s=s[:start]+'''        signals.start()
        defaults.set(true, forKey:"deskpetWelcomed")
        // 案 13 の確認用：今日の記録に打鍵 12,345 回を先に入れる（stats は最初に触ったときに defaults から読む）
        let todayKey = StatsText.dayKey(Date())
        defaults.set(try! JSONEncoder().encode([StatsDay(date: todayKey, pomodoro: 1, task: 0, auto: 0, workSec: 600, keys: 12345)]), forKey: "stats")
        startDesktop(); refreshAppearance()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            func walk(_ m: NSMenu) -> [NSMenuItem] { m.items.flatMap { [$0] + ($0.submenu.map(walk) ?? []) } }
            func titles() -> [String] { walk(makeMenu()).map { $0.title } }
            func wait(_ cond: @escaping () -> Bool, _ secs: Double, _ then: @escaping (Bool) -> Void) {
                let end = Date().addingTimeInterval(secs)
                func poll() { if cond() { then(true) } else if Date() > end { then(false) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() } } }
                poll()
            }
            func spoken() -> [String] { walk(makeMenu()).compactMap { $0.toolTip } }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")

            // ===== 案 13 打った回数 =====
            let c0 = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
            print("13 keyDown カウンタ =", c0, "（数字が出ることだけの確認。許可なしで読める証明にはならない）")
            require(stats.keyCountOn, "13 keyCount は既定オン")
            stats.reload()          // 右クリックの用意で stats が先に作られているので、書いた記録を読み直す
            require(stats.keysToday == 12345, "13 先に入れた今日の打鍵 12345 を読めた")
            stats.start()                                   // 本物のカウンタで基準を読む（確認用アプリは打たないので差は 0）
            // 読み取りを差し替えて、数える経路（読む→差→今日に足す）と「たくさん打っている」側を実際に通す
            var fake: UInt32 = 1000
            stats.keyCounter = KeyCounter(source: { fake })
            let k0 = stats.keysToday
            stats.tick()
            require(stats.keysToday == k0 && !stats.typingBusy, "13 最初の tick は基準を覚えるだけ（足さない）")
            fake += 100; stats.tick()
            require(stats.keysToday == k0 + 100, "13 tick で差（+100）が今日に足される（\(stats.keysToday)）")
            require(!stats.typingBusy, "13 1 分 100 回では静かにしない")
            fake += 300; stats.tick()
            require(stats.keysToday == k0 + 400 && stats.typingBusy, "13 1 分 300 回：今日に足され、ひとりごとを見送る側（typingBusy）になる")
            fake = 5; stats.tick()
            require(stats.keysToday == k0 + 400, "13 カウンタが 0 に戻った（負の差）ときは足さない")
            fake = 5 + 30_000; stats.tick()
            require(stats.keysToday == k0 + 400, "13 1 分 2 万回を超える差は異常として捨てる")
            fake += 10; stats.tick()
            require(stats.keysToday == k0 + 410 && !stats.typingBusy, "13 異常のあとも続けて数え、静かにするのをやめる")
            fake += 200
            require(stats.typingBusy, "13 前回の測りから 200 回進んだだけでも（途中経過）静かにする")
            fake -= 200; stats.tick()
            require(stats.menuLine?.contains("キーを打った回数 \(KeyCountLogic.amount(stats.keysToday))") == true, "13 メニューの行に「キーを打った回数」")
            require(titles().contains { $0.hasPrefix("今日：") && $0.contains("キーを打った回数 1.2 万回") }, "13 右クリックの「作業と今日の記録」に「キーを打った回数 1.2 万回」")
            fake += 400; stats.tick()
            defaults.set(false, forKey: "keyCount")
            let kOff = stats.keysToday
            require(stats.menuLine?.contains("キーを打った回数") == false && !stats.typingBusy, "13 keyCount オフなら出さず静かにもしない")
            fake += 400; stats.tick()
            require(stats.keysToday == kOff, "13 keyCount オフのあいだは数えない")
            defaults.set(true, forKey: "keyCount"); fake += 5000; stats.tick()
            require(stats.keysToday == kOff, "13 オンに戻した最初の tick は、オフのあいだの分を足さない")
            fake += 400; defaults.set(false, forKey: "typingQuiet")
            require(!stats.typingBusy, "13 typingQuiet オフなら見送らない")
            defaults.set(true, forKey: "typingQuiet")

            // ===== 案 28 なかよし度 =====
            var d = BondStore.load(defaults)
            require(d.first == todayKey && d.checkin == todayKey && d.points == 1, "28 起動で最初の日と「その日はじめて +1」")
            // 実際の経路で段階が上がる：なでる関数 → 反応の吹き出しが先、それが消えてから「もっと仲良く…」（ほかの吹き出しに上書きされない）
            let upText = "もっとなかよくなれた気がします。"
            d.points = 29; BondStore.save(d, defaults)
            companion.stroke()
            require(BondStore.load(defaults).points == 30, "28 なでる関数でポイントが増える（29 → 30）")
            require(!bubble.bubble.full.isEmpty && bubble.bubble.full != upText, "28 なでた直後は、なでた反応の吹き出しが出る（段階アップが上書きしない）")
            // ここから先は、待ってから続ける（入れ子の RunLoop では main キューの asyncAfter が動かないので、待ちはタイマーの連鎖で）
            let reactedAt = Date()
            wait({ bubble.bubble.full == upText }, 14) { [self] shownUp in
            require(shownUp && Date().timeIntervalSince(reactedAt) >= 4.8, "28 なでた反応の吹き出し（5 秒）を出し切ってから、段階アップの文が出る（途中で割り込まない）")
            require(shownUp, "28 反応の吹き出しが消えたあとで「もっとなかよくなれた気がします。」が見える（実際の経路）")
            require(scene.motion == .jumping || mo.eco || mo.reduced, "28 そのとき跳ねる（省エネ・視差効果を減らす設定のときは跳ねない）")
            require(spoken().contains(upText), "28 段階アップの文は受信箱にも残る")
            let p0 = 29
            for _ in 0..<40 { bond.add(.stroke) }
            d = BondStore.load(defaults)
            require(d.stroke == 20 && d.points == p0 + 20, "28 なでるは 1 日 20 点で止まる（\(d.points)）")
            for _ in 0..<20 { bond.add(.chat) }
            d = BondStore.load(defaults)
            require(d.chat == 20 && d.points == p0 + 40, "28 会話は 1 日 20 点で止まる（\(d.points)）")
            stats.note(.pomodoroDone)
            require(BondStore.load(defaults).points == p0 + 43, "28 ポモドーロをやり切ると +3")
            require(titles().contains("なかよし ★★☆☆☆・いっしょに 1 日目"), "28 メニューに「なかよし ★★☆☆☆・いっしょに 1 日目」")
            func firstDay(_ ago: Int) { var e = BondStore.load(defaults); e.first = BondLogic.dayKey(Calendar.current.date(byAdding: .day, value: -ago, to: Date())!); BondStore.save(e, defaults) }
            firstDay(6)
            require(bond.celebrate(), "28 7 日目に記念日を言う")
            require(spoken().contains("いっしょに 7 日目です。いつもありがとうございます。"), "28 記念日の文")
            require(!bond.celebrate(), "28 同じ記念日は 2 回言わない")
            firstDay(29)
            hidePet(minutes: 5)
            require(!bond.celebrate() && !BondStore.load(defaults).said.contains("d30"), "28 隠れている間は言わない・言った印も付けない")
            revealPet()
            require(bond.celebrate() && BondStore.load(defaults).said.contains("d30"), "28 戻ったら（その日のうちに）言う")
            firstDay(99)
            for hold in ["quiet", "asleep", "chat"] {              // 邪魔しないモード中・眠っている・会話中（実際には立てにくいので、確認用の口で立てる）
                bond.forcedHolds = [hold]
                require(!bond.celebrate() && !BondStore.load(defaults).said.contains("d100"), "28 \(hold) のあいだは記念日を言わない・印も付けない")
            }
            bond.forcedHolds = []
            mo.sharing = true
            require(!bond.celebrate() && !BondStore.load(defaults).said.contains("d100"), "28 画面共有中は言わない")
            mo.sharing = false
            require(bond.celebrate() && spoken().contains("いっしょに 100 日目です。いつもありがとうございます。"), "28 共有が終わったら 100 日目を言う")
            let cal = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            require(BondStore.setBirthday(defaults, month: cal.month!, day: cal.day!) && BondStore.birthday(defaults)?.month == cal.month, "28 誕生日を保存（設定画面と同じ口）")
            for hold in ["quiet", "asleep", "chat"] {
                bond.forcedHolds = [hold]
                require(!bond.celebrate() && !BondStore.load(defaults).said.contains("b\(cal.year!)"), "28 \(hold) のあいだは誕生日も言わない")
            }
            bond.forcedHolds = []
            mo.sharing = true
            require(!bond.celebrate(), "28 誕生日も画面共有中は言わない")
            mo.sharing = false
            require(bond.celebrate() && spoken().contains("お誕生日おめでとうございます。"), "28 誕生日に 1 回お祝い")
            require(!bond.celebrate(), "28 誕生日は同じ年に 2 回言わない")
            require(!BondStore.setBirthday(defaults, month: 2, day: 30) && BondStore.birthday(defaults)?.month == cal.month, "28 ありえない誕生日は保存しない")
            require(BondStore.setBirthday(defaults, month: 0, day: 0) && BondStore.birthday(defaults) == nil, "28 誕生日を空にできる")
            // 設定画面の誕生日カードの手元の状態（月だけ・実在しない日）
            let draft = BondBirthdayDraft()
            draft.month = 5; draft.apply(defaults)
            require(draft.note.isEmpty && BondStore.birthday(defaults) == nil, "28 月だけ選んだ途中は何も言わず保存もしない")
            draft.day = 6; draft.apply(defaults)
            require(draft.note.isEmpty && BondStore.birthday(defaults)?.month == 5 && BondStore.birthday(defaults)?.day == 6, "28 月と日がそろったら保存")
            draft.month = 2; draft.day = 30; draft.apply(defaults)
            require(draft.note == "その日付はありません。" && draft.month == 5 && draft.day == 6 && BondStore.birthday(defaults)?.month == 5, "28 2/30 は保存せず、画面を保存済みの 5/6 に戻す")
            draft.month = 0; draft.day = 0; draft.apply(defaults)
            require(BondStore.birthday(defaults) == nil, "28 両方 — にすると空にする")
            require(BondBirthdayCard.footer(quietOn: true).contains("Zoom の画面共有中・全画面・集中モード中・通話中は言わず")
                && !BondBirthdayCard.footer(quietOn: true).contains("言うことがあります")
                && BondBirthdayCard.footer(quietOn: false).contains("画面共有中でも言うことがあります"), "28 カードの説明は実際の範囲（邪魔しないモードがオフなら、言うことがあると書く）")
            var e = BondStore.load(defaults); e.points = 300; BondStore.save(e, defaults)
            var mumbled = false
            for _ in 0..<400 where bond.murmur() { mumbled = true; break }
            require(mumbled, "28 段階 3 ではひとりごとになかよしの台詞が混ざる")
            bond.forcedHolds = ["quiet"]
            require((0..<300).allSatisfy { _ in !bond.murmur() }, "28 邪魔しないモード中はひとりごとに混ざらない")
            bond.forcedHolds = []
            e.points = 0; BondStore.save(e, defaults)
            require((0..<200).allSatisfy { _ in !bond.murmur() }, "28 段階 0 では混ざらない")
            let before = defaults.data(forKey: "bond")
            defaults.set(Data("こわれた".utf8), forKey: "bond")
            let rec = BondStore.load(defaults)
            require(rec.points == 0 && defaults.data(forKey: "bond.broken") == Data("こわれた".utf8), "28 壊れた JSON は初期値で始め、生データを bond.broken へ退避")
            defaults.set(Data("にかいめ".utf8), forKey: "bond"); _ = BondStore.load(defaults)
            require(defaults.data(forKey: "bond.broken") == Data("こわれた".utf8), "28 2 回目に壊れても、1 回目の退避は上書きしない")
            defaults.removeObject(forKey: "bond.broken")
            defaults.set(["a": 1], forKey: "bond")
            require(BondStore.load(defaults).points == 0 && (defaults.dictionary(forKey: "bond.broken")?["a"] as? Int) == 1, "28 Data でも文字列でもない型（辞書）で入っていても退避して初期化")
            defaults.removeObject(forKey: "bond.broken")
            defaults.set(before, forKey: "bond")

            // ===== 案 11 Hermes の合図が受け取り側で今までどおり動く（送る側の CLI 本体は tools/test_hermes_hook.sh で確かめる）=====
            signals.inject("work", session: "hermes:default:live")
            require(signals.hasWork, "11 Hermes の作業中が届いて、作業の絵になる")
            signals.inject("done", text: "Hermes の作業が終わりました。おつかれさまです。", session: "hermes:default:live")
            require(!signals.hasWork && spoken().contains("Hermes の作業が終わりました。おつかれさまです。"), "11 完了で作業中が解け、知らせが出る")
            signals.inject("work", session: "hermes:default:live2"); signals.inject("idle", session: "hermes:default:live2")
            require(!signals.hasWork, "11 解除で作業中が消える")

            // ===== 画面（設定のカード）を画像に =====
            let model = studio.model
            let host = NSHostingView(rootView:StudioView(m:model))
            host.frame = NSRect(x:0,y:0,width:780,height:760)
            let w = NSWindow(contentRect:host.frame,styleMask:.borderless,backing:.buffered,defer:false)
            w.contentView = host
            for page in [StudioPage.character, .watch] {
                model.page = page
                RunLoop.current.run(until:Date().addingTimeInterval(0.15))
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { exit(2) }
                host.cacheDisplay(in:host.bounds,to:rep)
                guard let data = rep.representation(using:.png,properties:[:]), data.count > 10000 else { exit(3) }
                try! data.write(to:URL(fileURLWithPath:"build/live-bond-"+page.rawValue+".png"))
                print("OK image build/live-bond-"+page.rawValue+".png", data.count)
            }
            print("OK live-bond"); exit(0)
            }
        }''' +s[end:]
Path(sys.argv[1],'main.swift').write_text('import SwiftUI\n'+s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="$T/cache" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$T/Probe.app"
"$B/MacOS/deskpet"
