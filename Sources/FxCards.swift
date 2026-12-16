// fx 担当の設定画面のカード（Studio.swift の印から 1 行で呼ぶ。App には依存せず StudioModel だけを使う。tools/test_studio.sh も一緒にビルドする）
import SwiftUI

/// 設定画面「動き・おしゃべり」のカード：飾り（ハート・マーク・紙吹雪・照れ）／音楽で揺れる／季節の小物
struct FxCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("かざり", footer: "「じっとしている」がオンのときと、省エネのとき、隠れているあいだは、動くかざり（ハート・紙吹雪・揺れ・桜の花びらなど）は出しません。サンタ帽としめ飾りは動かないので、じっとしているときや省エネのときも出ます（隠れているあいだは出しません）。音楽で揺れるのは、スピーカーが使われているかどうかだけを見ます（音は聞きません）。") {
            KeyToggleRow(m: m, key: "fxDecor", title: "ハート・頭の上のマーク・紙吹雪・照れ", detail: "なでるとハート、長い作業の完了で紙吹雪、頭の上に「！」（邪魔しないモードでお知らせを預かっている間）や汗（Mac が重いとき）、照れ・びっくりを出します")
            KeyToggleRow(m: m, key: "musicSway", title: "音楽が鳴ると揺れる", detail: "30 秒以上鳴り続けたら、3 分だけ小さく揺れて「♪」を出します。そのあと 30 分は休みます。通話中や作業中、マイクを使っているときは出しません")
            KeyToggleRow(m: m, key: "seasonal", title: "季節の小物", detail: "12 月はサンタ帽、お正月はしめ飾り、春は桜の花びらが舞います", last: true)
        }
    }
}
