import AcceptanceCore
import AppKit
import CoreGraphics
import SwiftUI

@main
@MainActor
final class CodexAcceptanceApp: NSObject, NSApplicationDelegate {
    private let model = MenuModel()
    private let popover = NSPopover()
    private lazy var quickPanel = makeQuickPanel()
    private var quickPanelWindowID: CGWindowID?
    private var statusItem: NSStatusItem?
    private var watchTimer: Timer?
    private var checkingForChats = false
    private var newChats = NewChatDetector(startedAt: Int64(Date().timeIntervalSince1970.rounded(.up)))

    static func main() {
        let application = NSApplication.shared
        let delegate = CodexAcceptanceApp()
        withExtendedLifetime(delegate) {
            application.delegate = delegate
            application.run()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "Codex Acceptance")
        item.button?.toolTip = "Codex Acceptance"
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item

        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: AcceptanceMenu(model: model))
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(foregroundChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForNewChats() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
        DispatchQueue.main.async { self.showPopover() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        watchTimer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPopover()
        return false
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard !popover.isShown, let button = statusItem?.button else { return }
        quickPanel.orderOut(nil)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        Task { await model.refresh() }
    }

    @objc private func foregroundChanged(_ notification: Notification) {
        checkForNewChats()
    }

    private func checkForNewChats() {
        guard let application = activeCodex, !popover.isShown,
              let window = codexWindow(for: application) else {
            quickPanel.orderOut(nil)
            return
        }
        if quickPanel.isVisible {
            if quickPanelWindowID == window.id {
                positionQuickPanel(near: window.bounds)
            } else {
                quickPanel.orderOut(nil)
            }
        }
        guard !checkingForChats, !model.busy else { return }
        checkingForChats = true

        Task {
            defer { checkingForChats = false }
            guard let chats = await model.chatsForDetection(),
                  activeCodex?.processIdentifier == application.processIdentifier, !popover.isShown,
                  let currentWindow = codexWindow(for: application), currentWindow.id == window.id,
                  let chat = newChats.newest(in: chats, now: Int64(Date().timeIntervalSince1970)) else { return }
            presentQuickPanel(for: chat, in: currentWindow)
        }
    }

    private var activeCodex: NSRunningApplication? {
        guard let application = NSWorkspace.shared.frontmostApplication,
              application.bundleIdentifier == "com.openai.codex" else { return nil }
        return application
    }

    private func makeQuickPanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 324, height: 72),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Codex Acceptance"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        return panel
    }

    private func presentQuickPanel(for chat: CodexChat, in window: (id: CGWindowID, bounds: CGRect)) {
        quickPanelWindowID = window.id
        quickPanel.contentView = ClickThroughHostingView(rootView: NewChatPanel(
            model: model, chat: chat, dismiss: { [weak self] in self?.quickPanel.orderOut(nil) }
        ))
        positionQuickPanel(near: window.bounds)
        quickPanel.orderFrontRegardless()
    }

    private func codexWindow(for application: NSRunningApplication) -> (id: CGWindowID, bounds: CGRect)? {
        guard let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return windows.lazy.compactMap { item -> (CGWindowID, CGRect)? in
            guard item[kCGWindowOwnerPID as String] as? pid_t == application.processIdentifier,
                  item[kCGWindowLayer as String] as? Int == 0,
                  let id = item[kCGWindowNumber as String] as? CGWindowID,
                  let frame = item[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: frame as CFDictionary),
                  bounds.width >= 360, bounds.height >= 200 else { return nil }
            return (id, CGRect(x: bounds.minX, y: top - bounds.maxY, width: bounds.width, height: bounds.height))
        }.first
    }

    private func positionQuickPanel(near window: CGRect) {
        let midpoint = CGPoint(x: window.midX, y: window.midY)
        guard let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(midpoint) }) ?? NSScreen.main
        else { return }
        let visibleFrame = targetScreen.visibleFrame
        let preferredX = window.minX + 12
        let preferredTop = window.maxY - 51
        let size = quickPanel.frame.size
        quickPanel.setFrameOrigin(CGPoint(
            x: max(visibleFrame.minX, min(preferredX, visibleFrame.maxX - size.width)),
            y: max(visibleFrame.minY, min(preferredTop, visibleFrame.maxY) - size.height)
        ))
    }
}

