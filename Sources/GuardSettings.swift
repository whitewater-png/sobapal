// 設定画面「見守り・時間」に足す、お知らせのカード（guard レーン）。Studio.swift の部品だけを使う
import SwiftUI

struct GuardCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("お知らせ", footer: "どれも、いつでもオフにできます。") {
            KeyToggleRow(m: m, key: "quietCall", title: "通話中も黙る",
                         detail: "邪魔しないモードがオンのとき、マイクやカメラが 45 秒ほど続けて使われていたら通話中とみなして黙り、終わったらまとめてお知らせします。音や映像は読みません")
            KeyToggleRow(m: m, key: "awakeWhileWatching", title: "見張り中は Mac を眠らせない",
                         detail: "頼んだ見張りのあいだだけスリープを止めます（3 時間まで。電池が少ないときはやめます）。画面は暗くなります")
            KeyToggleRow(m: m, key: "netNotice", title: "ネットの切断をお知らせする",
                         detail: "10 秒以上つながらないときに知らせます。つながっているかどうかだけを見ます")
            KeyToggleRow(m: m, key: "chargerNotice", title: "充電器の抜き差しに反応する",
                         detail: "つないだときと外したときに、ひとこと言います（電池のある Mac だけ）")
            KeyToggleRow(m: m, key: "downloadNotice", title: "ダウンロードの完了をお知らせする",
                         detail: "オンにすると、macOS がダウンロードフォルダへのアクセスを確認することがあります",
                         last: true)
        }
    }
}
