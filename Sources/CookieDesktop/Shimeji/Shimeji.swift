import AppKit
import SwiftUI

@MainActor
final class ShimejiManager {
    private var controllers: [ShimejiController] = []
    private let maxActive = 6
    private(set) var lastSpawnPoint: CGPoint?

    var activeCount: Int {
        controllers.count
    }

    func spawn(_ cookie: CookieAsset, at point: CGPoint? = nil) {
        lastSpawnPoint = point
        if controllers.count == maxActive {
            controllers.removeFirst().close()
        }

        let controller = ShimejiController(
            cookie: cookie,
            spawnPoint: point,
            onClone: { [weak self] cookie in self?.spawn(cookie) },
            onClose: { [weak self] controller in self?.controllers.removeAll { $0 === controller } }
        )
        controllers.append(controller)
        controller.show()
    }

    func dismissAll() {
        let active = controllers
        controllers.removeAll()
        active.forEach { $0.close() }
    }
}

private enum ShimejiMode {
    case idle(until: TimeInterval, animation: String)
    case walking(targetX: CGFloat, animation: String)
    case falling
    case dragging
    case dropping(startY: CGFloat, endY: CGFloat, elapsed: TimeInterval, duration: TimeInterval, animation: String)
    case menu

    var isDragging: Bool {
        if case .dragging = self {
            return true
        }
        return false
    }

    var loopAnimation: String {
        switch self {
        case .idle(_, let animation):
            animation
        case .walking(_, let animation):
            animation
        case .falling, .dragging:
            "hang"
        case .dropping(_, _, _, _, let animation):
            animation
        case .menu:
            "see_user"
        }
    }
}

struct ShimejiPose {
    var flipped = false
}

@MainActor
final class ShimejiViewState: ObservableObject {
    @Published var image: NSImage
    let spine: SpineAssets
    @Published var pose = ShimejiPose()
    @Published var animation = "idle"
    @Published var playback = SpinePlayback(animation: "idle", loop: true, nextAnimation: nil, token: 0)
    private let animationDurations: [String: TimeInterval]
    private var playbackToken = 0

    init(image: NSImage, spine: SpineAssets) {
        self.image = image
        self.spine = spine
        self.animationDurations = SpineAnimationMetrics.animationDurations(assets: spine)
    }

    func playLoop(_ animation: String) {
        play(animation, loop: true)
    }

    func play(_ animation: String, loop: Bool) {
        self.animation = animation
        playbackToken += 1
        playback = SpinePlayback(animation: animation, loop: loop, nextAnimation: nil, token: playbackToken)
    }

    func playOnce(_ animation: String, then nextAnimation: String, repetitions: Int = 1) {
        self.animation = nextAnimation
        playbackToken += 1
        playback = SpinePlayback(animation: animation, loop: false, nextAnimation: nextAnimation, token: playbackToken, repetitions: repetitions)
    }

    func animationDuration(_ animation: String) -> TimeInterval {
        animationDurations[animation]!
    }
}

@MainActor
final class ShimejiController {
    private let cookie: CookieAsset
    private let state: ShimejiViewState
    private let window: ShimejiWindow
    private let onClone: (CookieAsset) -> Void
    private let onClose: (ShimejiController) -> Void
    private let spriteHeight = 176.0
    private let renderScale = 2.4

    private var spriteFrame: CGRect
    private let hitTester = ShimejiHitTester()

    private var mode = ShimejiMode.falling
    private var modeBeforeMenu = ShimejiMode.falling
    private var position: CGPoint
    private var velocity = CGVector(dx: 0, dy: -120)
    private var world: ShimejiWorld
    private var worldRefreshedAt = CACurrentMediaTime()
    private var timer: Timer?
    private var pressed = false
    private var pressStarted = CACurrentMediaTime()
    private var pressDidDrag = false
    private var dragStartMouse = CGPoint.zero
    private var dragAnchor: ShimejiDragAnchor?
    private var menuActionHandled = false
    private var menuSupport: ShimejiWorld.Surface?
    private var touchEndsAt: TimeInterval?

