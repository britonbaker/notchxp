import Defaults
import SwiftUI
import UniformTypeIdentifiers

// MARK: - AI App Detection

struct AIApp: Identifiable {
    let id: String // bundle identifier
    let name: String
    let icon: String // SF Symbol name
    let app: NSRunningApplication
}

private let knownAIApps: [(bundleID: String, name: String, icon: String)] = [
    ("com.microsoft.VSCode", "VS Code", "chevron.left.forwardslash.chevron.right"),
    ("com.todesktop.230313mzl4w4u92", "Cursor", "cursorarrow.rays"),
    ("com.apple.dt.Xcode", "Xcode", "hammer"),
    ("dev.warp.Warp-Stable", "Warp", "terminal"),
    ("com.googlecode.iterm2", "iTerm", "terminal"),
    ("com.apple.Terminal", "Terminal", "apple.terminal"),
    ("com.windsurf.windsurf", "Windsurf", "wind"),
]

private func detectRunningAIApps() -> [AIApp] {
    let running = NSWorkspace.shared.runningApplications
    var apps: [AIApp] = []
    for known in knownAIApps {
        if let app = running.first(where: { $0.bundleIdentifier == known.bundleID && !$0.isTerminated }) {
            apps.append(AIApp(id: known.bundleID, name: known.name, icon: known.icon, app: app))
        }
    }
    return apps
}

// MARK: - Thought Bubble Shape

struct ThoughtBubbleShape: InsettableShape {
    var cornerRadius: CGFloat = 16
    var tailOnRight: Bool = true
    var showTail: Bool = true
    var insetAmount: CGFloat = 0

    static let bigRadius: CGFloat = 9
    static let smallRadius: CGFloat = 2.53

    var tailHeight: CGFloat {
        showTail ? 18 : 0
    }

    func inset(by amount: CGFloat) -> ThoughtBubbleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let d = insetAmount
        let bubbleRect = CGRect(
            x: rect.minX + d, y: rect.minY + d,
            width: rect.width - d * 2,
            height: rect.height - tailHeight - d
        )

        var bubblePath = Path()
        bubblePath.addRoundedRect(in: bubbleRect,
                                  cornerSize: CGSize(width: cornerRadius, height: cornerRadius),
                                  style: .continuous)

        // Circles are rendered as animated overlays (AnimatedThoughtDots)
        return bubblePath
    }
}

// MARK: - Metaball Bubble Shape (unified glass shape with dots)

struct MetaballBubbleShape: Shape, Animatable {
    var cornerRadius: CGFloat = 16
    var tailOnRight: Bool = true
    var showTail: Bool = true
    var phase: CGFloat = 0 // 0.0 ... ∞, cycles through 5 dot slots

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    private struct Slot {
        let dx: CGFloat
        let dy: CGFloat
        let radius: CGFloat
    }

    private let slots: [Slot] = [
        Slot(dx: -18, dy: -34, radius: 0.5),   // tiny dot hidden inside bubble
        Slot(dx: -18, dy: -34, radius: 11),     // big circle hidden inside bubble
        Slot(dx: -8,  dy: -9,  radius: 9),      // partial overlap
        Slot(dx: 2,   dy: 2,   radius: 2.53),   // small separated (corner — keep here)
        Slot(dx: 8,   dy: 6,   radius: 0.5),    // pixel dot further out
    ]

    private var tailHeight: CGFloat {
        showTail ? 18 : 0
    }

    func path(in rect: CGRect) -> Path {
        let bubbleRect = CGRect(
            x: rect.minX, y: rect.minY,
            width: rect.width,
            height: rect.height - tailHeight
        )

        var path = Path()
        path.addRoundedRect(
            in: bubbleRect,
            cornerSize: CGSize(width: cornerRadius, height: cornerRadius),
            style: .continuous
        )

        // Anchor: bottom-right corner of the bubble body
        let anchorX = rect.width
        let anchorY = rect.height - tailHeight

        let wrappedPhase = phase.truncatingRemainder(dividingBy: 5)
        let floorPhase = Int(wrappedPhase) % 5
        let frac = wrappedPhase - CGFloat(Int(wrappedPhase))

        for dotIndex in 0..<5 {
            let fromSlot = slots[(dotIndex + floorPhase) % 5]
            let toSlot = slots[(dotIndex + floorPhase + 1) % 5]

            let dx = fromSlot.dx + (toSlot.dx - fromSlot.dx) * frac
            let dy = fromSlot.dy + (toSlot.dy - fromSlot.dy) * frac
            let r  = fromSlot.radius + (toSlot.radius - fromSlot.radius) * frac

            guard r > 0.4 else { continue }

            let center = CGPoint(x: anchorX + dx, y: anchorY + dy)

            // Add dot ellipse
            path.addEllipse(in: CGRect(
                x: center.x - r, y: center.y - r,
                width: r * 2, height: r * 2
            ))

            // Add organic bridge if dot is near the bubble edge
            addBridge(to: &path, bubbleRect: bubbleRect, dotCenter: center, dotRadius: r)
        }

        return path
    }

    private func addBridge(to path: inout Path, bubbleRect: CGRect, dotCenter: CGPoint, dotRadius: CGFloat) {
        // Skip bridges for small dots — they cause winding artifacts
        guard dotRadius > 4 else { return }

        let bridgeThreshold: CGFloat = 22

        // Nearest point on bubble rect edge
        let clampedX = min(max(dotCenter.x, bubbleRect.minX), bubbleRect.maxX)
        let clampedY = min(max(dotCenter.y, bubbleRect.minY), bubbleRect.maxY)
        let nearestEdge = CGPoint(x: clampedX, y: clampedY)

        let dx = dotCenter.x - nearestEdge.x
        let dy = dotCenter.y - nearestEdge.y
        let distance = sqrt(dx * dx + dy * dy)

        // Only bridge when dot is outside the bubble and within threshold
        guard distance > 1, distance < dotRadius + bridgeThreshold else { return }

        let angle = atan2(dy, dx)
        let perpAngle = angle + .pi / 2

        // Bridge narrows with distance
        let t = 1 - (distance / (dotRadius + bridgeThreshold))
        let bridgeHalf = dotRadius * t * 0.85

        guard bridgeHalf > 0.3 else { return }

        // Points on bubble edge
        let bA = CGPoint(
            x: nearestEdge.x + cos(perpAngle) * bridgeHalf,
            y: nearestEdge.y + sin(perpAngle) * bridgeHalf
        )
        let bB = CGPoint(
            x: nearestEdge.x - cos(perpAngle) * bridgeHalf,
            y: nearestEdge.y - sin(perpAngle) * bridgeHalf
        )

        // Points on dot circumference
        let dA = CGPoint(
            x: dotCenter.x - cos(angle) * dotRadius * 0.55 + cos(perpAngle) * dotRadius * 0.7,
            y: dotCenter.y - sin(angle) * dotRadius * 0.55 + sin(perpAngle) * dotRadius * 0.7
        )
        let dB = CGPoint(
            x: dotCenter.x - cos(angle) * dotRadius * 0.55 - cos(perpAngle) * dotRadius * 0.7,
            y: dotCenter.y - sin(angle) * dotRadius * 0.55 - sin(perpAngle) * dotRadius * 0.7
        )

        // Control points — pulled inward for the organic waist
        let midX = (nearestEdge.x + dotCenter.x) / 2
        let midY = (nearestEdge.y + dotCenter.y) / 2
        let waist = max(0.35, t * 0.7)

        let cpA = CGPoint(
            x: midX + cos(perpAngle) * bridgeHalf * waist,
            y: midY + sin(perpAngle) * bridgeHalf * waist
        )
        let cpB = CGPoint(
            x: midX - cos(perpAngle) * bridgeHalf * waist,
            y: midY - sin(perpAngle) * bridgeHalf * waist
        )

        var bridge = Path()
        bridge.move(to: bA)
        bridge.addQuadCurve(to: dA, control: cpA)
        bridge.addLine(to: dB)
        bridge.addQuadCurve(to: bB, control: cpB)
        bridge.closeSubpath()

        path.addPath(bridge)
    }
}

