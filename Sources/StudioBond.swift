// 設定画面の bond レーンのカード（Studio.swift の印から 1 行で呼ぶ）。
// Studio.swift・Bond.swift（Foundation だけ）以外に頼らない（tools/test_studio.sh はこの 2 つだけで組み立てる）
import SwiftUI

/// 案 13：「見守り・時間」ページ。打鍵の回数を数えるか・たくさん打っている間は静かにするか
struct KeyCountCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("打った回数", footer: "キーを押した回数だけを数えます。何を打ったかは読みません。保存するのは 1 日の合計だけで（いつ打ったかは残しません）、直近 14 日ぶんです。オフにしても、保存済みの合計は残ります（表示と数えるのをやめるだけです）。") {
            KeyToggleRow(m: m, key: "keyCount", title: "打った回数を数える", detail: "今日の記録に「キーを打った回数 1.2 万回」のように出ます")
            KeyToggleRow(m: m, key: "typingQuiet", title: "たくさん打っている間は、ひとりごとを控える", detail: "1 分に 150 回を超えるあいだは、ひとりごとを控えます。お知らせは止めません", last: true)
        }
    }
}

/// 誕生日カードの手元の状態。（この環境では @State が使えない＝SwiftUIMacros が無いので、既存の AISettings と同じく @StateObject で持つ）
final class BondBirthdayDraft: ObservableObject {
    @Published var month = 0
    @Published var day = 0
    @Published var note = ""
    private var loaded = false

    func load(_ defaults: UserDefaults) {
        guard !loaded else { return }
        loaded = true
        if let b = BondStore.birthday(defaults) { month = b.month; day = b.day }
    }

    /// 月と日がそろったら保存、両方 — なら空にする。片方だけのとき（選んでいる途中）は、何も言わず保存も変えない。
    /// 2/30 のように実在しない日は保存せず、画面を保存済みの値（無ければ —）に戻す
    func apply(_ defaults: UserDefaults) {
        if month == 0 && day == 0 { BondStore.setBirthday(defaults, month: 0, day: 0); note = ""; return }
        guard month != 0, day != 0 else { note = ""; return }
        if BondStore.setBirthday(defaults, month: month, day: day) { note = ""; return }
        note = "その日付はありません。"
        let saved = BondStore.birthday(defaults)
        month = saved?.month ?? 0; day = saved?.day ?? 0
    }
}

/// 案 28：「キャラ」ページ。誕生日（任意。空にできる）。保存先は defaults の "bond"（BondStore）
struct BondBirthdayCard: View {
    @ObservedObject var m: StudioModel
    @StateObject private var draft = BondBirthdayDraft()

    var body: some View {
        let monthBinding = Binding<Int>(get: { draft.month }, set: { draft.month = $0; draft.apply(m.defaults) })
        let dayBinding = Binding<Int>(get: { draft.day }, set: { draft.day = $0; draft.apply(m.defaults) })
        Card("誕生日", footer: draft.note.isEmpty ? Self.footer(quietOn: m.flag("quiet")) : draft.note) {
            Row(title: "誕生日", detail: nil, last: true) {
                HStack(spacing: 6) {
                    Picker("", selection: monthBinding) {
                        Text("—").tag(0)
                        ForEach(1...12, id: \.self) { Text("\($0) 月").tag($0) }
                    }.labelsHidden().frame(width: 80)
                    Picker("", selection: dayBinding) {
                        Text("—").tag(0)
                        ForEach(1...31, id: \.self) { Text("\($0) 日").tag($0) }
                    }.labelsHidden().frame(width: 80)
                    Button("空にする") { draft.month = 0; draft.day = 0; draft.apply(m.defaults) }
                }
            }
        }
        .onAppear { draft.load(m.defaults) }
    }

    /// 説明文。言わない場面は、実際に見分けられる範囲だけを書く（邪魔しないモードがオフだと画面共有を見分けられない）
    static func footer(quietOn: Bool) -> String {
        let base = "月と日の両方を選ぶと、その日に 1 回お祝いします（設定しなくても大丈夫です）。Zoom の画面共有中・全画面・集中モード中・通話中は言わず、あとで言います。"
        return quietOn ? base : base + "いま「邪魔しないモード」がオフなので、画面共有中でも言うことがあります。"
    }
}
