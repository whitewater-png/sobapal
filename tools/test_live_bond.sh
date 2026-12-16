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
            func spoken() -> [String] { walk(makeMenu()).compactMap { $0.toolTip } }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")

            // ===== 案 13 打った回数 =====
            let c0 = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
            print("13 keyDown カウンタ =", c0, "（数字が出ることだけの確認。許可なしで読める証明にはならない）")
            require(stats.keyCountOn, "13 keyCount は既定オン")
            stats.reload()          // 右クリックの用意で stats が先に作られているので、書いた記録を読み直す
            require(stats.keysToday == 12345, "13 先に入れた今日の打鍵 12345 を読めた")
            stats.start(); stats.tick()
            require(stats.keysToday >= 12345 && stats.keysToday < 12345 + 20_001, "13 tick で差を足せる（\(stats.keysToday)）")
            require(stats.menuLine?.contains("打鍵 \(KeyCountLogic.amount(stats.keysToday))") == true, "13 メニューの行に打鍵")
            require(titles().contains { $0.hasPrefix("今日：") && $0.contains("打鍵 1.2 万回") }, "13 右クリックの「作業と今日の記録」に「打鍵 1.2 万回」")
            defaults.set(false, forKey: "keyCount")
            require(stats.menuLine?.contains("打鍵") == false && !stats.typingBusy, "13 keyCount オフなら出さず静かにもしない")
            defaults.set(true, forKey: "keyCount"); defaults.set(false, forKey: "typingQuiet")
            require(!stats.typingBusy, "13 typingQuiet オフなら見送らない")
            defaults.set(true, forKey: "typingQuiet")

            // ===== 案 28 なかよし度 =====
            var d = BondStore.load(defaults)
            require(d.first == todayKey && d.checkin == todayKey && d.points == 1, "28 起動で最初の日と「その日はじめて +1」")
            let p0 = d.points
            companion.stroke()
            require(BondStore.load(defaults).points == p0 + 1, "28 なでる関数でポイントが増える")
            for _ in 0..<40 { bond.add(.stroke) }
            d = BondStore.load(defaults)
            require(d.stroke == 20 && d.points == p0 + 20, "28 なでるは 1 日 20 点で止まる（\(d.points)）")
            for _ in 0..<20 { bond.add(.chat) }
            d = BondStore.load(defaults)
            require(d.chat == 20 && d.points == p0 + 40, "28 会話は 1 日 20 点で止まる（\(d.points)）")
            require(spoken().contains("もっと仲良くなれた気がします。"), "28 段階が上がったら「もっと仲良くなれた気がします」")
            stats.note(.pomodoroDone)
            require(BondStore.load(defaults).points == p0 + 43, "28 ポモドーロをやり切ると +3")
            require(titles().contains("なかよし ★★☆☆☆・一緒に 1 日目"), "28 メニューに「なかよし ★★☆☆☆・一緒に 1 日目」")
            func firstDay(_ ago: Int) { var e = BondStore.load(defaults); e.first = BondLogic.dayKey(Calendar.current.date(byAdding: .day, value: -ago, to: Date())!); BondStore.save(e, defaults) }
            firstDay(6)
            require(bond.celebrate(), "28 7 日目に記念日を言う")
            require(spoken().contains("一緒に 7 日目です。いつもありがとうございます。"), "28 記念日の文")
            require(!bond.celebrate(), "28 同じ記念日は 2 回言わない")
            firstDay(29)
            hidePet(minutes: 5)
            require(!bond.celebrate() && !BondStore.load(defaults).said.contains("d30"), "28 隠れている間は言わない・言った印も付けない")
            revealPet()
            require(bond.celebrate() && BondStore.load(defaults).said.contains("d30"), "28 戻ったら（その日のうちに）言う")
            firstDay(99)
            mo.sharing = true
            require(!bond.celebrate() && !BondStore.load(defaults).said.contains("d100"), "28 画面共有中は言わない")
            mo.sharing = false
            require(bond.celebrate() && spoken().contains("一緒に 100 日目です。いつもありがとうございます。"), "28 共有が終わったら 100 日目を言う")
            let cal = Calendar.current.dateComponents([.month, .day], from: Date())
            require(BondStore.setBirthday(defaults, month: cal.month!, day: cal.day!) && BondStore.birthday(defaults)?.month == cal.month, "28 誕生日を保存（設定画面と同じ口）")
            mo.sharing = true
            require(!bond.celebrate(), "28 誕生日も画面共有中は言わない")
            mo.sharing = false
            require(bond.celebrate() && spoken().contains("お誕生日おめでとうございます。"), "28 誕生日に 1 回お祝い")
            require(!bond.celebrate(), "28 誕生日は同じ年に 2 回言わない")
            require(!BondStore.setBirthday(defaults, month: 2, day: 30) && BondStore.birthday(defaults)?.month == cal.month, "28 ありえない誕生日は保存しない")
            require(BondStore.setBirthday(defaults, month: 0, day: 0) && BondStore.birthday(defaults) == nil, "28 誕生日を空にできる")
            var e = BondStore.load(defaults); e.points = 300; BondStore.save(e, defaults)
            var mumbled = false
            for _ in 0..<400 where bond.murmur() { mumbled = true; break }
            require(mumbled, "28 段階 3 ではひとりごとになかよしの台詞が混ざる")
            e.points = 0; BondStore.save(e, defaults)
            require((0..<200).allSatisfy { _ in !bond.murmur() }, "28 段階 0 では混ざらない")
            let before = defaults.data(forKey: "bond")
            defaults.set(Data("こわれた".utf8), forKey: "bond")
            let rec = BondStore.load(defaults)
            require(rec.points == 0 && defaults.data(forKey: "bond.broken") == Data("こわれた".utf8), "28 壊れた JSON は初期値で始め、生データを bond.broken へ退避")
            defaults.set(before, forKey: "bond")

            // ===== 案 11 Hermes の合図が受け取り側で今までどおり動く（送る側の CLI 本体は tools/test_hermes_hook.sh で確かめる）=====
            signals.inject("work", session: "hermes:default:live")
            require(signals.hasWork, "11 Hermes の作業中が届いて、作業の絵になる")
            signals.inject("done", text: "Hermes の作業が終わりました。", session: "hermes:default:live")
            require(!signals.hasWork && spoken().contains("Hermes の作業が終わりました。"), "11 完了で作業中が解け、知らせが出る")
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