// MARK: - Cursor Helper

extension View {
    func pointerCursor() -> some View {
        self.onHover { hovering in
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}

// MARK: - Glass Helpers

extension View {
    @ViewBuilder
    func promptGlass(cornerRadius: CGFloat = 12) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else { self }
    }

    @ViewBuilder
    func metaballBubbleGlass(phase: CGFloat, tailOnRight: Bool = true, showTail: Bool = true, tint: Color? = nil) -> some View {
        let shape = MetaballBubbleShape(tailOnRight: tailOnRight, showTail: showTail, phase: phase)
        if #available(macOS 26, *) {
            if let tint {
                self
                    .padding(.bottom, showTail ? 18 : 0)
                    .glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                self
                    .padding(.bottom, showTail ? 18 : 0)
                    .glassEffect(.regular.interactive(), in: shape)
            }
        } else { self }
    }

    @ViewBuilder
    func thoughtBubbleGlass(tailOnRight: Bool = true, showTail: Bool = true, tint: Color? = nil) -> some View {
        let shape = ThoughtBubbleShape(tailOnRight: tailOnRight, showTail: showTail)
        if #available(macOS 26, *) {
            if let tint {
                self
                    .padding(.bottom, shape.tailHeight)
                    .glassEffect(.regular.tint(tint), in: shape)
            } else {
                self
                    .padding(.bottom, shape.tailHeight)
                    .glassEffect(.regular, in: shape)
            }
        } else { self }
    }
}

// MARK: - Clipboard History Item

struct ClipboardHistoryItem: Identifiable {
    let id = UUID()
    let text: String
    let copiedAt: Date
}

struct PendingAttachment: Identifiable {
    let id = UUID()
    let image: NSImage?       // Non-nil for images
    let sourceURL: URL?       // Original file URL (for non-images)
    let fileName: String      // Display name

    var isImage: Bool { image != nil }

    static func fromImage(_ image: NSImage) -> PendingAttachment {
        PendingAttachment(image: image, sourceURL: nil, fileName: "image.png")
    }

    static func fromFile(_ url: URL) -> PendingAttachment {
        let image = NSImage(contentsOf: url)
        let isImg = image != nil && UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        return PendingAttachment(
            image: isImg ? image : nil,
            sourceURL: url,
            fileName: url.lastPathComponent
        )
    }
}

// MARK: - Transparent TextEditor (no gray background on inactive window)

/// Modifier that finds the underlying NSTextView and disables its background drawing.
private struct ClearTextEditorBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear {
                disableTextViewBackgrounds()
                // Re-run after a short delay to catch late-created NSTextViews
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { disableTextViewBackgrounds() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { disableTextViewBackgrounds() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                disableTextViewBackgrounds()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                disableTextViewBackgrounds()
            }
    }

    private func disableTextViewBackgrounds() {
        DispatchQueue.main.async {
            for window in NSApp.windows {
                for textView in window.contentView?.allDescendants(ofType: NSTextView.self) ?? [] {
                    textView.drawsBackground = false
                    textView.enclosingScrollView?.drawsBackground = false
                }
            }
        }
    }
}

private extension NSView {
    func allDescendants<T: NSView>(ofType type: T.Type) -> [T] {
        var result: [T] = []
        for child in subviews {
            if let match = child as? T { result.append(match) }
            result.append(contentsOf: child.allDescendants(ofType: type))
        }
        return result
    }
}

// MARK: - Prompt Manager View

enum PromptTab: Hashable {
    case recent
    case saved
    case clipboardHistory
    case custom(UUID)

    var label: String {
        switch self {
        case .recent: return "Recent"
        case .saved: return "Saved"
        case .clipboardHistory: return "Clipboard"
        case .custom: return ""  // resolved from PromptList name
        }
    }

    var icon: String {
        switch self {
        case .recent: return "clock"
        case .saved: return "bookmark.fill"
        case .clipboardHistory: return "doc.on.clipboard"
        case .custom: return "folder.fill"
        }
    }
}

struct PromptManagerView: View {
    @EnvironmentObject var vm: DynamicIslandViewModel
    @StateObject private var speechManager = SpeechRecognitionManager()
    @Default(.savedPrompts) var savedPrompts
    @Default(.promptLists) var promptLists
    @State private var newPromptText: String = Defaults[.promptDraftText]
    @State private var expandedPromptId: UUID?
    @State private var editingPromptId: UUID?
    @State private var editText: String = ""
    @State private var searchText: String = ""
    @State private var runningAIApps: [AIApp] = []
    @State private var activeTab: PromptTab = .recent
    @State private var tabHoverId: PromptTab?
    @State private var isCreatingList: Bool = false
    @State private var newListName: String = ""
    @State private var renamingListId: UUID?
    @State private var renameText: String = ""
    @FocusState private var isInputFocused: Bool
    @FocusState private var isNewListFocused: Bool
    @FocusState private var isRenameFocused: Bool
    @State private var isSaveHovered: Bool = false
    // Metaball dot animation
    @State private var dotPhase: CGFloat = 0
    // Drop-morph animation state
    @State private var listTopFrame: CGRect = .zero
    @Default(.enableClipboardHistory) var enableClipboardHistory
    @State private var clipboardItems: [ClipboardHistoryItem] = []
    @State private var lastChangeCount: Int = 0
    @State private var clipboardTimer: Timer?
    // File attachments for the current input
    @State private var pendingAttachments: [PendingAttachment] = []
    @State private var isDropTarget: Bool = false
    @State private var micPulse: Bool = false
    @State private var isPolishing: Bool = false
    @State private var showingAPIKeyInput: Bool = false
    @State private var apiKeyInput: String = ""
    // Tracks the last transcription length so we only append new text
    @State private var lastTranscriptionLength: Int = 0
    private let coordinator = DynamicIslandViewCoordinator.shared

