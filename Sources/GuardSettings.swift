// 設定画面「見守り・時間」に足す、お知らせのカード（guard レーン）。Studio.swift の部品だけを使う
import SwiftUI

struct GuardCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("お知らせ", footer: "どれも、いつでもオフにできます。") {
            KeyToggleRow(m: m, key: "quietCall", title: "通話中は静かにする",
                         detail: "マイクやカメラが使われているあいだは黙って、あとでまとめてお知らせします。音や映像は見ません",
                         last: true)
        }
    }
}
