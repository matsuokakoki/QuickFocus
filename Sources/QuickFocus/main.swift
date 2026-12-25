import AppKit
import SwiftUI
import ServiceManagement
import FocusCore

enum PanelMode: Equatable { case hidden, peek, setup, running, finished }

// A fixed transparent window lets the circle expand around the physical
// display corner without macOS moving an off-screen window back inside.
struct CornerGeometry {
    static let side: CGFloat = 365

    let radius: CGFloat
    let center: CGPoint // Measured from the screen's bottom-left corner.

    init(_ mode: PanelMode) {
        switch mode {
        case .hidden:
            radius = 1
            center = .zero
        case .peek:
            radius = 91
            center = .zero
        case .setup:
            radius = 234
            center = CGPoint(x: 80, y: 78)
        case .running, .finished:
            radius = 186
            center = CGPoint(x: 51, y: 48)
        }
    }

    var viewCenter: CGPoint {
        CGPoint(x: center.x, y: Self.side - center.y)
    }

    func contains(_ point: CGPoint, extra: CGFloat = 0) -> Bool {
        hypot(point.x - center.x, point.y - center.y) <= radius + extra
    }
}

final class FocusModel: ObservableObject {
    @Published var mode: PanelMode = .hidden
    @Published var task = ""
    @Published var minutes = String(UserDefaults.standard.integer(forKey: "minutes") > 0
        ? UserDefaults.standard.integer(forKey: "minutes") : 25)
    @Published var remaining = 0
    @Published var progress = 0.0
    var session: FocusSession?

    var isValid: Bool {
        !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (1...720).contains(Int(minutes) ?? 0)
    }

    var selectedMinutes: Int { min(720, max(1, Int(minutes) ?? 25)) }

    func stepMinutes(by amount: Int) {
        minutes = String(min(720, max(1, selectedMinutes + amount)))
    }
}

final class FocusPanel: NSPanel {
    var onWheel: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onWheel?(event) == true { return }
        super.sendEvent(event)
    }
}

struct MinuteWheel: View {
    @ObservedObject var model: FocusModel
    var onStart: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            wheelNumber(model.selectedMinutes - 1)
            ZStack {
                TextField("25", text: $model.minutes)
                    .textFieldStyle(.plain)
                    .font(.system(size: 35, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(width: 78)
                    .onSubmit { if model.isValid { onStart() } }
                    .onMoveCommand { direction in
                        if direction == .up { model.stepMinutes(by: -1) }
                        if direction == .down { model.stepMinutes(by: 1) }
                    }
                    .accessibilityLabel("集中時間（分）")
                Text("分")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .offset(x: 51, y: 8)
            }
            wheelNumber(model.selectedMinutes + 1)
        }
        .frame(width: 132, height: 104)
        .accessibilityHint("分数は直接入力するか、上下にスクロールして変更")
    }