    private func startClipboardMonitoring() {
        lastChangeCount = NSPasteboard.general.changeCount
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            let currentCount = NSPasteboard.general.changeCount
            guard currentCount != lastChangeCount else { return }
            lastChangeCount = currentCount
            guard let text = NSPasteboard.general.string(forType: .string),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Avoid duplicating the most recent item
            if clipboardItems.first?.text == trimmed { return }
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                    clipboardItems.insert(ClipboardHistoryItem(text: trimmed, copiedAt: Date()), at: 0)
                    if clipboardItems.count > 50 {
                        clipboardItems = Array(clipboardItems.prefix(50))
                    }
                }
            }
        }
    }

    private func stopClipboardMonitoring() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
    }

    private var filteredPrompts: [PromptItem] {
        let tabFiltered = savedPrompts.filter { prompt in
            switch activeTab {
            case .recent: return !prompt.isSaved && prompt.listId == nil
            case .saved: return prompt.isSaved && prompt.listId == nil
            case .clipboardHistory: return false
            case .custom(let listId): return prompt.listId == listId
            }
        }
        let filtered: [PromptItem]
        if searchText.isEmpty {
            filtered = tabFiltered
        } else {
            let query = searchText.lowercased()
            filtered = tabFiltered.filter {
                $0.title.lowercased().contains(query) || $0.content.lowercased().contains(query)
            }
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.createdDate > rhs.createdDate
        }
    }

    private var recentCount: Int { savedPrompts.filter { !$0.isSaved && $0.listId == nil }.count }
    private var savedCount: Int { savedPrompts.filter { $0.isSaved && $0.listId == nil }.count }

    private func listCount(_ listId: UUID) -> Int {
        savedPrompts.filter { $0.listId == listId }.count
    }

    private var idealHeight: CGFloat {
        // input(100 text + 40 buttons + 33 bubble tail) + tabs(30) + spacing(30) + padding(12)
        let overhead: CGFloat = 245

        // Use total saved prompts count (not filtered) so height stays stable across tabs
        let totalItems = max(savedPrompts.count, clipboardItems.count)
        let contentHeight: CGFloat
        if totalItems == 0 {
            contentHeight = 100
        } else {
            contentHeight = CGFloat(min(totalItems, 5)) * 76 + 12
        }

        let total = overhead + contentHeight
        let screenMax = (NSScreen.main?.visibleFrame.height ?? 800) * 0.55
        return min(max(total, 400), screenMax)
    }

    var body: some View {
        VStack(spacing: 10) {
            inputRow
            tabPicker

            if activeTab == .clipboardHistory {
                if clipboardItems.isEmpty {
                    emptyState
                } else {
                    clipboardList
                }
            } else if filteredPrompts.isEmpty && newPromptText.isEmpty && searchText.isEmpty {
                emptyState
            } else if filteredPrompts.isEmpty && !searchText.isEmpty {
                noResultsState
            } else {
                promptList
            }
        }
        .coordinateSpace(.named("promptManager"))

        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 4)
        .onAppear {
            newPromptText = Defaults[.promptDraftText]
            runningAIApps = detectRunningAIApps()
            coordinator.promptPreferredHeight = idealHeight
            // Focus immediately so the TextEditor is active on open
            NSApp.activate(ignoringOtherApps: true)
            NSApp.keyWindow?.makeKey()
            isInputFocused = true
            // Retry focus after a beat in case the window wasn't ready
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.keyWindow?.makeKey()
                isInputFocused = true
            }
            if enableClipboardHistory { startClipboardMonitoring() }
        }
        .onDisappear {
            Defaults[.promptDraftText] = newPromptText
            stopClipboardMonitoring()
        }
        .onChange(of: enableClipboardHistory) { _, enabled in
            if enabled {
                startClipboardMonitoring()
            } else {
                stopClipboardMonitoring()
                if activeTab == .clipboardHistory { activeTab = .recent }
            }
        }
        .onChange(of: savedPrompts) { _, _ in coordinator.promptPreferredHeight = idealHeight }
        .onChange(of: promptLists) { _, _ in coordinator.promptPreferredHeight = idealHeight }
        .onChange(of: activeTab) { _, _ in tabHoverId = nil }
        .onChange(of: activeTab) { _, _ in
            coordinator.promptPreferredHeight = idealHeight

        }
        .onChange(of: searchText) { _, _ in coordinator.promptPreferredHeight = idealHeight }
        .onChange(of: vm.notchState) { _, newState in
            if newState == .open {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.keyWindow?.makeKey()
                    isInputFocused = true
                }
            } else {
                // Persist draft and stop dictation when notch closes
                Defaults[.promptDraftText] = newPromptText
                if speechManager.isListening {
                    speechManager.stopListening()
                }
            }
        }
        .onChange(of: speechManager.isListening) { _, listening in
            if listening {
                lastTranscriptionLength = 0
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                    micPulse = true
                }
            } else {
                withAnimation(.easeInOut(duration: 0.1)) {
                    micPulse = false
                }
            }
        }
        .onChange(of: speechManager.liveTranscription) { _, newTranscription in
            // Replace the live transcription portion in the text.
            // Clamp to avoid index-out-of-range if the recognizer revises to shorter text.
            let trimCount = min(lastTranscriptionLength, newPromptText.count)
            let prefix = String(newPromptText.dropLast(trimCount))
            newPromptText = prefix + newTranscription
            lastTranscriptionLength = newTranscription.count
        }
        .sheet(isPresented: $showingAPIKeyInput) {
            apiKeySheet
        }
        .modifier(ClearTextEditorBackground())
    }

    // MARK: - API Key Sheet

    private var apiKeySheet: some View {
        let provider = Defaults[.promptEnhanceProvider]
        return VStack(spacing: 16) {
            Text("Set \(provider.rawValue) API Key")
                .font(.headline)
            Text("Enter your API key to enable AI-powered prompt enhancement.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            SecureField("API Key", text: $apiKeyInput)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
                .onAppear {
                    switch provider {
                    case .openai: apiKeyInput = Defaults[.openaiApiKey]
                    case .claude: apiKeyInput = Defaults[.claudeApiKey]
                    }
                }

            Picker("Provider", selection: Binding(
                get: { Defaults[.promptEnhanceProvider] },
                set: { Defaults[.promptEnhanceProvider] = $0 }
            )) {
                ForEach(PromptEnhanceProvider.allCases) { p in
                    Text(p.rawValue).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 200)

            HStack(spacing: 12) {
                Button("Cancel") {
                    showingAPIKeyInput = false
                }
                Button("Save") {
                    switch Defaults[.promptEnhanceProvider] {
                    case .openai: Defaults[.openaiApiKey] = apiKeyInput
                    case .claude: Defaults[.claudeApiKey] = apiKeyInput
                    }
                    showingAPIKeyInput = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 400)
    }

    // MARK: - Tab Picker

    private var tabPicker: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    // Recent tab
                    tabButton(tab: .recent, label: "Recent", icon: "clock", count: recentCount)

                    // Saved tab
                    tabButton(tab: .saved, label: "Saved", icon: "bookmark.fill", count: savedCount)

                    // Clipboard history tab
                    if enableClipboardHistory {
                        tabButton(tab: .clipboardHistory, label: "Clipboard", icon: "doc.on.clipboard", count: clipboardItems.count)
                    }

                    // Custom lists
                    ForEach(promptLists) { list in
                        if renamingListId == list.id {
                            renameField(list: list)
                        } else {
                            tabButton(
                                tab: .custom(list.id),
                                label: list.name,
                                icon: "folder.fill",
                                count: listCount(list.id),
                                isCustomList: true,
                                listId: list.id
                            )
                        }
                    }

                    // New list inline field
                    if isCreatingList {
                        newListField
                    }

                    // "+" button
                    Button(action: {
                        withAnimation(.smooth(duration: 0.12)) {
                            isCreatingList = true
                            newListName = ""
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            isNewListFocused = true
                        }
                    }) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.35))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .pointerCursor()
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.05))
                    )
                    .help("New list")
                }
            }

            // Search on the right
            if savedPrompts.count > 3 {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.25))
                    TextField("Search...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.8))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(width: 120)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.06))
                )
            }
        }
        .padding(.horizontal, 14)
    }

    @ViewBuilder
    private func tabButton(
        tab: PromptTab,
        label: String,
        icon: String,
        count: Int,
        isCustomList: Bool = false,
        listId: UUID? = nil
    ) -> some View {
        let isActive = activeTab == tab
        Button(action: {
            withAnimation(.smooth(duration: 0.12)) { activeTab = tab }
        }) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.3))
                }
            }
            .foregroundColor(isActive ? .white.opacity(0.9) : .white.opacity(0.35))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(isActive ? 0.1 : (tabHoverId == tab ? 0.05 : 0)))
        )
        .onHover { hovering in
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            withAnimation(.easeInOut(duration: 0.1)) {
                tabHoverId = hovering ? tab : nil
            }
        }
        .contextMenu {
            if isCustomList, let listId {
                Button("Rename") {
                    if let list = promptLists.first(where: { $0.id == listId }) {
                        renameText = list.name
                        renamingListId = listId
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            isRenameFocused = true
                        }
                    }
                }
                Button("Delete List", role: .destructive) {
                    deleteList(listId)
                }
            }
        }
    }

    private var newListField: some View {
        TextField("List name", text: $newListName)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.white.opacity(0.9))
            .frame(width: 80)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
                    )
            )
            .focused($isNewListFocused)
            .onSubmit { commitNewList() }
            .onChange(of: isNewListFocused) { _, focused in
                if !focused { commitNewList() }
            }
    }

    @ViewBuilder
    private func renameField(list: PromptList) -> some View {
        TextField("List name", text: $renameText)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.white.opacity(0.9))
            .frame(width: 80)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
                    )
            )
            .focused($isRenameFocused)
            .onSubmit { commitRename(list) }
            .onChange(of: isRenameFocused) { _, focused in
                if !focused { commitRename(list) }
            }
    }

    // MARK: - Input Row

    private var inputRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $newPromptText)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.95))
                    .tint(.white)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 28)
                    .focused($isInputFocused)
                    .onKeyPress(.return, phases: .down) { keyPress in
                        if keyPress.modifiers.contains(.shift) {
                            return .ignored // let TextEditor insert newline
                        }
                        if hasInputContent {
                            saveNewPrompt()
                        }
                        return .handled
                    }

                if newPromptText.isEmpty {
                    Text("Write or paste a prompt...")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.35))
                        .padding(.horizontal, 21)
                        .padding(.top, 29)
                        .allowsHitTesting(false)
                }
            }
            .frame(minHeight: 100, maxHeight: 200)
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { isInputFocused = true }
            )

            // Pending attachment thumbnails
            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(pendingAttachments.enumerated()), id: \.offset) { index, attachment in
                            ZStack(alignment: .topTrailing) {
                                if let image = attachment.image {
                                    Image(nsImage: image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 52, height: 52)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                } else {
                                    // Non-image file icon
                                    VStack(spacing: 2) {
                                        Image(systemName: "doc.fill")
                                            .font(.system(size: 18))
                                            .foregroundColor(.white.opacity(0.7))
                                        Text(attachment.fileName.count > 8 ? String(attachment.fileName.prefix(6)) + "…" : attachment.fileName)
                                            .font(.system(size: 7))
                                            .foregroundColor(.white.opacity(0.5))
                                            .lineLimit(1)
                                    }
                                    .frame(width: 52, height: 52)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08)))
                                }

                                Button(action: { removePendingAttachment(at: index) }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundColor(.white.opacity(0.8))
                                        .background(Circle().fill(Color.black.opacity(0.5)))
                                }
                                .buttonStyle(.plain)
                                .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
            }

            HStack(spacing: 6) {
                // Attach file
                Button(action: { openFilePicker() }) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .help("Attach file")

                // Voice-to-text
                Button(action: { speechManager.toggleListening() }) {
                    Image(systemName: speechManager.isListening ? "mic.fill" : "mic")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(speechManager.isListening ? .red : .white.opacity(0.5))
                        .frame(width: 32, height: 32)
                        .background(
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(speechManager.isListening ? Color.red.opacity(0.15) : Color.white.opacity(0.06))
                                if speechManager.isListening {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.red.opacity(0.1))
                                        .scaleEffect(micPulse ? 1.4 : 1.0)
                                        .opacity(micPulse ? 0 : 0.5)
                                }
                            }
                        )
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .help(speechManager.isListening ? "Stop dictation" : "Start dictation")

                Spacer()

                if hasInputContent {
                    // Polish / enhance button — uses AI when API key is set
                    Button(action: { polishPrompt() }) {
                        HStack(spacing: 4) {
                            Image(systemName: isPolishing ? "sparkles" : "wand.and.stars")
                                .font(.system(size: 13, weight: .medium))
                            if PromptEnhancer.shared.isAvailable {
                                Text("AI")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.purple.opacity(0.9))
                            }
                        }
                        .foregroundColor(isPolishing ? .yellow : .white.opacity(0.5))
                        .frame(height: 32)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isPolishing ? Color.yellow.opacity(0.12) : Color.white.opacity(0.06))
                        )
                    }
                    .buttonStyle(.plain)
                    .pointerCursor()
                    .help(PromptEnhancer.shared.isAvailable
                          ? "Enhance with \(Defaults[.promptEnhanceProvider].rawValue)"
                          : "Polish prompt (local spell-check)")
                    .transition(.scale.combined(with: .opacity))
                    .disabled(isPolishing)
                    .contextMenu {
                        Section("Enhance Provider") {
                            ForEach(PromptEnhanceProvider.allCases) { provider in
                                Button {
                                    Defaults[.promptEnhanceProvider] = provider
                                } label: {
                                    HStack {
                                        Text(provider.rawValue)
                                        if Defaults[.promptEnhanceProvider] == provider {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        Section("API Key") {
                            Button("Set API Key…") {
                                showingAPIKeyInput = true
                            }
                        }
                    }

                    Button(action: { saveNewPrompt() }) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(isSaveHovered ? Color(red: 78/255, green: 64/255, blue: 194/255) : .white.opacity(0.7))
                            .frame(width: 32, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSaveHovered ? Color.white : Color.white.opacity(0.1))
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        withAnimation(.easeInOut(duration: 0.1)) { isSaveHovered = hovering }
                    }
                    .pointerCursor()
                    .help("Save prompt")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.12), value: hasInputContent)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.purple.opacity(isDropTarget ? 0.5 : 0), lineWidth: 2)
        )
        .onDrop(of: [UTType.image, UTType.fileURL], isTargeted: $isDropTarget) { providers in
            handleDrop(providers)
        }
        .metaballBubbleGlass(
            phase: dotPhase,
            showTail: true,
            tint: Color(red: 78/255, green: 64/255, blue: 194/255)
        )
        .clipShape(MetaballBubbleShape(tailOnRight: true, showTail: true, phase: dotPhase))
        .onAppear {
            withAnimation(.linear(duration: 7.5).repeatForever(autoreverses: false)) {
                dotPhase = 5
            }
        }
        .padding(.horizontal, 14)
    }

    // MARK: - Glass Action Button

    @ViewBuilder
    private func glassActionButton(
        icon: String,
        help: String,
        prominent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        if #available(macOS 26, *) {
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: prominent ? 18 : 14, weight: .medium))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.glass)
            .pointerCursor()
            .help(help)
        } else { EmptyView() }
    }

    // MARK: - Search Row

    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.25))
            TextField("Search prompts...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.8))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .promptGlass(cornerRadius: 8)
        .padding(.horizontal, 14)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        let (icon, title, subtitle): (String, String, String) = {
            switch activeTab {
            case .recent:
                return ("clock", "No recent prompts", "Add a prompt above — it copies then auto-clears")
            case .saved:
                return ("bookmark", "No saved prompts", "Tap the bookmark icon on a prompt to save it")
            case .clipboardHistory:
                return ("doc.on.clipboard", "No clipboard history", "Copy text to see it here")
            case .custom:
                return ("folder", "This list is empty", "Add a prompt above or move prompts here")
            }
        }()

        return VStack(spacing: 12) {
            // Anchor for ghost animation when list is empty
            Color.clear.frame(height: 0)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("promptManager")) }) { newValue in
                    if newValue != listTopFrame { listTopFrame = newValue }
                }
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 40, weight: .thin))
                .foregroundColor(.white.opacity(0.15))
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.35))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.2))
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var noResultsState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .thin))
                .foregroundColor(.white.opacity(0.15))
            Text("No matching prompts")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.3))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Prompt List

    private var promptList: some View {
        ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                // Invisible anchor to capture where the first card appears + scroll target
                Color.clear.frame(height: 0)
                    .id("listTop")
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("promptManager")) }) { newValue in
                        if newValue != listTopFrame { listTopFrame = newValue }
                    }

                ForEach(filteredPrompts) { prompt in
                    PromptCard(
                        prompt: prompt,
                        isExpanded: expandedPromptId == prompt.id,
                        isEditing: editingPromptId == prompt.id,
                        editText: editingPromptId == prompt.id ? $editText : .constant(""),
                        runningAIApps: runningAIApps,
                        availableLists: promptLists,
                        onTap: { toggleExpanded(prompt) },

                        onPin: { togglePin(prompt) },
                        onDelete: { deletePrompt(prompt) },
                        onEdit: { startEditing(prompt) },
                        onSaveEdit: { saveEdit(prompt) },
                        onCancelEdit: { cancelEdit() },
                        onSendToApp: { app in sendToApp(prompt, app: app) },
                        onToggleSave: { toggleSave(prompt) },
                        onMoveToList: { listId in moveToList(prompt, listId: listId) },
                        onRemoveImage: { fileName in removeImage(fileName, from: prompt) }
                    )
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity),
                            removal: .opacity
                        )
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
            .animation(.easeOut(duration: 0.15), value: filteredPrompts.map(\.id))
        }
        .onChange(of: savedPrompts.count) { _, _ in
            withAnimation {
                proxy.scrollTo("listTop", anchor: .top)
            }
        }
        } // ScrollViewReader
    }

    // MARK: - Clipboard List

    private var clipboardList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 8) {
                ForEach(clipboardItems) { item in
                    ClipboardCard(
                        item: item,
                        onCopy: {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item.text, forType: .string)
                        },
                        onDelete: {
                            withAnimation(.spring(response: 0.2, dampingFraction: 0.85)) {
                                clipboardItems.removeAll { $0.id == item.id }
                            }
                        }
                    )
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top)
                                .combined(with: .opacity)
                                .combined(with: .scale(scale: 0.95, anchor: .top)),
                            removal: .opacity
                        )
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Attachment Handling

    private var hasInputContent: Bool {
        !newPromptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty
    }

    @State private var isFilePickerOpen = false

    private func openFilePicker() {
        guard !isFilePickerOpen else { return }
        isFilePickerOpen = true

        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .pdf, .text, .sourceCode, .json, .xml, .html, .data]
        panel.level = .floating
        panel.begin { response in
            DispatchQueue.main.async {
                isFilePickerOpen = false
                guard response == .OK else { return }
                for url in panel.urls {
                    let attachment = PendingAttachment.fromFile(url)
                    withAnimation(.smooth(duration: 0.12)) {
                        pendingAttachments.append(attachment)
                    }
                }
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                    DispatchQueue.main.async {
                        if let data = item as? Data, let image = NSImage(data: data) {
                            withAnimation(.smooth(duration: 0.12)) {
                                pendingAttachments.append(.fromImage(image))
                            }
                        } else if let url = item as? URL, let image = NSImage(contentsOf: url) {
                            withAnimation(.smooth(duration: 0.12)) {
                                pendingAttachments.append(.fromImage(image))
                            }
                        }
                    }
                }
                handled = true
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let directURL = item as? URL {
                        url = directURL
                    } else if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else {
                        url = nil
                    }
                    if let url {
                        DispatchQueue.main.async {
                            let attachment = PendingAttachment.fromFile(url)
                            withAnimation(.smooth(duration: 0.12)) {
                                pendingAttachments.append(attachment)
                            }
                        }
                    }
                }
                handled = true
            }
        }
        return handled
    }

    private func removePendingAttachment(at index: Int) {
        _ = withAnimation(.smooth(duration: 0.12)) {
            pendingAttachments.remove(at: index)
        }
    }

    // MARK: - Polish Prompt

    private func polishPrompt() {
        let text = newPromptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isPolishing = true

        let enhancer = PromptEnhancer.shared
        if enhancer.isAvailable {
            // Use LLM-powered enhancement
            Task {
                do {
                    let enhanced = try await enhancer.enhance(text)
                    withAnimation(.smooth(duration: 0.12)) {
                        newPromptText = enhanced
                        isPolishing = false
                    }
                } catch {
                    // Fall back to local polish on API failure
                    let polished = Self.autoCorrectAndPolish(text)
                    withAnimation(.smooth(duration: 0.12)) {
                        newPromptText = polished
                        isPolishing = false
                    }
                }
            }
        } else {
            // No API key — use local spell-check polish
            DispatchQueue.global(qos: .userInitiated).async {
                let polished = Self.autoCorrectAndPolish(text)
                DispatchQueue.main.async {
                    withAnimation(.smooth(duration: 0.12)) {
                        newPromptText = polished
                        isPolishing = false
                    }
                }
            }
        }
    }

    /// Auto-correct spelling, fix grammar, clean up formatting
    private static func autoCorrectAndPolish(_ text: String) -> String {
        let checker = NSSpellChecker.shared
        let tag = NSSpellChecker.uniqueSpellDocumentTag()
        var result = text

        // 1. Auto-correct misspelled words
        var searchOffset = 0
        while searchOffset < (result as NSString).length {
            let misspelled = checker.checkSpelling(
                of: result,
                startingAt: searchOffset,
                language: nil,
                wrap: false,
                inSpellDocumentWithTag: tag,
                wordCount: nil
            )
            guard misspelled.location != NSNotFound else { break }

            if let correction = checker.correction(
                forWordRange: misspelled,
                in: result,
                language: checker.language(),
                inSpellDocumentWithTag: tag
            ) {
                result = (result as NSString).replacingCharacters(in: misspelled, with: correction)
                searchOffset = misspelled.location + (correction as NSString).length
            } else {
                searchOffset = misspelled.location + misspelled.length
            }
        }

        // 2. Collapse multiple spaces into one
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        // 3. Clean up line breaks (collapse 3+ newlines into 2)
        while result.contains("\n\n\n") {
            result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }

        // 4. Trim each line
        let lines = result.components(separatedBy: "\n")
        result = lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")

        // 5. Capitalize first letter of each sentence
        result = capitalizeSentences(result)

        // 6. Trim final result
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)

        NSSpellChecker.shared.closeSpellDocument(withTag: tag)
        return result
    }

    /// Capitalize the first letter after sentence-ending punctuation or newlines
    private static func capitalizeSentences(_ text: String) -> String {
        var chars = Array(text)
        var capitalizeNext = true

        for i in chars.indices {
            let c = chars[i]
            if capitalizeNext && c.isLetter {
                chars[i] = Character(c.uppercased())
                capitalizeNext = false
            } else if c == "." || c == "!" || c == "?" || c == "\n" {
                capitalizeNext = true
            } else if c != " " && c != "\t" {
                capitalizeNext = false
            }
        }
        return String(chars)
    }

    // MARK: - Actions

    private func saveNewPrompt() {
        let text = newPromptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pendingAttachments.isEmpty else { return }

        let title = String(text.prefix(while: { $0 != "\n" })).prefix(60)
        var prompt = PromptItem(
            title: String(title),
            content: text,
            createdDate: Date()
        )
        // Save attached files to disk
        for attachment in pendingAttachments {
            if let image = attachment.image {
                if let fileName = PromptImageManager.save(image: image, promptId: prompt.id) {
                    prompt.imageFileNames.append(fileName)
                }
            } else if let sourceURL = attachment.sourceURL {
                if let fileName = PromptImageManager.importFile(from: sourceURL, promptId: prompt.id) {
                    prompt.imageFileNames.append(fileName)
                }
            }
        }
        // If on a custom list tab, assign directly to that list
        if case .custom(let listId) = activeTab {
            prompt.listId = listId
            prompt.isSaved = true
        }

        // Clear input immediately
        newPromptText = ""
        Defaults[.promptDraftText] = ""
        pendingAttachments = []

        // Insert — declarative .animation on the VStack drives the transition
        savedPrompts.insert(prompt, at: 0)
    }

    private func copyPrompt(_ prompt: PromptItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        // Use setString for text — most compatible with Cmd+V paste
        if !prompt.content.isEmpty {
            pasteboard.setString(prompt.content, forType: .string)
        }
        // Add attachments as additional pasteboard items
        var images: [NSImage] = []
        var fileURLs: [NSURL] = []
        for fileName in prompt.imageFileNames {
            if PromptImageManager.isImageFile(fileName), let data = prompt.getImageData(named: fileName), let img = NSImage(data: data) {
                images.append(img)
            } else {
                let url = PromptItem.promptImageDirectory.appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: url.path) {
                    fileURLs.append(url as NSURL)
                }
            }
        }
        if !images.isEmpty {
            pasteboard.writeObjects(images)
        }
        if !fileURLs.isEmpty {
            pasteboard.writeObjects(fileURLs)
        }

        if let idx = savedPrompts.firstIndex(where: { $0.id == prompt.id }) {
            savedPrompts[idx].useCount += 1
            savedPrompts[idx].lastUsedDate = Date()
        }
    }

    private func toggleSave(_ prompt: PromptItem) {
        if let idx = savedPrompts.firstIndex(where: { $0.id == prompt.id }) {
            withAnimation(.smooth(duration: 0.12)) {
                savedPrompts[idx].isSaved.toggle()
            }
        }
    }

    private func togglePin(_ prompt: PromptItem) {
        if let idx = savedPrompts.firstIndex(where: { $0.id == prompt.id }) {
            withAnimation(.smooth(duration: 0.12)) {
                savedPrompts[idx].isPinned.toggle()
                expandedPromptId = nil
            }
        }
    }

    private func deletePrompt(_ prompt: PromptItem) {
        prompt.deleteImageFiles()
        withAnimation(.smooth(duration: 0.1)) {
            savedPrompts.removeAll { $0.id == prompt.id }
            if expandedPromptId == prompt.id { expandedPromptId = nil }
            if editingPromptId == prompt.id { editingPromptId = nil }
        }
    }

    private func removeImage(_ fileName: String, from prompt: PromptItem) {
        PromptImageManager.delete(fileName: fileName)
        if let idx = savedPrompts.firstIndex(where: { $0.id == prompt.id }) {
            withAnimation(.smooth(duration: 0.12)) {
                savedPrompts[idx].imageFileNames.removeAll { $0 == fileName }
            }
        }
    }

    private func toggleExpanded(_ prompt: PromptItem) {
        withAnimation(.smooth(duration: 0.1)) {
            if editingPromptId == prompt.id { return }
            expandedPromptId = expandedPromptId == prompt.id ? nil : prompt.id
        }
    }

    private func startEditing(_ prompt: PromptItem) {
        editingPromptId = prompt.id
        editText = prompt.content
        expandedPromptId = prompt.id
    }

    private func saveEdit(_ prompt: PromptItem) {
        let text = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !prompt.imageFileNames.isEmpty else { return }
        if let idx = savedPrompts.firstIndex(where: { $0.id == prompt.id }) {
            savedPrompts[idx].content = text
            savedPrompts[idx].title = String(text.prefix(while: { $0 != "\n" }).prefix(60))
        }
        editingPromptId = nil
    }

    private func cancelEdit() {
        editingPromptId = nil
        editText = ""
    }

    private func sendToApp(_ prompt: PromptItem, app: AIApp) {
        copyPrompt(prompt)

        // Close the notch so the target app can fully receive focus
        vm.close()

        // Activate after a brief delay to let the notch finish closing
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            app.app.activate()

            // Simulate Cmd+V after the app has had time to focus
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let source = CGEventSource(stateID: .combinedSessionState)
                let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true) // 'v' key
                keyDown?.flags = .maskCommand
                let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
                keyUp?.flags = .maskCommand
                keyDown?.post(tap: .cghidEventTap)
                keyUp?.post(tap: .cghidEventTap)
            }
        }

        // Optionally remove from list after sending
        if Defaults[.removePromptAfterSend] {
            withAnimation(.smooth(duration: 0.1)) {
                savedPrompts.removeAll { $0.id == prompt.id }
            }
        }
    }

    private func moveToList(_ prompt: PromptItem, listId: UUID?) {
        if let idx = savedPrompts.firstIndex(where: { $0.id == prompt.id }) {
            withAnimation(.smooth(duration: 0.12)) {
                savedPrompts[idx].listId = listId
                savedPrompts[idx].isSaved = true
            }
        }
    }

    // MARK: - List Management

    private func commitNewList() {
        let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
        isCreatingList = false
        guard !name.isEmpty else { return }
        let list = PromptList(name: name)
        withAnimation(.smooth(duration: 0.12)) {
            promptLists.append(list)
            activeTab = .custom(list.id)
        }
        newListName = ""
    }

    private func commitRename(_ list: PromptList) {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingListId = nil
        guard !name.isEmpty, let idx = promptLists.firstIndex(where: { $0.id == list.id }) else { return }
        promptLists[idx].name = name
        renameText = ""
    }

    private func deleteList(_ listId: UUID) {
        withAnimation(.smooth(duration: 0.12)) {
            // Move prompts in this list back to saved
            for i in savedPrompts.indices where savedPrompts[i].listId == listId {
                savedPrompts[i].listId = nil
                savedPrompts[i].isSaved = true
            }
            promptLists.removeAll { $0.id == listId }
            if case .custom(let id) = activeTab, id == listId {
                activeTab = .saved
            }
        }
    }
}

