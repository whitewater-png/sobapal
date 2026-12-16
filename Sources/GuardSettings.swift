// 設定画面「見守り・時間」に足す、お知らせのカード（guard レーン）。Studio.swift の部品だけを使う
import SwiftUI

struct GuardCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("お知らせ", footer: "どれも、いつでもオフにできます。") {
            KeyToggleRow(m: m, key: "quietCall", title: "通話中は静かにする",
                         detail: "マイクやカメラが使われているあいだは黙って、あとでまとめてお知らせします。音や映像は見ません")
            KeyToggleRow(m: m, key: "awakeWhileWatching", title: "見張り中は Mac を眠らせない",
                         detail: "頼んだ見張りのあいだだけスリープを止めます（3 時間まで。電池が少ないときはやめます）。画面は暗くなります",
                         last: true)
        }
    }
}
