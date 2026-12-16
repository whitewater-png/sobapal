// guard レーン（見守りの強化）の起動時の開始と、共通の小さな口。
// 起動時（確認用アプリでも）startDesktop の「LANE-START: guard」から guardStart() が呼ばれる
import AppKit

extension App {
    func guardStart() {
        // 案 7：マイク・カメラの使用が変わったら、邪魔しないモードを見直す（取りこぼしても 4 秒おきの見直しが保険）
        quiet.call.startListening { [weak self] in self?.quiet.refreshSoon() }
    }

    /// 邪魔しないモード中・キャラを隠している間は黙る、ひとことの出し口。
    /// 預けずに捨てる（古い知らせを後で出さない）。通知履歴にも残さない。出したら true
    @discardableResult
    func guardChat(_ text: String) -> Bool {
        guard !text.isEmpty, panel != nil, !quiet.holding, !mo.concealed, !petHidden else { return false }
        presentNotice(text)
        return true
    }
}
