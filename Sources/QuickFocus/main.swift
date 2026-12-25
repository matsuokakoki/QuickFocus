import AppKit
import SwiftUI
import ServiceManagement
import FocusCore

enum PanelMode: Equatable { case hidden, peek, setup, editing, running, finished }

// A fixed transparent window lets the circle expand around the physical
// display corner without macOS moving an off-screen window back inside.
struct CornerGeometry {
    static let side: CGFloat = 365

    let radius: CGFloat
    let center: CGPoint // Measured from the screen's bottom-left corner.

    init(_ mode: PanelMode, expanded: Bool = false) {
        switch mode {
        case .hidden:
            radius = 1
            center = .zero
        case .peek:
            radius = 91
            center = .zero
        case .setup, .editing:
            radius = 234
            center = CGPoint(x: 80, y: 78)
        case .running, .finished:
            radius = expanded ? 186 : 104
            center = expanded ? CGPoint(x: 51, y: 48) : CGPoint(x: 26, y: 20)
        }
    }

    var viewCenter: CGPoint {
        CGPoint(x: center.x, y: Self.side - center.y)
    }

    func contains(_ point: CGPoint, extra: CGFloat = 0) -> Bool {
        guard point.x >= 0, point.y >= 0, point.x <= Self.side, point.y <= Self.side else { return false }
        return hypot(point.x - center.x, point.y - center.y) <= radius + extra
    }
}

final class FocusModel: ObservableObject {
    @Published var mode: PanelMode = .hidden
    @Published var task = ""
    @Published var minutes = String(UserDefaults.standard.integer(forKey: "minutes") > 0
        ? UserDefaults.standard.integer(forKey: "minutes") : 25)
    @Published var remaining = 0
    @Published var progress = 0.0
    @Published var expanded = false
    @Published var paused = false
    var isForm: Bool { mode == .setup || mode == .editing }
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
                    .accessibilityLabel("Focus duration in minutes")
                Text("min")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .offset(x: 51, y: 8)
            }
            wheelNumber(model.selectedMinutes + 1)
        }
        .frame(width: 132, height: 104)
        .accessibilityHint("Type a number or scroll to change the duration")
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
        .accessibilityLabel(value < model.selectedMinutes ? "Decrease by one minute" : "Increase by one minute")
    }
}

struct PanelContent: View {
    @ObservedObject var model: FocusModel
    var onOpen: () -> Void
    var onStart: () -> Void
    var onStop: () -> Void
    var onPause: () -> Void
    var onEdit: () -> Void
    var onCancel: () -> Void
    @FocusState private var taskFocused: Bool