private final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class MenuModel: ObservableObject {
    @Published private(set) var chats: [CodexChat] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var changingChatID: String?
    @Published private(set) var failure: CodexFailure?
    @Published private(set) var needsRefresh = false
    private let codex = LocalCodex()

    var busy: Bool { isRefreshing || changingChatID != nil }

    func refresh() async {
        guard !busy else { return }
        isRefreshing = true
        failure = nil
        defer { isRefreshing = false }

        do {
            chats = try await codex.recentChats()
            needsRefresh = false
        } catch {
            failure = error as? CodexFailure ?? .requestFailed
        }
    }

    func chatsForDetection() async -> [CodexChat]? {
        guard let latest = try? await codex.recentChats(stateOnly: true), !busy else { return nil }
        chats = latest
        return latest
    }

    func setAcceptance(_ accepted: Bool, for chat: CodexChat, in language: LabelLanguage) async {
        guard !busy, !needsRefresh else { return }
        changingChatID = chat.id
        failure = nil
        defer { changingChatID = nil }

        do {
            let updated = try await codex.setAcceptance(accepted, for: chat.id, in: language)
            if let index = chats.firstIndex(where: { $0.id == updated.id }) {
                chats[index] = updated
            }
        } catch {
            failure = error as? CodexFailure ?? .requestFailed
            if let current = try? await codex.recentChats() {
                chats = current
            } else {
                needsRefresh = true
            }
        }
    }

    func openChat(_ chat: CodexChat) {
        guard let link = URL(string: "codex://threads/\(chat.id)"), NSWorkspace.shared.open(link) else {
            failure = .openFailed
            return
        }
    }
}

private struct NewChatPanel: View {
    @ObservedObject var model: MenuModel
    let chat: CodexChat
    let dismiss: () -> Void
    @AppStorage("labelLanguage") private var language = LabelLanguage.systemDefault

    var body: some View {
        let current = model.chats.first { $0.id == chat.id } ?? chat
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(model.failure?.message(in: language) ?? language.text("新会话", "New chat"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if model.needsRefresh {
                    Button(language.text("刷新", "Refresh")) {
                        Task { await model.refresh() }
                    }
                    .controlSize(.mini)
                    .disabled(model.busy)
                }
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 23, height: 23)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language.text("关闭验收开关", "Dismiss acceptance switch"))
            }
            if let title = current.title {
                ChatRow(
                    chat: current, title: AcceptanceTitle(title), language: language,
                    isChanging: model.changingChatID == chat.id,
                    isDisabled: model.busy || model.needsRefresh,
                    onOpen: { model.openChat(current) }
                ) { accepted in
                    Task { await model.setAcceptance(accepted, for: current, in: language) }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 324, height: 72)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)) }
    }
}

private struct AcceptanceMenu: View {
    @ObservedObject var model: MenuModel
    @AppStorage("labelLanguage") private var language = LabelLanguage.systemDefault

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if let failure = model.failure {
                Text(failure.message(in: language))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)