// MARK: - Clipboard Card

struct ClipboardCard: View {
    let item: ClipboardHistoryItem
    let onCopy: () -> Void
    let onDelete: () -> Void

    @State private var showCopied = false
    @State private var isCopyHovered = false
    @State private var isDeleteHovered = false
    @State private var isCardHovered = false

    private var relativeTime: String {
        let interval = Date().timeIntervalSince(item.copiedAt)
        if interval < 60 { return "just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        return "\(Int(interval / 86400))d ago"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(item.text)
                .font(.system(size: 12.5))
                .foregroundColor(.white.opacity(0.85))
                .lineSpacing(3)
                .lineLimit(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isCardHovered || showCopied {
                Button(action: {
                    onCopy()
                    withAnimation(.smooth(duration: 0.1)) { showCopied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        withAnimation { showCopied = false }
                    }
                }) {
                    Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(showCopied ? .green.opacity(0.7) : .white.opacity(0.5))
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(isCopyHovered ? 0.1 : 0))
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeInOut(duration: 0.1)) { isCopyHovered = hovering }
                }
                .pointerCursor()
                .help("Copy to clipboard")
                .transition(.opacity)

                Button(action: { onDelete() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.4))
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(isDeleteHovered ? 0.1 : 0))
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeInOut(duration: 0.1)) { isDeleteHovered = hovering }
                }
                .pointerCursor()
                .help("Remove")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(minHeight: 80, maxHeight: 180)
        .clipped()
        .promptGlass(cornerRadius: 14)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.smooth(duration: 0.1), value: isCardHovered)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) { isCardHovered = hovering }
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}