    private func wheelNumber(_ value: Int) -> some View {
        Button {
            model.stepMinutes(by: value - model.selectedMinutes)
        } label: {
            Text((1...720).contains(value) ? String(value) : " ")
                .font(.system(size: 16, weight: .regular, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.secondary.opacity(0.62))
                .frame(width: 88, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!(1...720).contains(value))
        .accessibilityLabel(value < model.selectedMinutes ? "1分減らす" : "1分増やす")
    }
}

struct PanelContent: View {
    @ObservedObject var model: FocusModel
    var onOpen: () -> Void
    var onStart: () -> Void
    var onStop: () -> Void
    @FocusState private var taskFocused: Bool

    private var geometry: CornerGeometry { CornerGeometry(model.mode) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            circleSurface
                .frame(width: geometry.radius * 2, height: geometry.radius * 2)
                .position(geometry.viewCenter)
                .animation(.spring(response: 0.38, dampingFraction: 0.85), value: model.mode)

            switch model.mode {
            case .hidden:
                EmptyView()
            case .peek:
                Button(action: onOpen) {
                    ZStack {
                        Color.clear
                        Image(systemName: "timer")
                            .font(.system(size: 25, weight: .medium))
                            .position(x: 33, y: 58)
                    }
                    .frame(width: 91, height: 91)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: 45.5, y: CornerGeometry.side - 45.5)
                .accessibilityLabel("集中タイマーを開く")
                .transition(.opacity)
            case .setup:
                setupContent
                    .transition(.opacity)
            case .running, .finished:
                runningContent
                    .transition(.opacity)
            }
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .clipped()
        .animation(.easeInOut(duration: 0.18), value: model.mode)
        .onExitCommand { onStop() }
    }

    private var circleSurface: some View {
        ZStack {
            Circle().fill(.regularMaterial)
            if model.mode == .finished {
                Circle().fill(Color(red: 0.82, green: 0.12, blue: 0.19).opacity(0.94))
            } else {
                Circle().fill(Color.primary.opacity(0.035))
            }
            Circle().strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 14, x: 0, y: 3)
        .allowsHitTesting(false)
    }

    private var setupContent: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onStop) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 27, height: 27)
                    .background(Color.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .position(x: 207, y: 115)
            .accessibilityLabel("閉じる")

            TextField("何に集中する？", text: $model.task)
                .textFieldStyle(.plain)
                .font(.system(size: 19, weight: .medium))
                .multilineTextAlignment(.center)
                .focused($taskFocused)
                .frame(width: 198)
                .onSubmit { if model.isValid { onStart() } }
                .position(x: 125, y: 152)

            MinuteWheel(model: model, onStart: onStart)
                .position(x: 125, y: 223)

            Button(action: onStart) {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill").font(.system(size: 11, weight: .semibold))
                    Text("開始").font(.system(size: 14, weight: .medium))
                }
                .frame(width: 116, height: 34)
                .background(Color.primary.opacity(0.11), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .opacity(model.isValid ? 1 : 0.40)
            .disabled(!model.isValid)
            .position(x: 125, y: 301)
            .accessibilityLabel("集中タイマーを開始")
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if model.mode == .setup { taskFocused = true }
            }
        }
    }

    private var runningContent: some View {
        ZStack(alignment: .topLeading) {
            Text(FocusSession.displayTime(model.remaining))
                .font(.system(size: 37, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: 190)
                .position(x: 109, y: 183)
                .accessibilityLabel("残り \(model.remaining) 秒")

            Text(model.task)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 171)
                .position(x: 109, y: 226)

            if model.mode == .finished {
                Text("時間切れ")
                    .font(.system(size: 11, weight: .medium))
                    .position(x: 109, y: 253)
            }

            Button(action: onStop) {
                Image(systemName: model.mode == .finished ? "checkmark" : "stop.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .position(x: 109, y: 294)
            .accessibilityLabel(model.mode == .finished ? "完了" : "停止")
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .foregroundStyle(model.mode == .finished ? Color.white : Color.primary)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = FocusModel()
    private var panel: FocusPanel!
    private var poll: Timer?
    private var activeScreen: NSScreen?
    private var enteredCornerAt: Date?
    private var lastNearPanel = Date.distantPast
    private var needsCornerExit = false
    private var statusItem: NSStatusItem!
    private var loginItem: NSMenuItem!
    private var scrollAccumulator: CGFloat = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        panel = FocusPanel(
            contentRect: NSRect(x: 0, y: 0, width: CornerGeometry.side, height: CornerGeometry.side),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // The opaque part sits at the physical corner, even when the Dock is visible.
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: PanelContent(
            model: model,
            onOpen: { [weak self] in self?.openSetup() },
            onStart: { [weak self] in self?.start() },
            onStop: { [weak self] in self?.stop() }
        ))
        panel.onWheel = { [weak self] event in self?.handleWheel(event) ?? false }
        createMenu()
        poll = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in self?.tick() }
        if let poll { RunLoop.main.add(poll, forMode: .common) }
    }

    private func createMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "QuickFocus")
        let menu = NSMenu()
        menu.addItem(withTitle: "タイマーを開く", action: #selector(openFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: "停止 / 閉じる", action: #selector(stop), keyEquivalent: "")
        menu.addItem(.separator())
        loginItem = menu.addItem(withTitle: "ログイン時に起動", action: #selector(toggleLoginItem), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "QuickFocusを終了", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
        updateLoginItem()
    }

    @objc private func openFromMenu() {
        if model.mode == .running || model.mode == .finished {
            panel.orderFrontRegardless()
        } else {
            activeScreen = screenAtMouse() ?? NSScreen.main
            openSetup()
        }
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "ログイン項目を変更できませんでした"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        updateLoginItem()
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func updateLoginItem() {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on :
            (SMAppService.mainApp.status == .requiresApproval ? .mixed : .off)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func screenAtMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) }
    }

    private func cornerScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { screen in
            let rect = screen.frame
            return mouse.x >= rect.minX - 1 && mouse.x <= rect.minX + 12 &&
                mouse.y >= rect.minY - 1 && mouse.y <= rect.minY + 12
        }
    }

    private func cornerFrame() -> NSRect {
        let area = (activeScreen ?? NSScreen.main ?? NSScreen.screens[0]).frame
        return NSRect(x: area.minX, y: area.minY,
                      width: CornerGeometry.side, height: CornerGeometry.side)
    }

    private func localMouse() -> CGPoint {
        let mouse = NSEvent.mouseLocation
        return CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
    }

    private func handleWheel(_ event: NSEvent) -> Bool {
        guard model.mode == .setup else { return false }
        // Match the minute wheel's visible 132×104 pt SwiftUI area.
        let point = event.locationInWindow
        let wheel = CGRect(x: 59, y: CornerGeometry.side - 275, width: 132, height: 104)
        guard wheel.contains(point) else { return false }
        if event.hasPreciseScrollingDeltas {
            scrollAccumulator += event.scrollingDeltaY
            let steps = Int(scrollAccumulator / 12)
            if steps != 0 {
                model.stepMinutes(by: -steps)
                scrollAccumulator -= CGFloat(steps) * 12
            }
            if event.phase == .ended || event.phase == .cancelled ||
                event.momentumPhase == .ended { scrollAccumulator = 0 }
        } else if event.scrollingDeltaY != 0 {
            model.stepMinutes(by: event.scrollingDeltaY > 0 ? -1 : 1)
        }
        return true
    }

    private func show(_ mode: PanelMode) {
        let wasHidden = model.mode == .hidden
        let frame = cornerFrame()
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if wasHidden {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        model.mode = mode
        panel.ignoresMouseEvents = !CornerGeometry(mode).contains(localMouse())
        if wasHidden {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                panel.animator().alphaValue = 1
            }
        }
    }

    private func openSetup() {
        guard model.mode == .hidden || model.mode == .peek else { return }
        if activeScreen == nil { activeScreen = screenAtMouse() ?? NSScreen.main }
        show(.setup)
        panel.makeKeyAndOrderFront(nil)
    }

    private func start() {
        guard let minutes = Int(model.minutes),
              let session = FocusSession(task: model.task, minutes: minutes) else { return }
        UserDefaults.standard.set(minutes, forKey: "minutes")
        model.task = session.task
        model.session = session
        model.remaining = session.remaining(at: Date())
        model.progress = 0
        show(.running)
        panel.resignKey()
    }

    @objc private func stop() {
        model.session = nil
        scrollAccumulator = 0
        model.task = ""
        model.mode = .hidden
        panel.orderOut(nil)
        enteredCornerAt = nil
        needsCornerExit = true
    }

    private func tick() {
        let now = Date()
        let corner = cornerScreen()
        if corner == nil { needsCornerExit = false }

        // Re-anchor if a monitor is unplugged or usable desktop bounds change.
        if let screen = activeScreen, !NSScreen.screens.contains(where: { $0 == screen }) {
            activeScreen = NSScreen.main
        }
        if model.mode == .running || model.mode == .finished {
            if let session = model.session {
                model.remaining = session.remaining(at: now)
                model.progress = session.progress(at: now)
                if model.remaining == 0 && model.mode != .finished { show(.finished) }
            }
        } else if model.mode == .hidden {
            if let corner, !needsCornerExit {
                if enteredCornerAt == nil { enteredCornerAt = now }
                if now.timeIntervalSince(enteredCornerAt ?? now) >= 0.20 {
                    activeScreen = corner
                    lastNearPanel = now
                    show(.peek)
                }
            } else {
                enteredCornerAt = nil
            }
        } else if model.mode == .peek {
            if CornerGeometry(.peek).contains(localMouse(), extra: 18) || corner != nil {
                lastNearPanel = now
            }
            if now.timeIntervalSince(lastNearPanel) > 0.42 {
                model.mode = .hidden
                panel.orderOut(nil)
                enteredCornerAt = nil
            }
        }
        if model.mode != .hidden {
            let desired = cornerFrame()
            if panel.frame != desired { panel.setFrame(desired, display: true) }
            // Transparent portions of the window must not block other apps.
            let inside = CornerGeometry(model.mode).contains(localMouse())
            panel.ignoresMouseEvents = !inside
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
