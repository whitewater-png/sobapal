// touch 担当の設定画面のカード（Studio.swift の印から 1 行で呼ぶ。App には依存せず StudioModel だけを使う。tools/test_studio.sh も一緒にビルドする）
import SwiftUI

/// 設定画面「動き・おしゃべり」のカード：さわったときの動き（案 24・23・19。どれも既定でオン）
struct TouchCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("さわったときの動き", footer: "「じっとしている」や macOS の「視差効果を減らす」がオンのときは、投げられる動きと傾きは出ません。") {
            KeyToggleRow(m: m, key: "petToss", title: "投げられる", detail: "つかんで勢いよく放すと飛んで、画面のふちで跳ね返ります。動かしている間は少し傾きます")
            KeyToggleRow(m: m, key: "petPeek", title: "画面のはしでひょっこり", detail: "左右のはし（隣の画面がない側）へ運ぶと、半分隠れて待ちます。マウスが近づくと顔を出します")
            KeyToggleRow(m: m, key: "hoverInfo", title: "のせるだけで今日の様子", detail: "マウスを 1 秒のせると、今日の作業時間などを小さく出します", last: true)
        }
    }
}