    private var geometry: CornerGeometry { CornerGeometry(model.mode, expanded: model.expanded) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            circleSurface
                .frame(width: geometry.radius * 2, height: geometry.radius * 2)
                .position(geometry.viewCenter)
                .animation(.spring(response: 0.38, dampingFraction: 0.85), value: geometry.radius)
                .animation(.spring(response: 0.38, dampingFraction: 0.85), value: geometry.center)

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
                .accessibilityLabel("Open focus timer")
                .transition(.opacity)
            case .setup, .editing:
                setupContent
                    .transition(.opacity)
            case .running, .finished:
                if model.expanded {
                    runningContent.transition(.opacity)
                } else {
                    compactContent.transition(.opacity)
                }
            }
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .clipped()
        .animation(.easeInOut(duration: 0.18), value: model.mode)
        .animation(.easeInOut(duration: 0.18), value: model.expanded)
        .onExitCommand { if model.isForm { onCancel() } }
    }

    private var isCompact: Bool {
        (model.mode == .running || model.mode == .finished) && !model.expanded
    }

    private var circleSurface: some View {
        ZStack {
            // System blur with a very thin, translucent glass treatment.
            Circle().fill(.ultraThinMaterial)
                .opacity(isCompact ? 0.57 : 0.86)
            if model.mode == .finished {
                Circle().fill(Color(red: 0.89, green: 0.12, blue: 0.21)
                    .opacity(isCompact ? 0.48 : 0.72))
            } else {
                Circle().fill(Color.primary.opacity(isCompact ? 0.018 : 0.045))
            }
            Circle().strokeBorder(
                LinearGradient(colors: [
                    Color.white.opacity(0.48),
                    Color.white.opacity(0.05),
                    Color.primary.opacity(0.12)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(isCompact ? 0.065 : 0.12), radius: isCompact ? 5 : 12, x: 0, y: 2)
        .allowsHitTesting(false)
    }

    private var setupContent: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 27, height: 27)
                    .background(Color.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .position(x: 207, y: 115)
            .accessibilityLabel("Close")

            Text("For the next")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(.secondary)
                .position(x: 125, y: 120)

            MinuteWheel(model: model, onStart: onStart)
                .position(x: 125, y: 185)

            TextField("What to do", text: $model.task)
                .textFieldStyle(.plain)
                .font(.system(size: 19, weight: .medium))
                .multilineTextAlignment(.center)
                .focused($taskFocused)
                .frame(width: 198)
                .onSubmit { if model.isValid { onStart() } }
                .position(x: 125, y: 253)

            Button(action: onStart) {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill").font(.system(size: 11, weight: .semibold))
                    Text(model.mode == .editing ? "Resume" : "Start")
                        .font(.system(size: 14, weight: .medium))
                }
                .frame(width: 116, height: 34)
                .background(Color.primary.opacity(0.11), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .opacity(model.isValid ? 1 : 0.40)
            .disabled(!model.isValid)
            .position(x: 125, y: 301)
            .accessibilityLabel(model.mode == .editing ? "Resume focus timer" : "Start focus timer")
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if model.isForm { taskFocused = true }
            }
        }
    }

    private var compactContent: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 3) {
                if model.paused && model.mode != .finished {
                    Image(systemName: "pause.fill").font(.system(size: 8, weight: .semibold))
                }
                Text(FocusSession.displayTime(model.remaining))
                    .font(.system(size: 23, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.60)
            }
            .frame(width: 105)
            .position(x: 59, y: 299)
            .accessibilityLabel("\(model.remaining) seconds remaining")

            Text(model.task)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 108)
                .position(x: 59, y: 327)
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .foregroundStyle(Color.primary)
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
                .accessibilityLabel("\(model.remaining) seconds remaining")

            Text(model.task)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 171)
                .position(x: 109, y: 226)

            if model.mode == .finished {
                Text("Time's up")
                    .font(.system(size: 11, weight: .medium))
                    .position(x: 109, y: 253)
                controlButton("checkmark", label: "Done", action: onStop)
                    .position(x: 109, y: 294)
            } else {
                if model.paused {
                    Text("Paused")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .position(x: 109, y: 253)
                }
                HStack(spacing: 11) {
                    controlButton(model.paused ? "play.fill" : "pause.fill",
                                  label: model.paused ? "Resume" : "Pause", action: onPause)
                    controlButton("pencil", label: "Edit", action: onEdit)
                    controlButton("stop.fill", label: "End", action: onStop)
                }
                .position(x: 109, y: 294)
            }
        }
        .frame(width: CornerGeometry.side, height: CornerGeometry.side)
        .foregroundStyle(Color.primary)
    }

    private func controlButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 38, height: 38)
                .background(Color.primary.opacity(0.10), in: Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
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
    private var holdCompactUntilExit = false
    private var previousMinutes = ""
    private var initialEditMinutes = 0
    private var wasPausedBeforeEdit = false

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
            onStop: { [weak self] in self?.stop() },
            onPause: { [weak self] in self?.togglePause() },
            onEdit: { [weak self] in self?.edit() },
            onCancel: { [weak self] in self?.cancelForm() }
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
        menu.addItem(withTitle: "Open Timer", action: #selector(openFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: "End / Close", action: #selector(stop), keyEquivalent: "")
        menu.addItem(.separator())
        loginItem = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLoginItem), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit QuickFocus", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
        updateLoginItem()
    }

    @objc private func openFromMenu() {
        if model.mode == .running || model.mode == .finished {
            model.expanded = true
            lastNearPanel = Date().addingTimeInterval(2)
            holdCompactUntilExit = false
            panel.orderFrontRegardless()
        } else if model.mode == .editing || model.mode == .setup {
            panel.makeKeyAndOrderFront(nil)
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
            alert.messageText = "Could not update login item"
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
        guard model.isForm else { return false }
        // Match the minute wheel's visible 132×104 pt SwiftUI area.
        let point = event.locationInWindow
        let wheel = CGRect(x: 59, y: CornerGeometry.side - 237, width: 132, height: 104)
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
        panel.ignoresMouseEvents = !CornerGeometry(mode, expanded: model.expanded).contains(localMouse())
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
        guard model.isValid, let minutes = Int(model.minutes) else { return }
        let isEdit = model.mode == .editing
        let seconds = isEdit && minutes == initialEditMinutes ? model.remaining : minutes * 60
        guard let session = FocusSession(task: model.task, seconds: seconds) else { return }
        UserDefaults.standard.set(minutes, forKey: "minutes")
        model.task = session.task
        model.session = session
        model.remaining = session.remaining(at: Date())
        model.progress = 0
        model.paused = false
        model.expanded = false
        holdCompactUntilExit = true
        show(.running)
        panel.resignKey()
    }

    private func pauseCountdown() {
        guard !model.paused, let session = model.session else { return }
        model.remaining = session.remaining(at: Date())
        if model.remaining == 0 {
            show(.finished)
            return
        }
        model.paused = true
    }

    private func resumeCountdown() {
        guard model.paused,
              let session = FocusSession(task: model.task, seconds: model.remaining) else { return }
        model.session = session
        model.paused = false
    }

    private func togglePause() {
        guard model.mode == .running else { return }
        if model.paused { resumeCountdown() } else { pauseCountdown() }
    }

    private func edit() {
        guard model.mode == .running else { return }
        wasPausedBeforeEdit = model.paused
        pauseCountdown()
        guard model.mode == .running, model.remaining > 0 else { return }
        previousMinutes = model.minutes
        initialEditMinutes = max(1, (model.remaining + 59) / 60)
        model.minutes = String(initialEditMinutes)
        scrollAccumulator = 0
        show(.editing)
        panel.makeKeyAndOrderFront(nil)
    }

    private func cancelForm() {
        guard model.mode == .editing else { stop(); return }
        model.task = model.session?.task ?? model.task
        model.minutes = previousMinutes
        if !wasPausedBeforeEdit { resumeCountdown() }
        model.expanded = true
        lastNearPanel = Date()
        show(.running)
        panel.resignKey()
    }

    @objc private func stop() {
        model.session = nil
        model.paused = false
        model.expanded = false
        holdCompactUntilExit = false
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
            if model.mode == .running && !model.paused, let session = model.session {
                let remaining = session.remaining(at: now)
                if model.remaining != remaining { model.remaining = remaining }
                if remaining == 0 {
                    model.paused = false
                    show(.finished)
                }
            }
            let mouse = localMouse()
            if holdCompactUntilExit {
                if !CornerGeometry(model.mode).contains(mouse, extra: 10) {
                    holdCompactUntilExit = false
                }
            } else if model.expanded {
                if CornerGeometry(model.mode, expanded: true).contains(mouse, extra: 12) {
                    lastNearPanel = now
                } else if now.timeIntervalSince(lastNearPanel) > 0.36 {
                    model.expanded = false
                }
            } else if CornerGeometry(model.mode).contains(mouse) {
                lastNearPanel = now
                model.expanded = true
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
            let inside = CornerGeometry(model.mode, expanded: model.expanded).contains(localMouse())
            panel.ignoresMouseEvents = !inside
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
