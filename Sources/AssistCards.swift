// assist 担当の設定画面のカード（Studio.swift の印から 1 行で呼ぶ。App には依存せず StudioModel だけを使う。tools/test_studio.sh も一緒にビルドする）
import SwiftUI

/// 設定画面「見守り・時間」のカード
struct BreakCareCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("休憩の声かけ", footer: "続けて作業した時間がこれを超えるたびに、1 回だけ声をかけます。邪魔しないモード中は、終わってからお知らせします。メニューの「今日はもう休憩を言わない」も選べます。") {
            Row(title: "休憩をすすめる間隔", detail: nil) {
                HStack(spacing: 6) {
                    Text("\(m.int("breakMinutes")) 分").font(.system(size: 12).monospacedDigit()).foregroundColor(.secondary)
                    Stepper("", value: m.binding("breakMinutes", m.int), in: 30...120, step: 15).labelsHidden()
                }
            }
            KeyToggleRow(m: m, key: "eyeBreak", title: "目の休憩", detail: "20 分ごとに「20 秒だけ、遠くを見ませんか」と言います", last: true)
        }
    }
}

/// 設定画面「一般」のカード：朝のひとこと用の天気（既定オフ）
struct WeatherCard: View {
    @ObservedObject var m: StudioModel
    var body: some View {
        Card("朝のひとこと", footer: "オンにすると、朝のあいさつに今日の天気を添えます。地名と、その場所の緯度・経度を、天気のサービス（Open-Meteo）に送ります。1 日に 1 回だけ取ります（地名が見つからないときは、「市」「都」を付けて数回探します。失敗しても取り直しません）。\n天気: Open-Meteo.com（CC BY 4.0）") {
            KeyToggleRow(m: m, key: "weatherOn", title: "天気を添える", detail: "地名を天気のサービスに送ります")
            Row(title: "地名", detail: "例：東京", last: true) {
                TextField("東京", text: m.binding("weatherPlace", m.string)).textFieldStyle(.roundedBorder).frame(width: 190)
            }
        }
    }
}
