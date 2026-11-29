import MetalKit
import OSLog
import ScreenSaver

@objc(SolitaireSaverView)
final class SolitaireSaverView: ScreenSaverView {
    private static let instances = NSHashTable<SolitaireSaverView>.weakObjects()
    private static let log = Logger(subsystem: "se.jbe.solitairewin", category: "saver")
    private static var created = 0

    private let mtkView: MTKView
    private var renderer: Renderer?
    private let engine: Engine
    private let director: Director
    private let generation: Int
    private var lastTime: CFTimeInterval?
    private var lastLinkFrame: CFTimeInterval = 0
    private var fallback: Timer?
    /// Frames come from the Metal view's display link, one per screen, because recent macOS versions don't
    /// drive the host's animation timer on every display. The link stops for windows that aren't on screen,
    /// such as the System Settings preview, and may never fire on some displays, so a timer of our own draws
    /// whenever the link has gone quiet.
    private var halted = true {
        didSet {
            mtkView.isPaused = halted
            if halted {
                fallback?.invalidate()
                fallback = nil
                renderer?.releaseTargets()
            } else if fallback == nil {
                let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.fallbackTick() }
                RunLoop.main.add(t, forMode: .common)
                fallback = t
            }
        }
    }
    private var paused = false
    private var optionsSheet: OptionsSheet?

    var onStatus: ((String) -> Void)?
    var seed: UInt64 { engine.rng.seed }

    convenience override init?(frame: NSRect, isPreview: Bool) {
        self.init(frame: frame, isPreview: isPreview, seed: .random(in: .min ... .max), options: Options.load())
    }

    init?(frame: NSRect, isPreview: Bool, seed: UInt64, options: Options) {
        let rng = RNG(seed: seed)
        let art = CardArt.atlas(bundle: Bundle(for: SolitaireSaverView.self), preferDrawn: options.drawnDeck)
        engine = Engine(rng: rng, backs: art.backs)
        director = Director(rng: rng, options: options, isPreview: isPreview)
        mtkView = MTKView(frame: NSRect(origin: .zero, size: frame.size), device: MTLCreateSystemDefaultDevice())
        Self.created += 1
        generation = Self.created
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 60
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = false
        mtkView.preferredFramesPerSecond = 60
        addSubview(mtkView)
        renderer = Renderer(view: mtkView, atlas: art)
        mtkView.delegate = self
        Self.log.notice("init: view \(self.generation), preview \(isPreview)")
        if !isPreview {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(willStop), name: .init("com.apple.screensaver.willstop"), object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    override func startAnimation() {
        super.startAnimation()
        halted = false
        lastTime = nil
        Self.instances.add(self)
        Self.log.notice("start: view \(self.generation), screen \(self.window?.screen?.localizedName ?? "unknown", privacy: .public), display \(self.output ?? 0), preview \(self.isPreview)")
    }

    /// The display this view draws on; all previews share 0, since only one shows at a time.
    private var output: UInt32? {
        if isPreview { return 0 }
        return (window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// legacyScreenSaver keeps old views alive and restarts them, and an old window can report a stale screen,
    /// so this is checked every frame: the newest running view on a display draws, the rest wait.
    private var superseded: Bool {
        guard let output else { return false }
        return Self.instances.allObjects.contains {
            $0 !== self && !$0.halted && $0.generation > generation && $0.output == output
        }
    }

    override func stopAnimation() {
        super.stopAnimation()
        halted = true
    }

    @objc private func willStop(_ note: Notification) { halted = true }

    override func draw(_ rect: NSRect) {}

    private func fallbackTick() {
        if CACurrentMediaTime() - lastLinkFrame > 0.05 { renderFrame() }
    }

    private func renderFrame() {
        guard !halted, let renderer else { return }
        if superseded {
            renderer.releaseTargets()
            return
        }
        let now = CACurrentMediaTime()
        let dt = min(lastTime.map { now - $0 } ?? 1.0 / 60, 0.1)
        lastTime = now
        if renderer.ensureTargets(size: mtkView.drawableSize) { engine.resize(renderer.virtualSize) }
        guard renderer.hasTargets else { return }

        var params = Params()
        if !paused {
            params = director.update(dt: dt, engine: engine)
            engine.frame(dt: dt, params: params.physics)
        }
        renderer.render(in: mtkView, engine: engine, params: params, dt: paused ? 0 : dt)
        engine.clearOutput()
        onStatus?(director.status)
    }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        let sheet = OptionsSheet()
        optionsSheet = sheet
        return sheet.window
    }

    // MARK: Harness controls

    /// Returns true when the key was handled.
    func debugKey(_ key: String) -> Bool {
        switch key {
        case " ": paused.toggle()
        case "1", "2", "3", "4", "5": director.force(Family(rawValue: Int(key)! - 1)!, engine: engine)
        case "0": director.clearEffects()
        case "=", "+": director.chaosOverride = min(1, (director.chaosOverride ?? director.chaos) + 0.1)
        case "-": director.chaosOverride = max(0, (director.chaosOverride ?? director.chaos) - 0.1)
        case "a": director.chaosOverride = nil
        case "f": director.clockSpeed = director.clockSpeed > 1 ? 1 : 10
        case "r": director.reboot()
        case "s": print("seed \(seed)")
        default: return false
        }
        return true
    }

    func setChaos(_ c: Double?) { director.chaosOverride = c }

    func force(_ family: Family) { director.force(family, engine: engine) }

    func force(named name: String) { director.force(named: name, engine: engine) }

    func snapshot(to url: URL) { renderer?.requestSnapshot(to: url) }
}

extension SolitaireSaverView: MTKViewDelegate {
    func draw(in view: MTKView) {
        lastLinkFrame = CACurrentMediaTime()
        renderFrame()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}
