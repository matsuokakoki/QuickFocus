import AppKit
import SwiftUI
import ServiceManagement
import FocusCore

enum PanelMode { case hidden, peek, setup, running, finished }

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
}

final class FocusPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct PanelContent: View {
    @ObservedObject var model: FocusModel
    var onOpen: () -> Void
    var onStart: () -> Void
    var onStop: () -> Void
    @FocusState private var taskFocused: Bool

    var body: some View {
        Group {
            switch model.mode {
            case .hidden, .peek:
                Button(action: onOpen) {
                    HStack(spacing: 8) {
                        Image(systemName: "timer").font(.system(size: 17, weight: .semibold))
                        Text("Focus").font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("タイマーを設定")
                .padding(3)
            case .setup:
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Focus", systemImage: "timer")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Button(action: onStop) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("閉じる")
                    }
                    TextField("何に集中する？", text: $model.task)
                        .textFieldStyle(.roundedBorder)
                        .focused($taskFocused)
                        .onSubmit { if model.isValid { onStart() } }
                    HStack(spacing: 8) {
                        TextField("25", text: $model.minutes)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 60)
                            .onSubmit { if model.isValid { onStart() } }
                            .accessibilityLabel("分数")
                        Text("分").foregroundStyle(.secondary)
                        Spacer()
                        Button("開始", action: onStart)
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.28, green: 0.48, blue: 0.95))
                            .disabled(!model.isValid)
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(15)
                .onAppear { taskFocused = true }
            case .running, .finished:
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .center) {
                        Text(FocusSession.displayTime(model.remaining))
                            .font(.system(size: 32, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .accessibilityLabel("残り \(model.remaining) 秒")
                        Spacer()
                        Button(action: onStop) {
                            Image(systemName: model.mode == .finished ? "checkmark" : "stop.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.13), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.mode == .finished ? "完了" : "停止")
                    }
                    Text(model.task)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView(value: model.progress)
                        .tint(model.mode == .finished ? .white : Color(red: 0.52, green: 0.71, blue: 1))
                        .accessibilityHidden(true)
                    if model.mode == .finished {
                        Text("時間切れ").font(.system(size: 11, weight: .medium))
                    }
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(model.mode == .finished
                      ? Color(red: 0.69, green: 0.13, blue: 0.22)
                      : Color(red: 0.12, green: 0.15, blue: 0.20).opacity(0.98))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        panel = FocusPanel(
            contentRect: NSRect(x: 0, y: 0, width: 116, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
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
        createMenu()
        poll = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.tick() }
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

    private func frameForMode(_ mode: PanelMode) -> NSRect {
        let area = (activeScreen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let size: NSSize
        switch mode {
        case .hidden, .peek: size = NSSize(width: 116, height: 44)
        case .setup: size = NSSize(width: 282, height: 150)
        case .running: size = NSSize(width: 255, height: 110)
        case .finished: size = NSSize(width: 255, height: 135)
        }
        return NSRect(x: area.minX + 10, y: area.minY + 10, width: size.width, height: size.height)
    }

    private func show(_ mode: PanelMode, animate: Bool = true) {
        let wasHidden = model.mode == .hidden
        let frame = frameForMode(mode)
        model.mode = mode
        if wasHidden {
            panel.setFrame(frame.offsetBy(dx: -10, dy: -10), display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                panel.animator().setFrame(frame, display: true)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.setFrame(frame, display: true)
            panel.alphaValue = 1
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
            let mouse = NSEvent.mouseLocation
            // Includes the path from the physical corner past the Dock to the pill.
            let hitArea = panel.frame.union(NSRect(x: activeScreen?.frame.minX ?? panel.frame.minX,
                                                   y: activeScreen?.frame.minY ?? panel.frame.minY,
                                                   width: 16, height: 16)).insetBy(dx: -20, dy: -20)
            if hitArea.contains(mouse) || corner != nil { lastNearPanel = now }
            if now.timeIntervalSince(lastNearPanel) > 0.85 {
                model.mode = .hidden
                panel.orderOut(nil)
                enteredCornerAt = nil
            }
        }
        if model.mode != .hidden {
            let desired = frameForMode(model.mode)
            // Avoid interfering with an in-flight transition. Only move on display changes.
            if abs(panel.frame.minX - desired.minX) > 15 || abs(panel.frame.minY - desired.minY) > 15 {
                panel.setFrameOrigin(desired.origin)
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