                if !model.chats.isEmpty { Divider() }
            }

            if model.chats.isEmpty {
                if model.isRefreshing {
                    ProgressView().controlSize(.small).padding(16)
                } else if model.failure == nil {
                    Text(language.text("暂无本地 Codex 会话", "No local Codex chats"))
                        .foregroundStyle(.secondary)
                        .padding(16)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.chats) { chat in
                            if let title = chat.title {
                                ChatRow(
                                    chat: chat,
                                    title: AcceptanceTitle(title),
                                    language: language,
                                    isChanging: model.changingChatID == chat.id,
                                    isDisabled: model.busy || model.needsRefresh,
                                    onOpen: { model.openChat(chat) }
                                ) { accepted in
                                    Task { await model.setAcceptance(accepted, for: chat, in: language) }
                                }
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(height: min(328, CGFloat(model.chats.count * 43 + 16)))
            }

            Divider()
            footer
        }
        .frame(width: 370)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(language.text("Codex 验收", "Codex Acceptance"))
                .font(.headline)
            Spacer()
            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
            .accessibilityLabel(language.text("刷新聊天列表", "Refresh chats"))
            .help(language.text("刷新聊天列表", "Refresh chats"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var footer: some View {
        HStack {
            Picker(language.text("状态语言", "Label language"), selection: $language) {
                Text("中文").tag(LabelLanguage.chinese)
                Text("English").tag(LabelLanguage.english)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 132)
            .controlSize(.small)

            Spacer()

            Button(language.text("退出", "Quit")) {
                NSApplication.shared.terminate(nil)
            }
            .controlSize(.small)
            .keyboardShortcut("q", modifiers: .command)
            .disabled(model.busy)
        }
        .padding(10)
    }
}

private struct ChatRow: View {
    let chat: CodexChat
    let title: AcceptanceTitle
    let language: LabelLanguage
    let isChanging: Bool
    let isDisabled: Bool
    let onOpen: () -> Void
    let onChange: (Bool) -> Void

    private var titleText: String {
        title.original.isEmpty ? language.text("未命名的会话", "Untitled chat") : title.original
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                onChange(!title.accepted)
            } label: {
                HStack(spacing: 5) {
                    if isChanging {
                        ProgressView().controlSize(.mini).frame(width: 23, height: 14)
                    } else {
                        track
                    }
                    Text(language.label(accepted: title.accepted))
                        .font(.system(size: 11, weight: .semibold))
                        .fixedSize()
                }
                .frame(width: language == .chinese ? 94 : 126, height: 28, alignment: .leading)
                .padding(.horizontal, 7)
                .foregroundStyle(title.accepted ? Color.primary : Color.secondary)
                .background(Color.primary.opacity(title.accepted ? 0.14 : 0.065))
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDisabled || !chat.canRename)
            .accessibilityLabel(language.text("\(titleText)的验收状态", "Acceptance status for \(titleText)"))
            .accessibilityValue(language.label(accepted: title.accepted))
            .accessibilityHint(language.text("切换状态并更新 Codex 标题", "Toggle status and update the Codex title"))
            .help(acceptanceHelp)

            Button(action: onOpen) {
                Text(titleText)
                    .font(.callout)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(titleText)
        }
        .frame(minHeight: 41)
        .padding(.horizontal, 2)
    }

    private var acceptanceHelp: String {
        if !chat.canRename {
            return language.text("请先在 Codex 中给这个聊天命名", "Name this chat in Codex first")
        }
        return title.isMarked
            ? language.text("切换验收状态", "Toggle acceptance")
            : language.text("尚未标记，点击验收", "Unmarked. Click to accept.")
    }

    private var track: some View {
        ZStack(alignment: title.accepted ? .trailing : .leading) {
            Capsule()
                .fill(Color.primary.opacity(title.accepted ? 0.77 : 0.27))
            Circle()
                .fill(title.accepted ? Color(nsColor: .windowBackgroundColor) : Color(nsColor: .controlBackgroundColor))
                .frame(width: 10, height: 10)
                .padding(.horizontal, 2)
        }
        .frame(width: 23, height: 14)
        .accessibilityHidden(true)
    }
}

private extension LabelLanguage {
    static var systemDefault: LabelLanguage {
        Locale.preferredLanguages.first?.hasPrefix("zh") == true ? .chinese : .english
    }

    func text(_ chinese: String, _ english: String) -> String {
        self == .chinese ? chinese : english
    }
}

private extension CodexFailure {
    func message(in language: LabelLanguage) -> String {
        switch self {
        case .missingExecutable:
            language.text("找不到 Codex。请先安装 ChatGPT 桌面版或 Codex CLI。",
                          "Codex not found. Install ChatGPT for macOS or the Codex CLI.")
        case .timeout:
            language.text("Codex 响应超时。请刷新列表检查标题。",
                          "Codex timed out. Refresh to check the current title.")
        case .renameUnconfirmed:
            language.text("暂时无法确认新标题。请刷新列表。",
                          "The new title could not be verified. Refresh the list to check.")
        case .missingTitle:
            language.text("请先在 Codex 中给这个聊天命名。", "Name this chat in Codex first.")
        case .openFailed:
            language.text("macOS 未能打开该会话。请确认已安装 ChatGPT 桌面版。",
                          "macOS could not open the chat. Check that the desktop app is installed.")
        case .launchFailed, .invalidReply, .requestFailed:
            language.text("暂时无法读取或更新 Codex 聊天。请刷新后重试。",
                          "Could not read or update Codex chats. Refresh and try again.")
        }
    }
}