// MARK: - Prompt Card

struct PromptCard: View {
    let prompt: PromptItem
    let isExpanded: Bool
    let isEditing: Bool
    @Binding var editText: String
    let runningAIApps: [AIApp]
    let availableLists: [PromptList]
    let onTap: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    let onEdit: () -> Void
    let onSaveEdit: () -> Void
    let onCancelEdit: () -> Void
    let onSendToApp: (AIApp) -> Void
    let onToggleSave: () -> Void
    let onMoveToList: (UUID?) -> Void
    let onRemoveImage: (String) -> Void

    @EnvironmentObject var vm: DynamicIslandViewModel

    @State private var isSaveButtonHovered = false
    @State private var isCardHovered = false
    @State private var isStackHovered = false
    @State private var showAppPicker = false
    @State private var sentAppIds: Set<String> = []
    @State private var hoveredAppId: String?
    @FocusState private var isEditFocused: Bool

    private var relativeLastUsed: String? {
        guard let date = prompt.lastUsedDate else { return nil }
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        return "\(Int(interval / 86400))d ago"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                if prompt.isPinned && !isExpanded {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.4))
                }

                Text(prompt.content)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.85))
                    .lineSpacing(3)
                    .lineLimit(isExpanded ? nil : 4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Quick actions — visible on card hover
                if !isExpanded && (isCardHovered || showAppPicker) {
                    HStack(spacing: 2) {
                        appIconStack(apps: runningAIApps, onSelect: onSendToApp)

                        Button(action: { onToggleSave() }) {
                            Image(systemName: prompt.isSaved ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(prompt.isSaved ? .yellow.opacity(0.6) : .white.opacity(0.5))
                                .frame(width: 28, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.white.opacity(isSaveButtonHovered ? 0.1 : 0))
                                )
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.1)) { isSaveButtonHovered = hovering }
                        }
                        .pointerCursor()
                        .help(prompt.isSaved ? "Move to Recent" : "Save")
                    }
                    // Block card's onTapGesture from swallowing button taps
                    .onTapGesture {}
                    .transition(.opacity)
                }


            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(minHeight: isExpanded ? 0 : 80)

            // Attachment thumbnails
            if !prompt.imageFileNames.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(prompt.imageFileNames, id: \.self) { fileName in
                            ZStack(alignment: .topTrailing) {
                                if PromptImageManager.isImageFile(fileName), let image = prompt.getImage(named: fileName) {
                                    Image(nsImage: image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(
                                            width: isExpanded ? 80 : 36,
                                            height: isExpanded ? 80 : 36
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: isExpanded ? 8 : 4, style: .continuous))
                                } else {
                                    // Non-image file
                                    VStack(spacing: 2) {
                                        Image(systemName: "doc.fill")
                                            .font(.system(size: isExpanded ? 22 : 14))
                                            .foregroundColor(.white.opacity(0.7))
                                        if isExpanded {
                                            Text(fileName.count > 12 ? String(fileName.prefix(10)) + "…" : fileName)
                                                .font(.system(size: 8))
                                                .foregroundColor(.white.opacity(0.5))
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(
                                        width: isExpanded ? 80 : 36,
                                        height: isExpanded ? 80 : 36
                                    )
                                    .background(
                                        RoundedRectangle(cornerRadius: isExpanded ? 8 : 4, style: .continuous)
                                            .fill(Color.white.opacity(0.08))
                                    )
                                }

                                if isExpanded {
                                    Button(action: { onRemoveImage(fileName) }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundColor(.white.opacity(0.8))
                                            .background(Circle().fill(Color.black.opacity(0.5)))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                }
                .animation(.smooth(duration: 0.12), value: isExpanded)
            }

            // Expanded action bar
            if isExpanded {
                if isEditing {
                    editView
                } else {
                    actionBar
                }
            }
        }
        .animation(.smooth(duration: 0.1), value: isCardHovered)
        .frame(minHeight: isExpanded ? 0 : 80, maxHeight: isExpanded ? .none : 180)
        .clipped()
        .promptGlass(cornerRadius: 14)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { onTap() }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) { isCardHovered = hovering }
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onChange(of: showAppPicker) { _, isShowing in
            vm.isAppPickerPopoverActive = isShowing
        }
    }

    // MARK: - Action Bar

    private var actionBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 0.5)
                .padding(.horizontal, 10)

            HStack(spacing: 0) {
                // Saved / Pin indicators
                if prompt.isSaved {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.yellow.opacity(0.5))
                        .padding(.trailing, 2)
                }
                if prompt.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.yellow.opacity(0.6))
                        .padding(.trailing, 6)
                }

                // Metadata
                if let lastUsed = relativeLastUsed {
                    Text(lastUsed)
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.2))
                        .padding(.trailing, 4)
                }
                if prompt.useCount > 0 {
                    Text("\(prompt.useCount)x")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.2))
                }

                Spacer()

                // Send-to-app buttons
                appIconStack(apps: runningAIApps, onSelect: onSendToApp)

                // Edit
                cardActionButton(icon: "pencil", help: "Edit") { onEdit() }

                // Save / Unsave
                cardActionButton(
                    icon: prompt.isSaved ? "bookmark.slash" : "bookmark",
                    tint: prompt.isSaved ? .yellow.opacity(0.7) : nil,
                    help: prompt.isSaved ? "Move to Recent" : "Save"
                ) { onToggleSave() }

                // Move to list
                if !availableLists.isEmpty {
                    Menu {
                        if prompt.listId != nil {
                            Button("Saved (default)") { onMoveToList(nil) }
                            Divider()
                        }
                        ForEach(availableLists) { list in
                            if list.id != prompt.listId {
                                Button(list.name) { onMoveToList(list.id) }
                            }
                        }
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 28, height: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 28)
                    .help("Move to list")
                }

                // Pin / Unpin
                cardActionButton(
                    icon: prompt.isPinned ? "pin.slash" : "pin",
                    help: prompt.isPinned ? "Unpin" : "Pin"
                ) { onPin() }

                // Delete
                cardActionButton(icon: "trash", tint: .red.opacity(0.7), help: "Delete") {
                    onDelete()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Card Action Button

    @ViewBuilder
    private func cardActionButton(
        icon: String,
        tint: Color? = nil,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        if #available(macOS 26, *) {
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(tint)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glass)
            .pointerCursor()
            .help(help)
        } else { EmptyView() }
    }

    /// Overlapping app icon stack that opens a dropdown picker on click.
    @ViewBuilder
    private func appIconStack(apps: [AIApp], onSelect: @escaping (AIApp) -> Void) -> some View {
        if !apps.isEmpty {
            Button {
                sentAppIds = []
                showAppPicker.toggle()
            } label: {
                let visibleApps = Array(apps.prefix(3))
                let count = visibleApps.count
                HStack(spacing: 3) {
                    // Stacked overlapping icons — max 3 shown
                    ZStack {
                        ForEach(Array(visibleApps.enumerated().reversed()), id: \.element.id) { index, app in
                            Group {
                                if let nsImage = app.app.icon {
                                    Image(nsImage: nsImage)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                } else {
                                    Image(systemName: app.icon)
                                        .font(.system(size: 10, weight: .medium))
                                        .frame(width: 15, height: 15)
                                        .background(Color.white.opacity(0.1))
                                }
                            }
                            .frame(width: 15, height: 15)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Color.black.opacity(0.6), lineWidth: 0.5)
                            )
                            .shadow(color: .black.opacity(0.25), radius: 0.5, y: 0.5)
                            .offset(
                                x: CGFloat(index) * (isStackHovered ? 5 : 3),
                                y: CGFloat(index) * (isStackHovered ? 0 : -1.5)
                            )
                            .zIndex(Double(count - index))
                        }
                    }
                    .frame(
                        width: CGFloat(max(count - 1, 0)) * (isStackHovered ? 5 : 3) + 15,
                        height: 18,
                        alignment: .leading
                    )

                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundColor(.white.opacity(0.4))
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .animation(.easeInOut(duration: 0.12), value: isStackHovered)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isStackHovered = hovering
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .help("Send to app")
            .popover(isPresented: $showAppPicker, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(apps) { app in
                        Button {
                            onSelect(app)
                            withAnimation(.easeInOut(duration: 0.12)) {
                                sentAppIds.insert(app.id)
                            }
                            // Auto-dismiss after brief delay
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                showAppPicker = false
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if let nsImage = app.app.icon {
                                    Image(nsImage: nsImage)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 20, height: 20)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                } else {
                                    Image(systemName: app.icon)
                                        .frame(width: 20, height: 20)
                                }

                                Text(app.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(.primary)

                                Spacer()

                                Image(systemName: sentAppIds.contains(app.id) ? "checkmark.circle.fill" : "return")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(sentAppIds.contains(app.id) ? .green : .secondary)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(hoveredAppId == app.id ? Color.primary.opacity(0.1) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            hoveredAppId = hovering ? app.id : nil
                            if hovering {
                                NSCursor.pointingHand.push()
                            } else {
                                NSCursor.pop()
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                .frame(minWidth: 160)
            }
        }
    }

    // MARK: - Edit View

    private var editView: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $editText)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.9))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .focused($isEditFocused)

                if editText.isEmpty {
                    Text("Enter prompt text...")
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.2))
                        .padding(14)
                        .allowsHitTesting(false)
                }
            }
            .frame(minHeight: 80, maxHeight: 200)
            .promptGlass(cornerRadius: 10)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            // Dead-zone fix: background tap sets focus without intercepting TextEditor
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { isEditFocused = true }
            }
            .onAppear { isEditFocused = true }
            .padding(.horizontal, 10)

            HStack(spacing: 12) {
                editButton(label: "Save", icon: "checkmark", prominent: true) { onSaveEdit() }
                editButton(label: "Cancel", icon: "xmark", prominent: false) { onCancelEdit() }

                Spacer()

                Text("\(editText.count) chars")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.2))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .padding(.top, 4)
    }

    // MARK: - Edit Button

    @ViewBuilder
    private func editButton(
        label: String,
        icon: String,
        prominent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        if #available(macOS 26, *) {
            if prominent {
                Button(action: action) {
                    Label(label, systemImage: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.glassProminent)
            } else {
                Button(action: action) {
                    Label(label, systemImage: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.glass)
            }
        } else { EmptyView() }
    }
}
