import Foundation

/// 一篇东西摊开来是什么样子
enum Form: String, CaseIterable, Identifiable {
    case scroll, page, sutra, bound
    var id: String { rawValue }
    var name: String { switch self { case .scroll: "手卷"; case .page: "白页"; case .sutra: "磁青经"; case .bound: "线装书" } }
    var hint: String {
        switch self {
        case .scroll: "竖排，左右滑，字写在画里"
        case .page: "横排，上下滑，大题目，最好读"
        case .sutra: "竖排，银栏金字，自己写的是银"
        case .bound: "竖排，木板边栏，朱笔批在书眉"
        }
    }
    /// 换成这种样子时，先配上最合适的字和纸
    var dress: (face: String, material: String) {
        switch self {
        case .scroll: ("mashan", "paper-old"); case .page: ("song", "paper-new")
        case .sutra: ("mashan", "indigo-gold"); case .bound: ("song", "paper-book")
        }
    }
    /// 横着写，往下翻
    var flat: Bool { self == .page }
}

struct Universe: Codable, Hashable {
    var face = "mashan"
    var material = "paper-old"
    /// 旧文件里没有这一项，就是手卷
    var form: String?
    var shape: Form {
        get { form.flatMap(Form.init) ?? .scroll }
        set { form = newValue.rawValue }
    }
}
