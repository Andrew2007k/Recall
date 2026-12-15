import SwiftUI
enum Palette {
    static let teal = Color(red: 0.42, green: 0.88, blue: 0.79)
    static let blue = Color(red: 0.38, green: 0.72, blue: 1.0)
    static let coral = Color(red: 0.99, green: 0.58, blue: 0.41)
    static let violet = Color(red: 0.73, green: 0.65, blue: 1.0)
    static let muted = Color.white.opacity(0.60)
    static let faint = Color.white.opacity(0.32)
    static let border = Color.white.opacity(0.11)
    static let well = Color.black.opacity(0.17)
}

enum Appearance: String, CaseIterable {
    case glass = "Frosted glass", graphite = "Graphite"
}

struct WindowMaterial: NSViewRepresentable {
    let appearance: Appearance

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.appearanceMode = appearance
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {
        view.appearanceMode = appearance
        view.configure()
    }

    final class Surface: NSView {
        var appearanceMode = Appearance.glass
        let effect = NSVisualEffectView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            wantsLayer = true
            effect.blendingMode = .behindWindow
            effect.material = .hudWindow
            effect.state = .active
            effect.appearance = NSAppearance(named: .darkAqua)
            effect.autoresizingMask = [.width, .height]
            effect.frame = bounds
            addSubview(effect)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configure()
        }

        func configure() {
            let glass = appearanceMode == .glass
            let graphite = NSColor(srgbRed: 0.075, green: 0.083, blue: 0.10, alpha: 1)
            effect.isHidden = !glass
            layer?.backgroundColor = glass ? NSColor.clear.cgColor : graphite.cgColor
            guard let window else { return }
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isOpaque = !glass
            window.backgroundColor = glass ? .clear : graphite
        }
    }
}

