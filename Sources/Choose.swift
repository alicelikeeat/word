import NaturalLanguage
import UIKit

/// 点一下选中一个词：圈住它，两头各有一个能拖的把手，上面弹出系统的菜单。
/// 正文是自己画的，系统的文字选择接不上，这里照它的样子和手感做；菜单就是系统那一个
enum Words {
    /// 点到的是哪一个词。标点和图自己算一个
    static func at(_ c: [Character], _ i: Int) -> Range<Int> {
        guard c.indices.contains(i) else { return min(max(0, i), c.count)..<min(max(0, i), c.count) }
        guard c[i].isLetter || c[i].isNumber, !Things.special(c[i]) else { return i..<i + 1 }
        // 只看前后几十个字，长章也快
        let a = max(0, i - 60), b = min(c.count, i + 60), t = String(c[a..<b]), k = NLTokenizer(unit: .word)
        k.string = t; let r = k.tokenRange(at: t.index(t.startIndex, offsetBy: i - a)); guard !r.isEmpty else { return i..<i + 1 }
        let x = a + t.distance(from: t.startIndex, to: r.lowerBound), y = a + t.distance(from: t.startIndex, to: r.upperBound)
        return x <= i && i < y ? x..<y : i..<i + 1
    }
}

/// 选区一头的把手：一道细杠，一个圆头。手指比它粗，周围一圈都算
final class Grip: UIView {
    let end: Bool
    private let bar = CALayer(), dot = CALayer()
    static let red = UIColor(red: 0.72, green: 0.21, blue: 0.14, alpha: 1)
    init(end: Bool) {
        self.end = end; super.init(frame: CGRect(x: 0, y: 0, width: 44, height: 44)); isHidden = true
        for l in [bar, dot] { l.backgroundColor = Self.red.cgColor; l.shadowOpacity = 0.25; l.shadowRadius = 1.5; l.shadowOffset = .zero; layer.addSublayer(l) }
        dot.cornerRadius = 6; dot.borderWidth = 1; dot.borderColor = UIColor(white: 1, alpha: 0.75).cgColor          // 底是黑的、是朱的都看得见
        isAccessibilityElement = true; accessibilityLabel = end ? "选到哪里为止" : "从哪里选起"; accessibilityIdentifier = end ? "把手-尾" : "把手-头"; accessibilityTraits = .adjustable
    }
    required init?(coder: NSCoder) { fatalError() }
    var nudge: ((Int) -> Void)?
    override func accessibilityIncrement() { nudge?(1) }
    override func accessibilityDecrement() { nudge?(-1) }

    /// r：选中的头一块或末一块，屏幕上的位置。横排的把手立着，竖排的横着
    func put(_ r: CGRect, flat: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        for l in [bar, dot] { l.backgroundColor = Kit.sign(Self.red).cgColor }
        if flat {
            let x = end ? r.maxX : r.minX; frame = CGRect(x: x - 22, y: r.minY - 16, width: 44, height: r.height + 32)
            bar.frame = CGRect(x: 21, y: 16, width: 2, height: r.height); dot.frame = CGRect(x: 16, y: end ? r.height + 14 : 6, width: 12, height: 12)
        } else {
            let y = end ? r.maxY : r.minY; frame = CGRect(x: r.minX - 16, y: y - 22, width: r.width + 32, height: 44)
            bar.frame = CGRect(x: 16, y: 21, width: r.width, height: 2); dot.frame = CGRect(x: end ? 6 : r.width + 14, y: 16, width: 12, height: 12)
        }
    }
    /// 杠的正中：手指挪多少，就从这里挪多少
    var heart: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

extension PaperView: UIEditMenuInteractionDelegate {
    func wireChoice() {
        addInteraction(menu)
        for g in grips {
            addSubview(g); g.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(onGrip)))
            g.nudge = { [weak self, weak g] n in if let g { self?.desk?.stretch(end: g.end, by: n) } }
        }
    }
    /// 选中的在屏幕上的位置
    var chosen: [CGRect] {
        guard let s = board.scroll(selection.id) else { return [] }
        return selection.rects.map { screen($0, in: s) }
    }
    func placeGrips() {
        let r = chosen, on = desk?.gripped == true && !r.isEmpty && !isFar, flat = here?.form.flat == true
        for g in grips { g.isHidden = !on; if on, let q = g.end ? r.last : r.first { g.put(q, flat: flat) } }
    }
    func showMenu() {
        let r = chosen.reduce(CGRect.null) { $0.union($1) }.intersection(bounds.inset(by: safeAreaInsets))
        guard !r.isNull, !r.isEmpty, window != nil else { return }
        menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: r.midX, y: r.minY)))
    }
    func hideMenu() { menu.dismissMenu() }

    func editMenuInteraction(_ i: UIEditMenuInteraction, menuFor c: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? { desk.flatMap { $0.menu.isEmpty ? nil : UIMenu(children: $0.menu) } }
    func editMenuInteraction(_ i: UIEditMenuInteraction, targetRectFor c: UIEditMenuConfiguration) -> CGRect { chosen.reduce(CGRect.null) { $0.union($1) }.intersection(bounds.inset(by: safeAreaInsets)).insetBy(dx: 0, dy: -8) }

    @objc private func onGrip(_ g: UIPanGestureRecognizer) {
        guard let v = g.view as? Grip else { return }
        switch g.state {
        case .began: hideMenu(); held = v.heart
        case .changed:
            let d = g.translation(in: self); if let at = place(CGPoint(x: held.x + d.x, y: held.y + d.y)) { desk?.stretch(end: v.end, to: at.point) }
        case .ended, .cancelled, .failed: desk?.offer()
        default: break
        }
    }
}