    init(cookie: CookieAsset, spawnPoint: CGPoint? = nil, onClone: @escaping (CookieAsset) -> Void, onClose: @escaping (ShimejiController) -> Void) {
        self.cookie = cookie
        self.onClone = onClone
        self.onClose = onClose
        let image = NSImage(contentsOf: cookie.stand)!
        let spine = cookie.movement.spine
        state = ShimejiViewState(image: image, spine: spine)

        let windowSize = ShimejiController.windowSize(for: image, spriteHeight: spriteHeight, renderScale: renderScale)
        spriteFrame = ShimejiController.spriteFrame(for: image, spriteHeight: spriteHeight, windowSize: windowSize)

        world = ShimejiWorld.current()
        if let spawnPoint {
            let spritePosition = ShimejiSpawn.position(near: spawnPoint, size: spriteFrame.size, screen: world.screen)
            position = CGPoint(x: spritePosition.x - spriteFrame.minX, y: spritePosition.y - spriteFrame.minY)
        } else {
            position = CGPoint(
                x: world.randomOriginX(bodyFrame: spriteFrame),
                y: world.screen.maxY - spriteFrame.maxY - 40
            )
        }
        state.pose.flipped = Bool.random()

        window = ShimejiWindow(
            contentRect: CGRect(origin: position, size: windowSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: ShimejiView(state: state, spriteHeight: spriteHeight, renderSize: windowSize, hitTester: hitTester))
        window.shimeji = self
    }

    func show() {
        window.orderFrontRegardless()
        updateMousePassthrough()
        enterFalling(initialVelocity: -120)

        let tick = 1.0 / 60.0
        let timer = Timer(timeInterval: tick, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.step(tick)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func beginPress(at point: CGPoint) {
        window.ignoresMouseEvents = false
        pressed = true
        pressStarted = CACurrentMediaTime()
        pressDidDrag = false
        dragStartMouse = NSEvent.mouseLocation
        dragAnchor = ShimejiDragAnchor(point: point, in: bodyFrame())
    }

    func drag(to mouse: CGPoint) {
        let delta = CGSize(width: mouse.x - dragStartMouse.x, height: mouse.y - dragStartMouse.y)
        if !mode.isDragging {
            if sqrt(delta.width * delta.width + delta.height * delta.height) < 4 {
                return
            }
            pressDidDrag = true
            enterDragging()
        }
        updateDragPosition(to: mouse)
    }

    func endPress() {
        pressed = false
        let now = CACurrentMediaTime()
        if mode.isDragging {
            let world = currentWorld(now: now)
            if let support = world.support(at: position, bodyFrame: bodyFrame()) {
                land(on: support, now: now)
            } else {
                enterFalling(initialVelocity: -80)
            }
        } else if !pressDidDrag && now - pressStarted < 0.25 {
            playTouch(now: now)
        }
    }

    func showMenu(event: NSEvent) {
        let now = CACurrentMediaTime()
        touchEndsAt = nil
        menuSupport = currentWorld(now: now).support(at: position, bodyFrame: bodyFrame())
        modeBeforeMenu = mode
        mode = .menu
        state.playOnce("see_user_in", then: "see_user")
        menuActionHandled = false

        let menu = NSMenu()
        menu.addItem(cookieHeaderItem())
        menu.addItem(.separator())
        menu.addItem(actionsItem())
        menu.addItem(.separator())
        menu.addItem(menuItem("Clone", #selector(cloneFromMenu)))
        menu.addItem(menuItem("Dismiss", #selector(dismissFromMenu)))
        NSMenu.popUpContextMenu(menu, with: event, for: window.contentView!)
        if !menuActionHandled {
            resumeAfterMenu(now: CACurrentMediaTime())
        }
    }

    func canInteract(with event: NSEvent) -> Bool {
        hitTester.contains(event.locationInWindow)
    }

    var isPressed: Bool {
        pressed
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func actionsItem() -> NSMenuItem {
        let actions = NSMenu()
        actions.autoenablesItems = false
        actions.addItem(actionItem("Idle", #selector(idleFromMenu), enabled: menuSupport != nil, activeAnimation: "idle"))
        actions.addItem(actionItem("Walk", #selector(walkFromMenu), enabled: menuSupport != nil, activeAnimation: "walk"))
        actions.addItem(actionItem("Sit", #selector(sitFromMenu), enabled: menuSupport?.kind == .windowTop, activeAnimation: "sit"))
        actions.addItem(actionItem("Fall", #selector(fallFromMenu), enabled: true, activeAnimation: "hang"))

        let item = NSMenuItem(title: "Actions", action: nil, keyEquivalent: "")
        item.submenu = actions
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, enabled: Bool, activeAnimation: String) -> NSMenuItem {
        let item = menuItem(title, action)
        item.isEnabled = enabled
        item.state = modeBeforeMenu.loopAnimation == activeAnimation ? .on : .off
        return item
    }

    private func cookieHeaderItem() -> NSMenuItem {
        let item = NSMenuItem(title: cookie.displayName, action: nil, keyEquivalent: "")
        item.image = cookieHead()
        item.isEnabled = false
        return item
    }

    private func cookieHead() -> NSImage {
        let image = NSImage(contentsOf: cookie.head)!
        image.size = NSSize(width: 18, height: 18)
        return image
    }

    @objc private func idleFromMenu() {
        menuActionHandled = true
        guard let support = menuSupport else {
            enterFalling(initialVelocity: -80)
            return
        }
        position.y = world.originY(on: support, bodyFrame: bodyFrame())
        enterIdle(now: CACurrentMediaTime(), animation: "idle")
    }

    @objc private func walkFromMenu() {
        menuActionHandled = true
        guard let support = menuSupport else {
            enterFalling(initialVelocity: -80)
            return
        }
        enterWalking(targetX: world.randomOriginX(bodyFrame: bodyFrame()), on: support)
    }

    @objc private func sitFromMenu() {
        menuActionHandled = true
        guard let support = menuSupport else {
            enterFalling(initialVelocity: -80)
            return
        }
        position.y = world.originY(on: support, bodyFrame: bodyFrame())
        enterIdle(now: CACurrentMediaTime(), animation: "sit")
    }

    @objc private func fallFromMenu() {
        menuActionHandled = true
        enterFalling(initialVelocity: -80)
    }

    @objc private func cloneFromMenu() {
        menuActionHandled = true
        enterIdle(now: CACurrentMediaTime(), animation: "idle")
        onClone(cookie)
    }

    @objc private func dismissFromMenu() {
        menuActionHandled = true
        close()
        onClose(self)
    }

    func close() {
        timer?.invalidate()
        window.close()
    }

    private func step(_ dt: TimeInterval) {
        let now = CACurrentMediaTime()
        let world = currentWorld(now: now)
        finishTouchIfNeeded(now: now)

        switch mode {
        case .idle(let until, _):
            let bodyFrame = bodyFrame()
            if let surface = world.support(at: position, bodyFrame: bodyFrame) {
                position.y = world.originY(on: surface, bodyFrame: bodyFrame)
                if now >= until && touchEndsAt == nil {
                    chooseAction(now: now, world: world, support: surface)
                }
            } else {
                enterFalling(initialVelocity: 0)
            }
        case .walking(let targetX, _):
            let remaining = targetX - position.x
            let distance = 50 * dt
            if abs(remaining) <= distance {
                position.x = targetX
            } else {
                position.x += remaining > 0 ? distance : -distance
            }

            let bodyFrame = bodyFrame()
            position = world.clamped(position, bodyFrame: bodyFrame)
            if let support = world.support(at: position, bodyFrame: bodyFrame) {
                if abs(remaining) <= distance {
                    enterIdle(now: now, on: support)
                }
            } else {
                enterFalling(initialVelocity: 0)
            }
        case .falling:
            let previousPosition = position
            let bodyFrame = bodyFrame()
            velocity.dy -= 780 * dt
            let proposed = world.clamped(
                CGPoint(x: position.x, y: position.y + velocity.dy * dt),
                bodyFrame: bodyFrame
            )
            if let surface = world.landing(from: previousPosition, to: proposed, bodyFrame: bodyFrame) {
                position.y = world.originY(on: surface, bodyFrame: bodyFrame)
                land(on: surface, now: now)
            } else {
                position = proposed
            }
        case .dragging:
            window.ignoresMouseEvents = false
            updateDragPosition(to: NSEvent.mouseLocation)
            return
        case .dropping(let startY, let endY, let elapsed, let duration, let animation):
            let nextElapsed = min(elapsed + dt, duration)
            position.y = ShimejiDropMotion.y(start: startY, end: endY, elapsed: nextElapsed, duration: duration)
            if nextElapsed == duration {
                position.y = endY
                state.playLoop(animation)
                mode = .idle(until: now + landingIdleDuration(), animation: animation)
            } else {
                mode = .dropping(startY: startY, endY: endY, elapsed: nextElapsed, duration: duration, animation: animation)
            }
        case .menu:
            window.ignoresMouseEvents = false
            return
        }

        window.setFrameOrigin(position)
        updateMousePassthrough()
    }

    private func playTouch(now: TimeInterval) {
        touchEndsAt = now + state.animationDuration("touch") * 2
        state.play("touch", loop: true)
    }

    private func finishTouchIfNeeded(now: TimeInterval) {
        if let touchEndsAt, now >= touchEndsAt {
            self.touchEndsAt = nil
            state.playLoop(mode.loopAnimation)
        }
    }

    private func chooseAction(now: TimeInterval, world: ShimejiWorld, support: ShimejiWorld.Surface) {
        if Int.random(in: 0..<3) == 0 {
            enterWalking(targetX: world.randomOriginX(bodyFrame: bodyFrame()), on: support)
        } else {
            enterIdle(now: now, on: support)
        }
    }

    private func enterIdle(now: TimeInterval, on surface: ShimejiWorld.Surface) {
        let animation = idleAnimation(on: surface)
        position.y = world.originY(on: surface, bodyFrame: bodyFrame())
        enterIdle(now: now, animation: animation)
    }

    private func enterIdle(now: TimeInterval, animation: String) {
        state.playLoop(animation)
        mode = .idle(until: now + idleDuration(), animation: animation)
    }

    private func enterWalking(targetX: CGFloat, on support: ShimejiWorld.Surface) {
        position.y = world.originY(on: support, bodyFrame: bodyFrame())
        enterWalking(targetX: targetX, animation: "walk")
    }

    private func enterWalking(targetX: CGFloat, animation: String) {
        state.pose.flipped = targetX < position.x
        state.playLoop(animation)
        mode = .walking(targetX: targetX, animation: animation)
    }

    private func enterFalling(initialVelocity: CGFloat) {
        velocity = CGVector(dx: 0, dy: initialVelocity)
        state.playLoop("hang")
        mode = .falling
    }

    private func enterDragging() {
        touchEndsAt = nil
        state.playLoop("hang")
        mode = .dragging
    }

    private func updateDragPosition(to mouse: CGPoint) {
        position = dragAnchor!.windowOrigin(for: mouse, bodyFrame: bodyFrame())
        window.setFrameOrigin(position)
    }

    private func land(on surface: ShimejiWorld.Surface, now: TimeInterval) {
        velocity = .zero
        let animation = idleAnimation(on: surface)
        let targetY = world.originY(on: surface, bodyFrame: bodyFrame())
        touchEndsAt = nil
        state.play("drop", loop: false)
        mode = .dropping(startY: position.y, endY: targetY, elapsed: 0, duration: state.animationDuration("drop"), animation: animation)
    }

    private func resumeAfterMenu(now: TimeInterval) {
        switch modeBeforeMenu {
        case .idle(_, let animation):
            enterIdle(now: now, animation: animation)
        case .walking(let targetX, let animation):
            enterWalking(targetX: targetX, animation: animation)
        case .falling:
            enterFalling(initialVelocity: velocity.dy)
        case .dropping(_, _, _, _, let animation):
            enterIdle(now: now, animation: animation)
        case .dragging, .menu:
            enterIdle(now: now, animation: "idle")
        }
    }

    private func idleAnimation(on surface: ShimejiWorld.Surface) -> String {
        if surface.kind == .windowTop && Int.random(in: 0..<3) == 0 {
            return "sit"
        }
        return "idle"
    }

    private func currentWorld(now: TimeInterval) -> ShimejiWorld {
        if now - worldRefreshedAt > 0.25 {
            let current = ShimejiWorld.current()
            if !current.hasSameGeometry(as: world) {
                world = current
            }
            worldRefreshedAt = now
        }
        return world
    }

    private func bodyFrame() -> CGRect {
        spriteFrame
    }

    private func idleDuration() -> TimeInterval {
        Double.random(in: 20...60)
    }

    private func landingIdleDuration() -> TimeInterval {
        Double.random(in: 4...8)
    }

    private func updateMousePassthrough() {
        let point = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        window.ignoresMouseEvents = !hitTester.contains(point)
    }

    private static func windowSize(for image: NSImage, spriteHeight: Double, renderScale: Double) -> CGSize {
        let visualWidth = image.size.width * spriteHeight / image.size.height
        let side = spriteHeight * renderScale
        return CGSize(width: max(side, visualWidth * renderScale), height: side)
    }

    private static func spriteFrame(for image: NSImage, spriteHeight: Double, windowSize: CGSize) -> CGRect {
        let scale = spriteHeight / image.size.height
        let size = CGSize(width: image.size.width * scale, height: spriteHeight)
        return CGRect(x: (windowSize.width - size.width) / 2, y: SpineAnimationLayout.baseBottomInset, width: size.width, height: size.height)
    }
}

enum ShimejiDropMotion {
    static func y(start: CGFloat, end: CGFloat, elapsed: TimeInterval, duration: TimeInterval) -> CGFloat {
        start + (end - start) * CGFloat(elapsed / duration)
    }
}

enum ShimejiSpawn {
    static func position(near point: CGPoint, size: CGSize, screen: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x - size.width / 2, screen.minX), screen.maxX - size.width),
            y: min(max(point.y - size.height / 2, screen.minY), screen.maxY - size.height)
        )
    }
}

struct ShimejiDragAnchor {
    private let x: CGFloat
    private let y: CGFloat

    init(point: CGPoint, in bodyFrame: CGRect) {
        x = (point.x - bodyFrame.minX) / bodyFrame.width
        y = (point.y - bodyFrame.minY) / bodyFrame.height
    }

    func point(in bodyFrame: CGRect) -> CGPoint {
        CGPoint(x: bodyFrame.minX + bodyFrame.width * x, y: bodyFrame.minY + bodyFrame.height * y)
    }

    func windowOrigin(for mouse: CGPoint, bodyFrame: CGRect) -> CGPoint {
        let anchor = point(in: bodyFrame)
        return CGPoint(x: mouse.x - anchor.x, y: mouse.y - anchor.y)
    }
}

struct ShimejiView: View {
    @ObservedObject var state: ShimejiViewState
    let spriteHeight: CGFloat
    let renderSize: CGSize
    let hitTester: ShimejiHitTester

    var body: some View {
        SpineAnimationView(
            assets: state.spine,
            playback: state.playback,
            spriteHeight: spriteHeight,
            flipped: state.pose.flipped,
            hitTester: hitTester
        )
            .frame(width: renderSize.width, height: renderSize.height)
    }
}

final class ShimejiWindow: NSPanel {
    weak var shimeji: ShimejiController?

    override var canBecomeKey: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func mouseDown(with event: NSEvent) {
        if shimeji?.canInteract(with: event) == true {
            shimeji?.beginPress(at: event.locationInWindow)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if shimeji?.isPressed == true {
            shimeji?.drag(to: NSEvent.mouseLocation)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if shimeji?.isPressed == true {
            shimeji?.endPress()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if shimeji?.canInteract(with: event) == true {
            shimeji?.showMenu(event: event)
        }
    }
}
