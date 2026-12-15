import AppKit
import ScreenSaver

struct Options {
    static let moduleName = "se.jbe.solitairewin"

    enum Shape: Int {
        case climb, tide
    }

    var rampMinutes = 8.0
    var maxChaos = 1.0
    var shape = Shape.tide
    var holdMinutes = 2.0
    var calmMinutes = 3.0
    var families = Set(Family.allCases)
    var startBroken = false
    var drawnDeck = false

    private static var defaults: ScreenSaverDefaults? { ScreenSaverDefaults(forModuleWithName: moduleName) }

    static func load() -> Options {
        var o = Options()
        guard let d = defaults else { return o }
        if d.object(forKey: "rampMinutes") != nil { o.rampMinutes = d.double(forKey: "rampMinutes") }
        if d.object(forKey: "maxChaos") != nil { o.maxChaos = d.double(forKey: "maxChaos") }
        if d.object(forKey: "shape") != nil, let s = Shape(rawValue: d.integer(forKey: "shape")) { o.shape = s }
        if d.object(forKey: "holdMinutes") != nil { o.holdMinutes = d.double(forKey: "holdMinutes") }
        if d.object(forKey: "calmMinutes") != nil { o.calmMinutes = d.double(forKey: "calmMinutes") }
        if let raw = d.array(forKey: "families") as? [Int] { o.families = Set(raw.compactMap(Family.init(rawValue:))) }
        o.startBroken = d.bool(forKey: "startBroken")
        o.drawnDeck = d.bool(forKey: "drawnDeck")
        return o
    }

    func save() {
        guard let d = Self.defaults else { return }
        d.set(rampMinutes, forKey: "rampMinutes")
        d.set(maxChaos, forKey: "maxChaos")
        d.set(shape.rawValue, forKey: "shape")
        d.set(holdMinutes, forKey: "holdMinutes")
        d.set(calmMinutes, forKey: "calmMinutes")
        d.set(families.map(\.rawValue), forKey: "families")
        d.set(startBroken, forKey: "startBroken")
        d.set(drawnDeck, forKey: "drawnDeck")
        d.synchronize()
    }
}

/// The "Options…" sheet in System Settings.
final class OptionsSheet: NSObject {
    let window: NSWindow
    private var options = Options.load()
    private let ramp = NSSlider(value: 8, minValue: 2, maxValue: 30, target: nil, action: nil)
    private let rampLabel = NSTextField(labelWithString: "")
    private let maxChaos = NSSlider(value: 1, minValue: 0.1, maxValue: 1, target: nil, action: nil)
    private let maxLabel = NSTextField(labelWithString: "")
    private let shape = NSPopUpButton(frame: .zero, pullsDown: false)
    private let hold = NSSlider(value: 2, minValue: 0, maxValue: 10, target: nil, action: nil)
    private let holdLabel = NSTextField(labelWithString: "")
    private let calm = NSSlider(value: 3, minValue: 0, maxValue: 10, target: nil, action: nil)
    private let calmLabel = NSTextField(labelWithString: "")
    private var familyBoxes: [Family: NSButton] = [:]
    private let broken = NSButton(checkboxWithTitle: "Start already broken", target: nil, action: nil)
    private let drawn = NSButton(checkboxWithTitle: "Use the drawn deck instead of the original cards", target: nil, action: nil)

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 590), styleMask: [.titled], backing: .buffered, defer: true)
        super.init()

        ramp.doubleValue = options.rampMinutes
        maxChaos.doubleValue = options.maxChaos
        shape.addItems(withTitles: ["Climb and stay broken, then reboot", "Rise and fall like a tide"])
        shape.selectItem(at: options.shape.rawValue)
        hold.doubleValue = options.holdMinutes
        calm.doubleValue = options.calmMinutes
        broken.state = options.startBroken ? .on : .off
        drawn.state = options.drawnDeck ? .on : .off
        for c in [ramp, maxChaos, hold, calm, shape] as [NSControl] {
            c.target = self
            c.action = #selector(changed)
        }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.addArrangedSubview(rampLabel)
        stack.addArrangedSubview(ramp)
        stack.addArrangedSubview(maxLabel)
        stack.addArrangedSubview(maxChaos)
        stack.addArrangedSubview(shape)
        stack.addArrangedSubview(holdLabel)
        stack.addArrangedSubview(hold)
        stack.addArrangedSubview(calmLabel)
        stack.addArrangedSubview(calm)
        stack.addArrangedSubview(NSTextField(labelWithString: "Kinds of trouble:"))
        for f in Family.allCases {
            let b = NSButton(checkboxWithTitle: f.name, target: nil, action: nil)
            b.state = options.families.contains(f) ? .on : .off
            familyBoxes[f] = b
            stack.addArrangedSubview(b)
        }
        stack.addArrangedSubview(broken)
        stack.addArrangedSubview(drawn)
        let ok = NSButton(title: "OK", target: self, action: #selector(done))
        ok.keyEquivalent = "\r"
        stack.addArrangedSubview(ok)
        for s in [ramp, maxChaos, hold, calm] { s.widthAnchor.constraint(equalToConstant: 360).isActive = true }

        window.contentView = stack
        changed()
    }

    @objc private func changed() {
        rampLabel.stringValue = "Minutes until it is fully broken: \(Int(ramp.doubleValue.rounded()))"
        maxLabel.stringValue = String(format: "How broken it gets: %.0f%%", maxChaos.doubleValue * 100)
        holdLabel.stringValue = "Minutes fully broken: \(Int(hold.doubleValue.rounded()))"
        calmLabel.stringValue = "Minutes calm before it breaks again: \(Int(calm.doubleValue.rounded()))"
        let tide = shape.indexOfSelectedItem == Options.Shape.tide.rawValue
        for c in [hold, calm] { c.isEnabled = tide }
        for l in [holdLabel, calmLabel] { l.textColor = tide ? .labelColor : .disabledControlTextColor }
    }

    @objc private func done() {
        options.rampMinutes = ramp.doubleValue.rounded()
        options.maxChaos = maxChaos.doubleValue
        options.shape = Options.Shape(rawValue: shape.indexOfSelectedItem) ?? .tide
        options.holdMinutes = hold.doubleValue.rounded()
        options.calmMinutes = calm.doubleValue.rounded()
        options.families = Set(familyBoxes.filter { $0.value.state == .on }.map(\.key))
        options.startBroken = broken.state == .on
        options.drawnDeck = drawn.state == .on
        options.save()
        if let parent = window.sheetParent { parent.endSheet(window) } else { window.close() }
    }
}
