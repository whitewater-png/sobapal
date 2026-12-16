// guard レーン（見守りの強化）の起動時の開始と、共通の小さな口。
// 起動時（確認用アプリでも）startDesktop の「LANE-START: guard」から guardStart() が呼ばれる
import AppKit

extension App {
    func guardStart() {
        // 案 7：マイク・カメラの使用が変わったら、邪魔しないモードを見直す（取りこぼしても 4 秒おきの見直しが保険）
        quiet.call.startListening { [weak self] in self?.quiet.refreshSoon() }
        // 案 10：ネットの切断と復帰（つながっているかだけを見る）
        netWatch.start()
        // 案 29：充電器の抜き差し（電池の無い Mac では何もしない）
        charger.start()
        // 案 12：ダウンロードの完了（設定がオンのときだけフォルダを見る。設定が変わったら始める・止める）
        downloads.apply()
        // 設定が変わったら、すぐ反映する（スリープを止める設定を切ったら、1 分待たずに放す）
        NotificationCenter.default.addObserver(forName: StudioPrefs.notification, object: nil, queue: .main) { [weak self] _ in
            self?.downloads.apply()
            self?.awake.reevaluate()
        }
    }

    /// ひとことを言ってはいけないとき：邪魔しないモード中・キャラを隠している間・上書き禁止の吹き出し（メモなど）が出ている間
    var guardMuted: Bool { quiet.holding || mo.concealed || petHidden || bubble.locked }

    /// 邪魔しないモード中・キャラを隠している間は黙る、ひとことの出し口。
    /// 預けずに捨てる（古い知らせを後で出さない）。通知履歴にも残さない。出したら true
    @discardableResult
    func guardChat(_ text: String) -> Bool {
        guard !text.isEmpty, panel != nil, !guardMuted else { return false }
        presentNotice(text)
        return true
    }
}
