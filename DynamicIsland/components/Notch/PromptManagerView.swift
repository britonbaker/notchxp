import Defaults
import SwiftUI
import UniformTypeIdentifiers
import AppKit
import Foundation

// MARK: - AI App Detection

struct AIApp: Identifiable {
    let id: String // bundle identifier
    let name: String
    let icon: String // SF Symbol name
    let app: NSRunningApplication
}

private let knownAIApps: [(bundleID: String, name: String, icon: String)] = [
    ("com.anthropic.claudefordesktop", "Claude", "brain.head.profile"),
    ("com.microsoft.VSCode", "VS Code", "chevron.left.forwardslash.chevron.right"),
    ("com.todesktop.230313mzl4w4u92", "Cursor", "cursorarrow.rays"),
    ("com.apple.dt.Xcode", "Xcode", "hammer"),
    ("dev.warp.Warp-Stable", "Warp", "terminal"),
    ("com.googlecode.iterm2", "iTerm", "terminal"),
    ("com.apple.Terminal", "Terminal", "apple.terminal"),
    ("com.windsurf.windsurf", "Windsurf", "wind"),
]

private func detectRunningAIApps() -> [AIApp] {
    // Multiple running processes can share a bundle ID (helpers, relaunch stubs),
    // so avoid `uniqueKeysWithValues` which traps on duplicate keys.
    var runningByBundleID: [String: NSRunningApplication] = [:]
    for app in NSWorkspace.shared.runningApplications {
        guard !app.isTerminated, let bundleID = app.bundleIdentifier else { continue }
        runningByBundleID[bundleID] = app
    }

    return knownAIApps.compactMap { known in
        guard let app = runningByBundleID[known.bundleID] else { return nil }
        return AIApp(id: known.bundleID, name: known.name, icon: known.icon, app: app)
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
        Slot(dx: 1,   dy: 1,   radius: 1.7),    // softer corner lobe
        Slot(dx: 6,   dy: 4,   radius: 0.3),    // suppress bright detached pixel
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

// MARK: - Cursor + Glass Helpers

extension View {
    func pointerCursor() -> some View {
        self.onHover { hovering in
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }

    @ViewBuilder
    func promptGlass(cornerRadius: CGFloat = 12) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self
        }
    }

    @ViewBuilder
    func metaballBubbleGlass(phase: CGFloat, tailOnRight: Bool = true, showTail: Bool = true, tint: Color? = nil) -> some View {
        let shape = MetaballBubbleShape(tailOnRight: tailOnRight, showTail: showTail, phase: phase)
        if #available(macOS 26, *) {
            if let tint {
                self
                    .glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                self
                    .glassEffect(.regular.interactive(), in: shape)
            }
        } else {
            self
        }
    }
}

// MARK: - Prompt Input Supporting Types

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

// MARK: - Depth Perspective Modifier

/// Applies a wheel-picker-style depth effect: cards further down the visible
/// scroll area appear to tilt away and shrink, like an iOS wheel picker.
private struct DepthPerspectiveModifier: ViewModifier {
    var isActive: Bool = true
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        // Keep top cards flat, then make lower cards fall off quickly.
        let deadZone: CGFloat = 0.88
        let normalized = max(0, min((progress - deadZone) / max(1 - deadZone, 0.001), 1))
        let curved = isActive ? pow(normalized, 6.0) : 0
        content
            .scaleEffect(
                x: 1.0 - curved * 0.18,
                y: 1.0 - curved * 0.18,
                anchor: .top
            )
            .rotation3DEffect(
                .degrees(curved * 34),
                axis: (x: 1, y: 0, z: 0),
                anchor: .top,
                perspective: 0.4
            )
            .opacity(1.0 - curved * 0.82)
            .offset(y: curved * 22)
            .background(
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("promptScroll"))
                    let scrollHeight = geo.bounds(of: .scrollView)?.height ?? 400
                    // progress: 0 near top, 1 as the row's bottom edge reaches viewport bottom
                    let raw = max(0, frame.maxY) / max(scrollHeight, 1)
                    Color.clear
                        .onAppear { progress = min(raw, 1) }
                        .onChange(of: frame.minY) { _, _ in
                            progress = min(max(0, frame.maxY) / max(scrollHeight, 1), 1)
                        }
                }
            )
    }
}

// MARK: - Prompt Manager View

enum PromptTab: Hashable {
    case input
    case recent
    case saved
    case clipboardHistory
    case custom(UUID)

    var label: String {
        switch self {
        case .input: return "Input"
        case .recent: return "Recent"
        case .saved: return "Saved"
        case .clipboardHistory: return "Clipboard"
        case .custom: return ""  // resolved from PromptList name
        }
    }

    var icon: String {
        switch self {
        case .input: return "square.and.pencil"
        case .recent: return "clock"
        case .saved: return "bookmark.fill"
        case .clipboardHistory: return "doc.on.clipboard"
        case .custom: return "folder.fill"
        }
    }
}

struct PromptManagerView: View {
    private struct NightStarSpec {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let opacity: CGFloat
        let phase: Double
    }

    private static let nightStarSpecs: [NightStarSpec] = [
        .init(x: 0.14, y: 0.22, size: 2.0, opacity: 0.82, phase: 0.2),
        .init(x: 0.29, y: 0.12, size: 1.4, opacity: 0.72, phase: 1.1),
        .init(x: 0.44, y: 0.19, size: 1.7, opacity: 0.78, phase: 2.2),
        .init(x: 0.58, y: 0.09, size: 1.3, opacity: 0.68, phase: 3.0),
        .init(x: 0.74, y: 0.17, size: 1.9, opacity: 0.84, phase: 4.0),
        .init(x: 0.86, y: 0.25, size: 1.5, opacity: 0.74, phase: 5.0),
        .init(x: 0.21, y: 0.33, size: 1.2, opacity: 0.62, phase: 1.8),
        .init(x: 0.39, y: 0.29, size: 1.6, opacity: 0.76, phase: 2.8),
        .init(x: 0.63, y: 0.31, size: 1.4, opacity: 0.70, phase: 3.7),
        .init(x: 0.80, y: 0.36, size: 1.1, opacity: 0.60, phase: 4.8)
    ]

    @EnvironmentObject var vm: DynamicIslandViewModel
    @StateObject private var speechManager = SpeechRecognitionManager()
    @Default(.savedPrompts) var savedPrompts
    @Default(.promptLists) var promptLists
    @State private var newPromptText: String = Defaults[.promptDraftText]
    @State private var expandedPromptId: UUID?
    @State private var recentlySubmittedId: UUID?
    @State private var editingPromptId: UUID?
    @State private var editText: String = ""
    @State private var searchText: String = ""
    @State private var isSearchExpanded: Bool = false
    @Namespace private var tabNamespace
    @State private var runningAIApps: [AIApp] = []
    @State private var activeTab: PromptTab = .input
    @State private var tabHoverId: PromptTab?
    @State private var tabTransitionDirection: CGFloat = 1
    @State private var isCreatingList: Bool = false
    @State private var newListName: String = ""
    @State private var renamingListId: UUID?
    @State private var renameText: String = ""
    @FocusState private var isInputFocused: Bool
    @FocusState private var isSearchFocused: Bool
    @FocusState private var isNewListFocused: Bool
    @FocusState private var isRenameFocused: Bool
    @State private var isSaveHovered: Bool = false
    // Weather-driven sky/clouds
    private var weatherManager = WeatherManager.shared
    // Metaball dot animation
    @State private var dotPhase: CGFloat = 0
    // Cloud drift animation (0 → 1 repeating)
    @State private var cloudDrift: CGFloat = 0
    // Placeholder shimmer sweep (-0.3 → 1.3)
    @State private var shimmerOffset: CGFloat = -0.3
    // Gradient hue shift (degrees, slow cycle)
    @State private var hueShift: Double = 0
    // Night-only shooting star animation
    @State private var shootingStarProgress: CGFloat = -0.2
    @State private var shootingStarOpacity: CGFloat = 0
    @State private var shootingStarYOffset: CGFloat = -24
    @State private var shootingStarLength: CGFloat = 120
    // Typing momentum
    @State private var isTypingActive: Bool = false
    @State private var typingDebounceTask: Task<Void, Never>?
    // Submit burst flash
    @State private var submitFlash: CGFloat = 0
    // Submit morph-drop animation
    @State private var submitDropOffset: CGFloat = 0
    @State private var submitBubbleScale: CGFloat = 1
    @State private var submitBubbleOpacity: CGFloat = 1
    @Default(.enableClipboardHistory) var enableClipboardHistory
    @Default(.promptBubbleTheme) var promptBubbleTheme
    @Default(.windowPlacementMode) var windowPlacementMode
    @State private var clipboardItems: [ClipboardHistoryItem] = []
    @State private var lastChangeCount: Int = 0
    @State private var clipboardTimer: Timer?
    // File attachments for the current input
    @State private var pendingAttachments: [PendingAttachment] = []
    @State private var isDropTarget: Bool = false
    @State private var micPulse: Bool = false
    @State private var voiceBubbleScale: CGFloat = 1
    @State private var isInputStackHovered: Bool = false
    @State private var hoveredInputAppId: String?
    @State private var showInputAppPicker: Bool = false
    @State private var inputSentAppIds: Set<String> = []
    // Tracks the last transcription length so we only append new text
    @State private var lastTranscriptionLength: Int = 0
    // Template slot fill
    @State private var templateSlots: [(name: String, value: String)] = []
    @State private var templateBaseText: String = ""
    private let coordinator = DynamicIslandViewCoordinator.shared
    // Sky colors — updates when currentHour changes
    @State private var currentHour: Int = Calendar.current.component(.hour, from: Date())
    private var cachedSkyColors: (top: Color, bottom: Color) {
        PromptItem.skyColors(for: currentHour)
    }

    private var isDaytime: Bool {
        // Keep sky visuals anchored to local clock so day/night stays correct
        // even when weather data is stale or unavailable.
        (6..<19).contains(currentHour)
    }

    private func refreshSkyFromCurrentTime(animated: Bool) {
        let hour = Calendar.current.component(.hour, from: Date())
        hueShift = Double(hour % 12)

        guard hour != currentHour else { return }
        if animated {
            withAnimation(.easeInOut(duration: 1.5)) { currentHour = hour }
        } else {
            currentHour = hour
        }
    }

    private func triggerShootingStar() {
        guard !isDaytime else { return }

        shootingStarProgress = -0.2
        shootingStarOpacity = 0
        shootingStarYOffset = CGFloat.random(in: -36...26)
        shootingStarLength = CGFloat.random(in: 90...150)

        withAnimation(.easeOut(duration: 0.12)) {
            shootingStarOpacity = 0.95
        }
        withAnimation(.easeOut(duration: 0.95)) {
            shootingStarProgress = 1.2
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            withAnimation(.easeOut(duration: 0.55)) {
                shootingStarOpacity = 0
            }
        }
    }

    private func cloudOffsetX(amplitude: CGFloat, speed: CGFloat, phase: CGFloat, wobble: CGFloat) -> CGFloat {
        let t = cloudDrift * .pi * 2
        let primary = sin(t * speed + phase)
        let secondary = sin(t * (speed * 0.58) + phase * 1.6 + wobble)
        return amplitude * (0.74 * primary + 0.26 * secondary)
    }

    private func cloudOffsetY(amplitude: CGFloat, speed: CGFloat, phase: CGFloat, wobble: CGFloat) -> CGFloat {
        let t = cloudDrift * .pi * 2
        let primary = cos(t * speed + phase)
        let secondary = sin(t * (speed * 0.63) + phase * 1.3 + wobble)
        return amplitude * (0.7 * primary + 0.3 * secondary)
    }

    private func measuredInputTextWidth(_ text: String) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let font = NSFont.systemFont(ofSize: 13)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        return ceil(width)
    }

    private func startClipboardMonitoring() {
        stopClipboardMonitoring() // Prevent duplicate timers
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
            case .input: return prompt.listId == nil
            case .recent: return !prompt.isSaved && prompt.listId == nil
            case .saved: return prompt.isSaved && prompt.listId == nil
            case .clipboardHistory: return false
            case .custom(let listId): return prompt.listId == listId
            }
        }.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.createdDate > rhs.createdDate
        }

        guard !searchText.isEmpty else { return tabFiltered }
        return tabFiltered.filter { prompt in
            prompt.title.localizedCaseInsensitiveContains(searchText)
                || prompt.content.localizedCaseInsensitiveContains(searchText)
        }
    }

    private struct PromptTabSummary {
        let recentCount: Int
        let savedCount: Int
        let customListCounts: [UUID: Int]
    }

    private var promptTabSummary: PromptTabSummary {
        var recent = 0
        var saved = 0
        var listCounts: [UUID: Int] = [:]

        for prompt in savedPrompts {
            if let listId = prompt.listId {
                listCounts[listId, default: 0] += 1
            } else if prompt.isSaved {
                saved += 1
            } else {
                recent += 1
            }
        }

        return PromptTabSummary(recentCount: recent, savedCount: saved, customListCounts: listCounts)
    }

    private var idealHeight: CGFloat {
        // Compose tab only shows the input bubble; list tabs can grow with content.
        let isComposeTab = activeTab == .input
        let overhead: CGFloat = isComposeTab ? 170 : 120

        let itemCount: Int = {
            if isComposeTab {
                return 0
            }
            switch activeTab {
            case .clipboardHistory:
                return clipboardItems.count
            case .custom(let listId):
                return savedPrompts.filter { $0.listId == listId }.count
            case .saved:
                return savedPrompts.filter { $0.isSaved && $0.listId == nil }.count
            case .recent:
                return savedPrompts.filter { !$0.isSaved && $0.listId == nil }.count
            case .input:
                return 0
            }
        }()

        let contentHeight: CGFloat
        if itemCount == 0 {
            contentHeight = isComposeTab ? 100 : 72
        } else {
            contentHeight = CGFloat(min(itemCount, 6)) * 36 + 12
        }

        let total = overhead + contentHeight
        let screenMax = (NSScreen.main?.visibleFrame.height ?? 800) * 0.55
        let minHeight: CGFloat = isComposeTab ? 240 : 220
        return min(max(total, minHeight), screenMax)
    }

    private var orderedTabs: [PromptTab] {
        var tabs: [PromptTab] = [.input, .saved, .recent]
        tabs.append(contentsOf: promptLists.map { .custom($0.id) })
        if enableClipboardHistory {
            tabs.append(.clipboardHistory)
        }
        return tabs
    }

    private var isMenuBarDropDownMode: Bool {
        windowPlacementMode == .menuBarDropDown
    }

    private func tabIndex(_ tab: PromptTab) -> Int {
        orderedTabs.firstIndex(of: tab) ?? 0
    }

    private var tabContentTransition: AnyTransition {
        let insertionEdge: Edge = tabTransitionDirection >= 0 ? .trailing : .leading
        let removalEdge: Edge = tabTransitionDirection >= 0 ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    private func selectTab(_ tab: PromptTab, animated: Bool = true) {
        if tab != activeTab {
            let oldIndex = tabIndex(activeTab)
            let newIndex = tabIndex(tab)
            tabTransitionDirection = newIndex >= oldIndex ? 1 : -1
            let change = { activeTab = tab }
            if animated {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    change()
                }
            } else {
                change()
            }
        }

        if tab == .input {
            isSearchExpanded = false
            isSearchFocused = false
            isInputFocused = true
        }
    }

    @ViewBuilder
    private func tabContent(
        visiblePrompts: [PromptItem]
    ) -> some View {
        if activeTab == .input {
            inputRow
        } else if activeTab == .clipboardHistory {
            if clipboardItems.isEmpty {
                emptyState
            } else {
                clipboardList
            }
        } else if visiblePrompts.isEmpty && searchText.isEmpty {
            emptyState
        } else if visiblePrompts.isEmpty && !searchText.isEmpty {
            noResultsState
        } else {
            promptList(prompts: visiblePrompts)
        }
    }

    var body: some View {
        let visiblePrompts = filteredPrompts

        return VStack(spacing: 6) {
            // Inline search bar when search is active
            if isSearchExpanded || !searchText.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.4))
                    TextField("Search prompts...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.85))
                        .focused($isSearchFocused)
                    if !searchText.isEmpty {
                        Button(action: {
                            searchText = ""
                            isSearchFocused = false
                            withAnimation { isSearchExpanded = false }
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.3))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .onAppear { isSearchFocused = true }
            }

            if isMenuBarDropDownMode {
                VStack(spacing: 0) {
                    tabContent(
                        visiblePrompts: visiblePrompts
                    )
                    .id(activeTab)
                    .transition(tabContentTransition)
                    Spacer(minLength: 0)
                }
                .clipped()
            } else {
                ZStack {
                    tabContent(
                        visiblePrompts: visiblePrompts
                    )
                    .id(activeTab)
                    .transition(tabContentTransition)
                }
                .clipped()
            }
        }
        .coordinateSpace(.named("promptManager"))

        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            tabPicker
                .offset(y: -(max(24, vm.effectiveClosedNotchHeight) + 4))
        }
        .padding(.top, isMenuBarDropDownMode ? 0 : 4)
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
            typingDebounceTask?.cancel()
            typingDebounceTask = nil
        }
        .onChange(of: enableClipboardHistory) { _, enabled in
            if enabled {
                startClipboardMonitoring()
            } else {
                stopClipboardMonitoring()
                if activeTab == .clipboardHistory { selectTab(.input) }
            }
        }
        .onChange(of: savedPrompts.count) { _, _ in coordinator.promptPreferredHeight = idealHeight }
        .onChange(of: promptLists.count) { _, _ in coordinator.promptPreferredHeight = idealHeight }
        .onChange(of: activeTab) { _, newTab in
            tabHoverId = nil
            withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
                coordinator.promptPreferredHeight = idealHeight
            }
            if newTab == .input {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    isInputFocused = true
                }
            }
        }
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
                withAnimation(.easeOut(duration: 0.14)) {
                    voiceBubbleScale = 1
                }
            }
        }
        .onChange(of: speechManager.audioLevel) { _, level in
            guard speechManager.isListening else { return }
            let clamped = min(max(level, 0), 1)
            let targetScale = 1 + (clamped * 0.025)
            withAnimation(.easeOut(duration: 0.08)) {
                voiceBubbleScale = targetScale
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
    }

    // MARK: - Tab Picker

    private var tabPicker: some View {
        let summary = promptTabSummary

        return HStack(spacing: 4) {
            HStack(spacing: 4) {
                Button(action: {
                    selectTab(.input)
                }) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(activeTab == .input ? 0.95 : 0.65))
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(activeTab == .input ? Color.white.opacity(0.1) : Color.white.opacity(0.04))
                        )
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .help("Compose")

                tabButton(tab: .saved, label: "Saved", icon: "bookmark.fill", count: summary.savedCount)
                tabButton(tab: .recent, label: "Recent", icon: "clock", count: summary.recentCount)

                ForEach(promptLists) { list in
                    if renamingListId == list.id {
                        renameField(list: list)
                    } else {
                        tabButton(
                            tab: .custom(list.id),
                            label: list.name,
                            icon: "folder.fill",
                            count: summary.customListCounts[list.id, default: 0],
                            isCustomList: true,
                            listId: list.id
                        )
                    }
                }

                if isCreatingList {
                    newListField
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                if enableClipboardHistory {
                    tabButton(tab: .clipboardHistory, label: "Clipboard", icon: "doc.on.clipboard", count: clipboardItems.count)
                }

                Button(action: {
                    SettingsWindowController.shared.showWindow()
                }) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.35))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.05))
                )
                .help("Settings")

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
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.35))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.05))
                )
                .help("New list")

                if savedPrompts.count > 3 {
                    Button(action: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isSearchExpanded.toggle()
                        }
                        if isSearchExpanded {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                isSearchFocused = true
                            }
                        } else {
                            isSearchFocused = false
                        }
                    }) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(isSearchExpanded ? 0.9 : 0.35))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .pointerCursor()
                    .background(
                        ZStack {
                            if isSearchExpanded {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.white.opacity(0.1))
                            }
                        }
                    )
                    .help("Search")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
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
            selectTab(tab)
        }) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isActive ? .white.opacity(0.95) : .white.opacity(0.65))
                .frame(width: 26, height: 26)
        }
        .help(count > 0 ? "\(label) (\(count))" : label)
        .buttonStyle(.plain)
        .background(
            ZStack {
                if isActive {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.1))
                        .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                } else if tabHoverId == tab {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.05))
                }
            }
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
            ZStack {
                // GeometryReader to dynamically center the TextEditor
                GeometryReader { geo in
                    let topInset: CGFloat = inputLineCount >= 2
                        ? 14
                        : max(14, geo.size.height * 0.44 - 10) // 44% of height for optical center, floor at 14
                    TextEditor(text: $newPromptText)
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.95))
                        .tint(.white)
                        .multilineTextAlignment(inputLineCount >= 2 ? .leading : .center)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .padding(.horizontal, 16)
                        .padding(.top, topInset)
                        .padding(.bottom, inputLineCount >= 2 ? 8 : 0)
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
                        // Numpad Enter key (sends \u{0003} instead of \u{000D})
                        .onKeyPress(characters: CharacterSet(charactersIn: "\u{0003}"), phases: .down) { keyPress in
                            if keyPress.modifiers.contains(.shift) {
                                return .ignored
                            }
                            if hasInputContent {
                                saveNewPrompt()
                            }
                            return .handled
                        }
                        // Cmd+1/2/3 — quick-send to running AI apps
                        .onKeyPress(characters: CharacterSet(charactersIn: "123"), phases: .down) { keyPress in
                            guard keyPress.modifiers.contains(.command), hasInputContent else { return .ignored }
                            let index = Int(String(keyPress.characters.first!))! - 1
                            guard index < runningAIApps.count else { return .ignored }
                            sendInputToApp(runningAIApps[index])
                            return .handled
                        }
                        .onKeyPress(characters: CharacterSet(charactersIn: "v"), phases: .down) { keyPress in
                            if keyPress.modifiers.contains(.command) {
                                if handlePasteImages() {
                                    return .handled
                                }
                            }
                            return .ignored // let TextEditor handle normal text paste
                        }
                        // Tab — accept ghost-text autocomplete suggestion
                        .onKeyPress(.tab, phases: .down) { _ in
                            if let completion = ghostCompletion {
                                newPromptText += completion
                                return .handled
                            }
                            return .ignored
                        }
                }

                // Ghost-text autocomplete overlay
                if let completion = ghostCompletion {
                    GeometryReader { geo in
                        let topInset: CGFloat = inputLineCount >= 2
                            ? 14
                            : max(14, geo.size.height * 0.44 - 10)
                        if inputLineCount >= 2 {
                            Text(newPromptText + completion)
                                .font(.system(size: 13))
                                .foregroundColor(.white.opacity(0.18))
                                .multilineTextAlignment(.leading)
                                .padding(.horizontal, 21) // TextEditor 16 + NSTextView internal ~5
                                .padding(.top, topInset + 1)
                                .padding(.bottom, 8)
                                .lineLimit(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            let typedWidth = measuredInputTextWidth(newPromptText)
                            let leftInset: CGFloat = 21
                            let rightInset: CGFloat = 21
                            let usableWidth = max(0, geo.size.width - leftInset - rightInset)
                            let centeredTextStart = (geo.size.width - typedWidth) / 2
                            let completionStart = centeredTextStart + typedWidth
                            let clampedX = min(max(completionStart, leftInset), leftInset + usableWidth)

                            Text(completion)
                                .font(.system(size: 13))
                                .foregroundColor(.white.opacity(0.18))
                                .lineLimit(1)
                                .frame(width: max(0, leftInset + usableWidth - clampedX), alignment: .leading)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .offset(x: clampedX, y: topInset + 1)
                        }
                    }
                    .allowsHitTesting(false)
                }

                // Placeholder with shimmer sweep — uses same proportional centering
                if newPromptText.isEmpty {
                    GeometryReader { geo in
                        Text("Write or paste a prompt...")
                            .font(.system(size: 13))
                            .foregroundStyle(
                                .linearGradient(
                                    colors: [
                                        .white.opacity(0.30),
                                        .white.opacity(0.55),
                                        .white.opacity(0.30)
                                    ],
                                    startPoint: UnitPoint(x: shimmerOffset - 0.2, y: 0.5),
                                    endPoint: UnitPoint(x: shimmerOffset + 0.2, y: 0.5)
                                )
                            )
                            .frame(maxWidth: .infinity)
                            .position(x: geo.size.width / 2, y: max(20, geo.size.height * 0.44))
                    }
                    .allowsHitTesting(false)
                }

                // Character count whisper + ghost-text Tab hint
                if isTypingActive && !newPromptText.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            // Tab hint when ghost suggestion is available
                            if ghostCompletion != nil {
                                Text("Tab ⇥")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.22))
                                    .padding(.leading, 14)
                                    .padding(.bottom, 6)
                                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                            }
                            Spacer()
                            Text("\(newPromptText.count)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.18))
                                .padding(.trailing, 14)
                                .padding(.bottom, 6)
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .frame(minHeight: 100, maxHeight: 300)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: inputLineCount)
            .animation(.smooth(duration: 0.2), value: inputLineCount >= 2)
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { isInputFocused = true }
            )

            // Template slot fill bar
            if isTemplateMode {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(templateSlots.indices, id: \.self) { i in
                            HStack(spacing: 4) {
                                Text(templateSlots[i].name)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.4))
                                TextField("...", text: Binding(
                                    get: { templateSlots[i].value },
                                    set: { newVal in
                                        templateSlots[i].value = newVal
                                        updateTemplateText()
                                    }
                                ))
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.85))
                                .textFieldStyle(.plain)
                                .frame(minWidth: 50, maxWidth: 120)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(.white.opacity(0.06))
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(.white.opacity(0.1), lineWidth: 0.5)
                                    )
                            )
                        }

                        Button(action: clearTemplateMode) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.3))
                        }
                        .buttonStyle(.plain)
                        .help("Exit template mode")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Pending attachment pills
            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(pendingAttachments.enumerated()), id: \.element.id) { index, attachment in
                            HStack(spacing: 5) {
                                // Thumbnail
                                if let image = attachment.image {
                                    Image(nsImage: image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 22, height: 22)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                } else {
                                    Image(systemName: "doc.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.6))
                                        .frame(width: 22, height: 22)
                                }

                                // Truncated file name
                                let name = attachment.fileName
                                let ext = (name as NSString).pathExtension
                                let stem = (name as NSString).deletingPathExtension
                                let display = stem.count > 8
                                    ? String(stem.prefix(8)) + "…" + (ext.isEmpty ? "" : ".\(ext)")
                                    : name
                                Text(display)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.white.opacity(0.7))
                                    .lineLimit(1)

                                // Dismiss X
                                Button(action: { removePendingAttachment(at: index) }) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 7, weight: .bold))
                                        .foregroundColor(.white.opacity(0.5))
                                        .frame(width: 16, height: 16)
                                        .background(Circle().fill(Color.white.opacity(0.1)))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.leading, 4)
                            .padding(.trailing, 5)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.1))
                            )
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
                    Button(action: { saveNewPrompt() }) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(isSaveHovered ? Color(red: 60/255, green: 120/255, blue: 220/255) : .white.opacity(0.7))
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

                // Send to app — always rendered so the popover stays stable
                if !runningAIApps.isEmpty {
                    inputAppIconStack()
                        .opacity(hasInputContent ? 1 : 0)
                        .allowsHitTesting(hasInputContent)
                }
            }
            .animation(.smooth(duration: 0.12), value: hasInputContent)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .padding(.bottom, 18)
        .background(
            ZStack {
                let isOceanTheme = promptBubbleTheme == .ocean

                // Theme gradient base
                LinearGradient(
                    colors: [
                        isOceanTheme
                            ? Color(red: 17/255, green: 62/255, blue: 148/255).opacity(isInputFocused ? 0.72 : 0.62)
                            : cachedSkyColors.top.opacity(isDaytime ? (isInputFocused ? 0.55 : 0.4) : (isInputFocused ? 0.66 : 0.56)),
                        isOceanTheme
                            ? Color(red: 5/255, green: 31/255, blue: 90/255).opacity(isInputFocused ? 0.64 : 0.54)
                            : cachedSkyColors.bottom.opacity(isDaytime ? (isInputFocused ? 0.35 : 0.25) : (isInputFocused ? 0.54 : 0.44))
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .hueRotation(.degrees(isOceanTheme ? 0 : hueShift))

                if !isOceanTheme && !isDaytime {
                    Color.black.opacity(0.14)
                }

                if !isOceanTheme && !isDaytime {
                    let shootingStarAngle = Angle(degrees: 42)
                    let shootingStarTravelDistance: CGFloat = 520
                    let shootingStarTravelX = cos(CGFloat(shootingStarAngle.radians)) * shootingStarTravelDistance
                    let shootingStarTravelY = sin(CGFloat(shootingStarAngle.radians)) * shootingStarTravelDistance
                    GeometryReader { proxy in
                        let cloudCover = CGFloat(weatherManager.current?.cloudCover ?? 35)
                        let visibility = max(0.35, 1 - cloudCover / 140)
                        ForEach(Array(Self.nightStarSpecs.enumerated()), id: \.offset) { _, star in
                            let twinkle = 0.65 + 0.35 * CGFloat((sin(Double(cloudDrift) * .pi * 2 + star.phase) + 1) * 0.5)
                            Circle()
                                .fill(Color.white.opacity(Double(star.opacity * visibility * twinkle)))
                                .frame(width: star.size, height: star.size)
                                .position(
                                    x: proxy.size.width * star.x,
                                    y: proxy.size.height * star.y
                                )
                                .blur(radius: star.size > 1.8 ? 0.2 : 0)
                        }
                    }
                    .allowsHitTesting(false)

                    ZStack(alignment: .topLeading) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.0), Color.white.opacity(0.95)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: shootingStarLength, height: 1.8)
                            .overlay(
                                Circle()
                                    .fill(Color.white.opacity(0.95))
                                    .frame(width: 3.4, height: 3.4),
                                alignment: .trailing
                            )
                            .rotationEffect(shootingStarAngle)
                            .offset(
                                x: -220 + shootingStarProgress * shootingStarTravelX,
                                y: -100 + shootingStarYOffset + shootingStarProgress * shootingStarTravelY
                            )
                            .opacity(shootingStarOpacity)
                            .blur(radius: 0.35)
                    }
                    .allowsHitTesting(false)
                }

                if isOceanTheme {
                    RadialGradient(
                        colors: [
                            Color.white.opacity(isInputFocused ? 0.11 : 0.08),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 12,
                        endRadius: 240
                    )

                    // Long water swells drifting at different speeds.
                    Ellipse()
                        .fill(Color.white.opacity(0.09))
                        .frame(width: 360, height: 110)
                        .blur(radius: 24)
                        .offset(
                            x: -95 + cloudOffsetX(amplitude: 90, speed: 0.62, phase: 0.3, wobble: 0.5),
                            y: -30 + cloudOffsetY(amplitude: 14, speed: 0.58, phase: 0.1, wobble: 0.2)
                        )

                    Ellipse()
                        .fill(Color.white.opacity(0.07))
                        .frame(width: 280, height: 96)
                        .blur(radius: 20)
                        .offset(
                            x: 120 + cloudOffsetX(amplitude: 78, speed: 0.95, phase: 1.5, wobble: 1.1),
                            y: 16 + cloudOffsetY(amplitude: 16, speed: 0.82, phase: 1.2, wobble: 0.7)
                        )

                    Ellipse()
                        .fill(Color.white.opacity(0.05))
                        .frame(width: 240, height: 88)
                        .blur(radius: 18)
                        .offset(
                            x: 20 + cloudOffsetX(amplitude: 64, speed: 1.32, phase: 2.4, wobble: 1.8),
                            y: 42 + cloudOffsetY(amplitude: 13, speed: 1.1, phase: 2.0, wobble: 1.4)
                        )

                    // Light foam glints.
                    Capsule()
                        .fill(Color.white.opacity(0.20))
                        .frame(width: 56, height: 2.2)
                        .blur(radius: 0.4)
                        .offset(
                            x: -120 + cloudOffsetX(amplitude: 36, speed: 1.05, phase: 0.8, wobble: 1.0),
                            y: 8 + cloudOffsetY(amplitude: 8, speed: 0.94, phase: 0.5, wobble: 0.4)
                        )

                    Capsule()
                        .fill(Color.white.opacity(0.15))
                        .frame(width: 42, height: 2)
                        .blur(radius: 0.4)
                        .offset(
                            x: 108 + cloudOffsetX(amplitude: 44, speed: 0.78, phase: 1.9, wobble: 1.3),
                            y: -2 + cloudOffsetY(amplitude: 6, speed: 1.2, phase: 1.4, wobble: 0.9)
                        )

                    // Occasional tiny sailboat pass.
                    GeometryReader { proxy in
                        let cycle = (cloudDrift * 1.38).truncatingRemainder(dividingBy: 1)
                        let visible = cycle < 0.44
                        let progress = min(max(cycle / 0.44, 0), 1)
                        let x = proxy.size.width * (-0.18 + progress * 1.36)
                        let y = proxy.size.height * 0.36 + sin(Double(cloudDrift) * .pi * 2 * 1.3) * 5
                        Image(systemName: "sailboat.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white.opacity(0.24))
                            .rotationEffect(.degrees(-6 + sin(Double(cloudDrift) * .pi * 2 * 1.6) * 5))
                            .position(x: x, y: y)
                            .opacity(visible ? 1 : 0)
                    }
                    .allowsHitTesting(false)
                }

                // Drifting cloud shapes — opacity driven by real weather cloud cover
                // Brighten on focus, extra boost while typing
                if !isOceanTheme {
                    Group {
                        let focusBoost: CGFloat = isInputFocused ? 0.04 : 0
                        let typeBoost: CGFloat = isTypingActive ? 0.04 : 0
                        let weatherOpacity = weatherManager.current?.cloudOpacityMultiplier ?? 1.0
                        let nightCloudReduction: CGFloat = isDaytime ? 1.0 : 0.78

                        Ellipse()
                            .fill(Color.white.opacity((0.10 + focusBoost + typeBoost) * weatherOpacity * nightCloudReduction))
                            .frame(width: 150, height: 55)
                            .blur(radius: 18)
                            .offset(
                                x: -55 + cloudOffsetX(amplitude: 56, speed: 0.84, phase: 0.2, wobble: 0.4),
                                y: -18 + cloudOffsetY(amplitude: 10, speed: 0.62, phase: 0.25, wobble: 0.1)
                            )

                        Ellipse()
                            .fill(Color.white.opacity((0.08 + focusBoost + typeBoost) * weatherOpacity * nightCloudReduction))
                            .frame(width: 110, height: 45)
                            .blur(radius: 16)
                            .offset(
                                x: 65 + cloudOffsetX(amplitude: 48, speed: 1.12, phase: 1.3, wobble: 0.9),
                                y: -8 + cloudOffsetY(amplitude: 12, speed: 0.77, phase: 1.8, wobble: 0.5)
                            )

                        Ellipse()
                            .fill(Color.white.opacity((0.06 + focusBoost + typeBoost) * weatherOpacity * nightCloudReduction))
                            .frame(width: 80, height: 35)
                            .blur(radius: 20)
                            .offset(
                                x: 15 + cloudOffsetX(amplitude: 42, speed: 0.96, phase: 2.1, wobble: 1.4),
                                y: 20 + cloudOffsetY(amplitude: 9, speed: 1.28, phase: 2.4, wobble: 1.0)
                            )

                        Ellipse()
                            .fill(Color.white.opacity((0.09 + focusBoost + typeBoost) * weatherOpacity * nightCloudReduction))
                            .frame(width: 130, height: 50)
                            .blur(radius: 17)
                            .offset(
                                x: -25 + cloudOffsetX(amplitude: 50, speed: 0.58, phase: 2.9, wobble: 1.7),
                                y: 32 + cloudOffsetY(amplitude: 11, speed: 0.85, phase: 3.3, wobble: 1.3)
                            )
                    }
                    .scaleEffect(isTypingActive ? 1.06 : 1.0)
                    .allowsHitTesting(false)
                }

                // Sky dimming overlay for rain/storms
                if !isOceanTheme, let dimming = weatherManager.current?.skyDimming, dimming > 0 {
                    Color.black.opacity(dimming)
                        .allowsHitTesting(false)
                }

                // Submit burst flash
                if submitFlash > 0 {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(Double(submitFlash) * 0.35))
                        .blur(radius: 4)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: isInputFocused)
            .animation(.easeOut(duration: 0.25), value: isTypingActive)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(red: 60/255, green: 120/255, blue: 220/255).opacity(isDropTarget ? 0.5 : 0), lineWidth: 2)
        )
        .onDrop(of: [UTType.image, UTType.fileURL], isTargeted: $isDropTarget) { providers in
            handleDrop(providers)
        }
        .metaballBubbleGlass(
            phase: dotPhase,
            showTail: true,
            tint: promptBubbleTheme == .ocean
                ? Color(red: 0/255, green: 64/255, blue: 165/255)
                : Color(red: 0/255, green: 90/255, blue: 235/255)
        )
        .clipShape(MetaballBubbleShape(tailOnRight: true, showTail: true, phase: dotPhase))
        .shadow(
            color: (promptBubbleTheme == .ocean
                ? Color(red: 20/255, green: 86/255, blue: 200/255)
                : Color(red: 60/255, green: 120/255, blue: 235/255))
                .opacity(0.35),
            radius: 18,
            x: 0, y: 3
        )
        .scaleEffect(submitBubbleScale, anchor: .top)
        .scaleEffect(voiceBubbleScale, anchor: .center)
        .opacity(submitBubbleOpacity)
        .offset(y: submitDropOffset)
        .onAppear {
            dotPhase = 0; cloudDrift = 0; shimmerOffset = 0
            withAnimation(.linear(duration: 7.5).repeatForever(autoreverses: false)) {
                dotPhase = 5
            }
            // Ocean uses a fixed drift speed; sky follows weather wind.
            let driftDuration = promptBubbleTheme == .ocean ? 12 : (weatherManager.current?.driftDuration ?? 20)
            withAnimation(.linear(duration: driftDuration).repeatForever(autoreverses: false)) {
                cloudDrift = 1
            }
            withAnimation(.linear(duration: 4).repeatForever(autoreverses: false)) {
                shimmerOffset = 1.3
            }
            refreshSkyFromCurrentTime(animated: true)
            // Start weather monitoring
            weatherManager.startMonitoring()
        }
        .onDisappear {
            // Stop forever-repeating animations when off the input tab
            dotPhase = 0
            cloudDrift = 0
            shimmerOffset = 0
        }
        .onChange(of: weatherManager.current?.driftDuration) { _, newDuration in
            guard promptBubbleTheme != .ocean else { return }
            // Restart cloud drift with new wind-based speed
            cloudDrift = 0
            withAnimation(.linear(duration: newDuration ?? 20).repeatForever(autoreverses: false)) {
                cloudDrift = 1
            }
        }
        .onChange(of: promptBubbleTheme) { _, theme in
            cloudDrift = 0
            let duration = theme == .ocean ? 12 : (weatherManager.current?.driftDuration ?? 20)
            withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                cloudDrift = 1
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            refreshSkyFromCurrentTime(animated: true)
        }
        .onReceive(Timer.publish(every: 8, on: .main, in: .common).autoconnect()) { _ in
            guard !isDaytime else { return }
            if Double.random(in: 0...1) < 0.33 {
                triggerShootingStar()
            }
        }
        .onChange(of: newPromptText) {
            // Typing momentum — set active, debounce the cooldown
            withAnimation(.easeOut(duration: 0.15)) {
                isTypingActive = true
            }
            typingDebounceTask?.cancel()
            typingDebounceTask = Task {
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.6)) {
                        isTypingActive = false
                    }
                }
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
            case .input:
                return ("square.and.pencil", "Write a prompt", "Type above to get started")
            case .recent:
                return ("clock", "No recent prompts", "Submit a prompt to see it here")
            case .saved:
                return ("bookmark", "No saved prompts", "Tap the bookmark icon on a prompt to save it")
            case .clipboardHistory:
                return ("doc.on.clipboard", "No clipboard history", "Copy text to see it here")
            case .custom:
                return ("folder", "This list is empty", "Add a prompt or move prompts here")
            }
        }()

        return VStack(spacing: 12) {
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

    private func promptList(prompts: [PromptItem]) -> some View {
        ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 8) {
                // Scroll target anchor
                Color.clear.frame(height: 0)
                    .id("listTop")

                ForEach(prompts) { prompt in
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
                        onCopy: { copyPrompt(prompt) },
                        onEdit: { startEditing(prompt) },
                        onSaveEdit: { saveEdit(prompt); expandedPromptId = nil },
                        onCancelEdit: { cancelEdit() },
                        onSendToApp: { app in sendToApp(prompt, app: app) },
                        onToggleSave: { toggleSave(prompt) },
                        onMoveToList: { listId in moveToList(prompt, listId: listId) },
                        onRemoveImage: { fileName in removeImage(fileName, from: prompt) },
                        onUseTemplate: { useAsTemplate(prompt) }
                    )
                    .background(
                        LinearGradient(
                            colors: [
                                Color(red: 0/255, green: 128/255, blue: 255/255).opacity(recentlySubmittedId == prompt.id ? 0.5 : 0),
                                Color(red: 0/255, green: 67/255, blue: 222/255).opacity(recentlySubmittedId == prompt.id ? 0.3 : 0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    )
                    .modifier(DepthPerspectiveModifier(isActive: expandedPromptId != prompt.id))
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity),
                            removal: .opacity
                        )
                    )
                }
            }
            .padding(.horizontal, 10)
            .animation(.easeOut(duration: 0.15), value: prompts.count)
        }
        .coordinateSpace(name: "promptScroll")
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
        }
    }

    // MARK: - Attachment Handling

    private var hasInputContent: Bool {
        !newPromptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty
    }

    private func isLikelyGibberish(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 16 else { return false }

        let scalars = Array(trimmed.unicodeScalars)
        let total = CGFloat(scalars.count)
        guard total > 0 else { return false }

        let letterCount = scalars.filter { CharacterSet.letters.contains($0) }.count
        let punctuationCount = scalars.filter { CharacterSet.punctuationCharacters.contains($0) }.count
        let whitespaceCount = scalars.filter { CharacterSet.whitespacesAndNewlines.contains($0) }.count

        let punctuationRatio = CGFloat(punctuationCount) / total
        let whitespaceRatio = CGFloat(whitespaceCount) / total
        let letterRatio = CGFloat(letterCount) / total

        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
        let longestTokenLength = tokens.map(\.count).max() ?? trimmed.count
        let averageTokenLength = tokens.isEmpty
            ? CGFloat(trimmed.count)
            : CGFloat(tokens.reduce(0) { $0 + $1.count }) / CGFloat(tokens.count)

        if punctuationRatio > 0.18 { return true }
        if whitespaceRatio < 0.04 && trimmed.count > 40 { return true }
        if letterRatio < 0.55 && trimmed.count > 28 { return true }
        if longestTokenLength > 28 { return true }
        if averageTokenLength > 12 && trimmed.count > 30 { return true }

        return false
    }

    /// Ghost-text autocomplete: finds the best prefix-matching prompt from history
    private var ghostCompletion: String? {
        guard !isTemplateMode else { return nil }
        let input = newPromptText
        guard input.count >= 2,
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let lowered = input.lowercased()
        // Single-pass scan: find best match by use count, then recency — no sorting
        var bestMatch: PromptItem?
        for prompt in savedPrompts {
            guard !isLikelyGibberish(prompt.content) else { continue }
            guard prompt.content.lowercased().hasPrefix(lowered),
                  prompt.content.count > input.count else { continue }
            guard let current = bestMatch else { bestMatch = prompt; continue }
            if prompt.useCount > current.useCount {
                bestMatch = prompt
            } else if prompt.useCount == current.useCount {
                let d0 = prompt.lastUsedDate ?? prompt.createdDate
                let d1 = current.lastUsedDate ?? current.createdDate
                if d0 > d1 { bestMatch = prompt }
            }
        }
        return bestMatch.map { String($0.content.dropFirst(input.count)) }
    }

    private var inputLineCount: Int {
        let lines = newPromptText.components(separatedBy: "\n")
        // Count explicit newlines + estimate wrapping (~45 chars per visual line)
        return lines.reduce(0) { total, line in
            total + max(1, Int(ceil(Double(line.count) / 45.0)))
        }
    }

    private var isTemplateMode: Bool { !templateSlots.isEmpty }

    /// Load a prompt as a template, extracting {{slot}} placeholders for interactive fill
    private func useAsTemplate(_ prompt: PromptItem) {
        let pattern = "\\{\\{([^}]+)\\}\\}"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let content = prompt.content
        let matches = regex.matches(in: content, range: NSRange(content.startIndex..., in: content))
        var seenNames = Set<String>()
        var slots: [(name: String, value: String)] = []
        for match in matches {
            if let range = Range(match.range(at: 1), in: content) {
                let name = String(content[range])
                if !seenNames.contains(name) {
                    seenNames.insert(name)
                    slots.append((name: name, value: ""))
                }
            }
        }
        guard !slots.isEmpty else {
            // No slots — just load content into input
            newPromptText = content
            selectTab(.input)
            isInputFocused = true
            return
        }
        templateBaseText = content
        templateSlots = slots
        newPromptText = content
        selectTab(.input)
        isInputFocused = false // let user fill slots first
    }

    /// Recompute the input text from template base + filled slot values
    private func updateTemplateText() {
        var text = templateBaseText
        for slot in templateSlots {
            if !slot.value.isEmpty {
                text = text.replacingOccurrences(of: "{{\(slot.name)}}", with: slot.value)
            }
        }
        newPromptText = text
    }

    private func clearTemplateMode() {
        templateSlots = []
        templateBaseText = ""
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
        guard pendingAttachments.indices.contains(index) else { return }
        _ = withAnimation(.smooth(duration: 0.12)) {
            pendingAttachments.remove(at: index)
        }
    }

    // MARK: - Paste Images

    /// Checks the pasteboard for image data or image file URLs.
    /// Returns true if images were handled (caller should consume the key event).
    private func handlePasteImages() -> Bool {
        let pb = NSPasteboard.general
        guard let items = pb.pasteboardItems, !items.isEmpty else { return false }

        var foundImages: [NSImage] = []
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "tiff", "tif", "bmp", "webp", "heic", "heif"]

        // Scan each pasteboard item individually for image data or image file URLs.
        // This catches multiple images from apps that write each as a separate item.
        for item in items {
            // Try TIFF data (most common image representation on macOS)
            if let tiffData = item.data(forType: .tiff),
               let image = NSImage(data: tiffData) {
                foundImages.append(image)
                continue
            }
            // Try PNG data
            if let pngData = item.data(forType: .png),
               let image = NSImage(data: pngData) {
                foundImages.append(image)
                continue
            }
            // Try file URL pointing to an image file
            if let urlString = item.string(forType: .fileURL),
               let url = URL(string: urlString) {
                let ext = url.pathExtension.lowercased()
                if imageExtensions.contains(ext),
                   let data = try? Data(contentsOf: url),
                   let image = NSImage(data: data) {
                    foundImages.append(image)
                    continue
                }
            }
        }

        // Fallback: try readObjects which handles some formats the per-item scan may miss
        if foundImages.isEmpty {
            if let images = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
               !images.isEmpty {
                foundImages = images
            }
        }

        // Fallback: try image file URLs via readObjects (e.g. copied from Finder)
        if foundImages.isEmpty {
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [
                .urlReadingFileURLsOnly: true,
                .urlReadingContentsConformToTypes: [UTType.image.identifier]
            ]) as? [URL], !urls.isEmpty {
                for url in urls {
                    withAnimation(.smooth(duration: 0.12)) {
                        pendingAttachments.append(PendingAttachment.fromFile(url))
                    }
                }
                return true
            }
        }

        guard !foundImages.isEmpty else { return false }

        // Add all found images as attachments
        for image in foundImages {
            withAnimation(.smooth(duration: 0.12)) {
                pendingAttachments.append(.fromImage(image))
            }
        }

        // Extract accompanying text — try multiple pasteboard types since
        // some apps (Cursor, VS Code) may only provide RTF or HTML, not plain text.
        var pastedText: String? = nil
        if let text = pb.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pastedText = text
        } else if let rtfData = pb.data(forType: .rtf),
                  let attrString = NSAttributedString(rtf: rtfData, documentAttributes: nil) {
            let text = attrString.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { pastedText = text }
        } else if let htmlData = pb.data(forType: .html),
                  let attrString = try? NSAttributedString(
                      data: htmlData,
                      options: [.documentType: NSAttributedString.DocumentType.html],
                      documentAttributes: nil) {
            let text = attrString.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { pastedText = text }
        }

        if let text = pastedText {
            newPromptText.append(text)
        }

        return true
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
        prompt.skyHour = Calendar.current.component(.hour, from: Date())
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

        // Clear input text (but keep bubble visible during animation)
        newPromptText = ""
        Defaults[.promptDraftText] = ""
        pendingAttachments = []
        clearTemplateMode()

        // Phase 1: Quick spring-drop so Enter feels immediate.
        withAnimation(.spring(response: 0.22, dampingFraction: 0.76)) {
            submitDropOffset = 42
            submitBubbleScale = 0.9
            submitBubbleOpacity = 0
        }

        // Phase 2: Insert card after bubble has moved down
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            recentlySubmittedId = prompt.id
            withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) {
                savedPrompts.insert(prompt, at: 0)
            }

            // Auto-prune: keep max 200 unsaved prompts to prevent unbounded growth
            let unsavedCount = savedPrompts.filter({ !$0.isSaved }).count
            if unsavedCount > 200 {
                var removed = 0
                let toRemove = unsavedCount - 200
                for i in stride(from: savedPrompts.count - 1, through: 0, by: -1) {
                    guard removed < toRemove else { break }
                    if !savedPrompts[i].isSaved {
                        PromptImageManager.deleteAll(fileNames: savedPrompts[i].imageFileNames)
                        savedPrompts.remove(at: i)
                        removed += 1
                    }
                }
            }

            // Fade the blue highlight on the new card
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(.easeOut(duration: 0.8)) {
                    recentlySubmittedId = nil
                }
            }
        }

        // Phase 3: Return with a small spring so it feels bouncy.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.7)) {
                submitDropOffset = 0
                submitBubbleScale = 1
                submitBubbleOpacity = 1
            }
        }
    }

    private func copyPrompt(_ prompt: PromptItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        // Collect all items first — writeObjects replaces contents,
        // so we must write text + images in a single call.
        var items: [NSPasteboardWriting] = []

        if !prompt.content.isEmpty {
            items.append(prompt.content as NSString)
        }

        for fileName in prompt.imageFileNames {
            if PromptImageManager.isImageFile(fileName),
               let data = prompt.getImageData(named: fileName),
               let img = NSImage(data: data) {
                items.append(img)
            } else {
                let url = PromptItem.promptImageDirectory.appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: url.path) {
                    items.append(url as NSURL)
                }
            }
        }

        if !items.isEmpty {
            pasteboard.writeObjects(items)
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
            if expandedPromptId == prompt.id {
                // Collapsing — auto-save any edits
                saveEdit(prompt)
                expandedPromptId = nil
            } else {
                // Expanding — enter inline edit mode
                startEditing(prompt)
            }
        }
    }

    private func startEditing(_ prompt: PromptItem) {
        editText = prompt.content
        editingPromptId = prompt.id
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
        // Collect images from the prompt's saved image files
        var images: [NSImage] = []
        for fileName in prompt.imageFileNames {
            if PromptImageManager.isImageFile(fileName),
               let data = prompt.getImageData(named: fileName),
               let img = NSImage(data: data) {
                images.append(img)
            }
        }

        vm.close()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            app.app.activate()

            var delay: Double = 0.5

            // Paste each image individually as PNG data
            for image in images {
                let currentDelay = delay
                DispatchQueue.main.asyncAfter(deadline: .now() + currentDelay) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    if let tiffData = image.tiffRepresentation,
                       let bitmap = NSBitmapImageRep(data: tiffData),
                       let pngData = bitmap.representation(using: .png, properties: [:]) {
                        let item = NSPasteboardItem()
                        item.setData(pngData, forType: .png)
                        item.setData(tiffData, forType: .tiff)
                        pb.writeObjects([item])
                    }
                    Self.simulateCmdV()
                }
                delay += 0.6
            }

            // Paste text last
            let text = prompt.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                let textDelay = delay
                DispatchQueue.main.asyncAfter(deadline: .now() + textDelay) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    Self.simulateCmdV()
                }
            }
        }

        if Defaults[.removePromptAfterSend] {
            withAnimation(.smooth(duration: 0.1)) {
                savedPrompts.removeAll { $0.id == prompt.id }
            }
        }
    }

    /// Simulate Cmd+V keystroke.
    private static func simulateCmdV() {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        else { return }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    /// Send the current input (text + pending attachments) directly to a running app.
    /// Images are pasted as PNG data (one Cmd+V per image), then text is pasted last.
    private func sendInputToApp(_ app: AIApp) {
        let text = newPromptText.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = pendingAttachments.compactMap { $0.image }
        let fileAttachments = pendingAttachments.filter { !$0.isImage && $0.sourceURL != nil }

        // Clear the input immediately
        withAnimation(.smooth(duration: 0.12)) {
            newPromptText = ""
            pendingAttachments.removeAll()
        }

        vm.close()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            app.app.activate()

            var delay: Double = 0.5

            // Paste each image individually as PNG data.
            // Most chat apps (Claude, Cursor, ChatGPT) read PNG from paste events.
            for image in images {
                let currentDelay = delay
                DispatchQueue.main.asyncAfter(deadline: .now() + currentDelay) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    if let tiffData = image.tiffRepresentation,
                       let bitmap = NSBitmapImageRep(data: tiffData),
                       let pngData = bitmap.representation(using: .png, properties: [:]) {
                        let item = NSPasteboardItem()
                        item.setData(pngData, forType: .png)
                        item.setData(tiffData, forType: .tiff)
                        pb.writeObjects([item])
                    }
                    Self.simulateCmdV()
                }
                delay += 0.6
            }

            // Paste file attachments (non-images) as file URLs
            for attachment in fileAttachments {
                if let url = attachment.sourceURL {
                    let currentDelay = delay
                    DispatchQueue.main.asyncAfter(deadline: .now() + currentDelay) {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.writeObjects([url as NSURL])
                        Self.simulateCmdV()
                    }
                    delay += 0.6
                }
            }

            // Paste text last
            if !text.isEmpty {
                let textDelay = delay
                DispatchQueue.main.asyncAfter(deadline: .now() + textDelay) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    Self.simulateCmdV()
                }
            }
        }
    }

    /// Stacked app icon button for the main input toolbar.
    /// Uses popover matching the saved card style. Rendered outside conditionals
    /// so the popover isn't destroyed by SwiftUI view identity changes.
    @ViewBuilder
    private func inputAppIconStack() -> some View {
        let apps = runningAIApps
        let visibleApps = Array(apps.prefix(3))
        let count = visibleApps.count

        Button {
            inputSentAppIds = []
            showInputAppPicker.toggle()
        } label: {
            HStack(spacing: 3) {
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
                            x: CGFloat(index) * (isInputStackHovered ? 5 : 3),
                            y: CGFloat(index) * (isInputStackHovered ? 0 : -1.5)
                        )
                        .zIndex(Double(count - index))
                    }
                }
                .frame(
                    width: CGFloat(max(count - 1, 0)) * (isInputStackHovered ? 5 : 3) + 15,
                    height: 18,
                    alignment: .leading
                )

                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))
            }
            .padding(.horizontal, 5)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.1))
            )
            .animation(.easeInOut(duration: 0.12), value: isInputStackHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isInputStackHovered = hovering
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .help("Send to app")
        .popover(isPresented: $showInputAppPicker, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                    Button {
                        sendInputToApp(app)
                        withAnimation(.easeInOut(duration: 0.12)) {
                            _ = inputSentAppIds.insert(app.id)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showInputAppPicker = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if let nsImage = app.app.icon {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .frame(width: 20, height: 20)
                            } else {
                                Image(systemName: app.icon)
                                    .frame(width: 20, height: 20)
                            }
                            Text(app.name)
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            if inputSentAppIds.contains(app.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.green)
                            } else if index < 3 {
                                Text("⌘\(index + 1)")
                                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.3))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(hoveredInputAppId == app.id ? Color.primary.opacity(0.1) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredInputAppId = hovering ? app.id : nil
                        if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                    }
                }
            }
            .padding(.vertical, 4)
            .frame(minWidth: 170)
        }
        .onChange(of: showInputAppPicker) { _, isShowing in
            if !isShowing { hoveredInputAppId = nil }
            vm.isAppPickerPopoverActive = isShowing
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
        }
        selectTab(.custom(list.id))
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
        }
        if case .custom(let id) = activeTab, id == listId {
            selectTab(.saved)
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
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onSaveEdit: () -> Void
    let onCancelEdit: () -> Void
    let onSendToApp: (AIApp) -> Void
    let onToggleSave: () -> Void
    let onMoveToList: (UUID?) -> Void
    let onRemoveImage: (String) -> Void
    let onUseTemplate: () -> Void

    @EnvironmentObject var vm: DynamicIslandViewModel

    @State private var isSaveButtonHovered = false
    @State private var isCopyButtonHovered = false
    @State private var isEditButtonHovered = false
    @State private var isTemplateButtonHovered = false
    @State private var isCardHovered = false
    @State private var isStackHovered = false
    @State private var showAppPicker = false
    @State private var sentAppIds: Set<String> = []
    @State private var hoveredAppId: String?
    @FocusState private var isEditFocused: Bool

    private var hasTemplateSlots: Bool {
        prompt.content.range(of: "\\{\\{[^}]+\\}\\}", options: .regularExpression) != nil
    }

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
            if isExpanded {
                // EXPANDED: TextEditor + images below — compact like Cursor's queue
                VStack(alignment: .leading, spacing: 4) {
                    TextEditor(text: $editText)
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.9))
                        .lineSpacing(2)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .focused($isEditFocused)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .padding(.top, 2)
                        .onAppear { isEditFocused = true }

                    // Larger thumbnails below text when editing
                    if !prompt.imageFileNames.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(prompt.imageFileNames, id: \.self) { fileName in
                                    ZStack(alignment: .topTrailing) {
                                        if PromptImageManager.isImageFile(fileName), let image = prompt.getImage(named: fileName) {
                                            Image(nsImage: image)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 52, height: 52)
                                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        } else {
                                            VStack(spacing: 2) {
                                                Image(systemName: "doc.fill")
                                                    .font(.system(size: 16))
                                                    .foregroundColor(.white.opacity(0.7))
                                                Text(fileName.count > 12 ? String(fileName.prefix(10)) + "…" : fileName)
                                                    .font(.system(size: 8))
                                                    .foregroundColor(.white.opacity(0.5))
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 52, height: 52)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(Color.white.opacity(0.08))
                                            )
                                        }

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
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            } else {
                // COLLAPSED: Square thumbnails left, text right, actions far right
                HStack(alignment: .center, spacing: 8) {
                    if prompt.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundColor(.white.opacity(0.35))
                    }

                    // Small square image thumbnails
                    if !prompt.imageFileNames.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(prompt.imageFileNames.prefix(3), id: \.self) { fileName in
                                if PromptImageManager.isImageFile(fileName), let image = prompt.getImage(named: fileName) {
                                    Image(nsImage: image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 24, height: 24)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                } else {
                                    Image(systemName: "doc.fill")
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.5))
                                        .frame(width: 24, height: 24)
                                        .background(
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .fill(Color.white.opacity(0.08))
                                        )
                                }
                            }
                            if prompt.imageFileNames.count > 3 {
                                Text("+\(prompt.imageFileNames.count - 3)")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.white.opacity(0.35))
                            }
                        }
                    }

                    // Bookmark indicator
                    if prompt.isSaved {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 8))
                            .foregroundColor(.yellow.opacity(0.45))
                    }

                    // Single-line text
                    Text(prompt.content.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(.white.opacity(0.75))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    // Quick actions on hover
                    if isCardHovered || showAppPicker {
                        HStack(spacing: 2) {
                            appIconStack(apps: runningAIApps, onSelect: onSendToApp)

                            Button(action: { onCopy() }) {
                                Image(systemName: "square.on.square")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.5))
                                    .frame(width: 24, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.white.opacity(isCopyButtonHovered ? 0.1 : 0))
                                    )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                withAnimation(.easeInOut(duration: 0.1)) { isCopyButtonHovered = hovering }
                            }
                            .pointerCursor()
                            .help("Copy")

                            Button(action: { onEdit() }) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.5))
                                    .frame(width: 24, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.white.opacity(isEditButtonHovered ? 0.1 : 0))
                                    )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                withAnimation(.easeInOut(duration: 0.1)) { isEditButtonHovered = hovering }
                            }
                            .pointerCursor()
                            .help("Edit")

                            if hasTemplateSlots {
                                Button(action: { onUseTemplate() }) {
                                    Image(systemName: "rectangle.and.pencil.and.ellipsis")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(.white.opacity(0.5))
                                        .frame(width: 24, height: 24)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(Color.white.opacity(isTemplateButtonHovered ? 0.1 : 0))
                                        )
                                }
                                .buttonStyle(.plain)
                                .onHover { hovering in
                                    withAnimation(.easeInOut(duration: 0.1)) { isTemplateButtonHovered = hovering }
                                }
                                .pointerCursor()
                                .help("Use as template")
                            }

                            Button(action: { onToggleSave() }) {
                                Image(systemName: prompt.isSaved ? "bookmark.fill" : "bookmark")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(prompt.isSaved ? .yellow.opacity(0.6) : .white.opacity(0.5))
                                    .frame(width: 24, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.white.opacity(isSaveButtonHovered ? 0.1 : 0))
                                    )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                withAnimation(.easeInOut(duration: 0.1)) { isSaveButtonHovered = hovering }
                            }
                            .pointerCursor()
                            .help(prompt.isSaved ? "Unsave" : "Save")
                        }
                        .onTapGesture {}
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }

            // Expanded action bar — always shown when expanded (editing is inline)
            if isExpanded {
                actionBar
            }
        }
        .animation(.smooth(duration: 0.1), value: isCardHovered)
        .frame(minHeight: isExpanded ? 0 : 32, maxHeight: isExpanded ? .none : 44)
        .clipped()
        .background(
            // Sky tint from when prompt was saved — fades in on hover
            Group {
                if let hour = prompt.skyHour {
                    let sky = PromptItem.skyColors(for: hour)
                    LinearGradient(
                        colors: [sky.top.opacity(0.3), sky.bottom.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .opacity(isCardHovered || isExpanded ? 1 : 0)
        )
        .background(
            // Subtle base tint — barely visible when not hovered
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(isCardHovered || isExpanded ? 0.06 : 0.02))
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .scaleEffect(isCardHovered ? 1.015 : 1.0)
        .shadow(
            color: .black.opacity(isCardHovered ? 0.15 : 0),
            radius: isCardHovered ? 8 : 0, x: 0, y: 2
        )
        .pointerCursor()
        .onTapGesture { onTap() }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.2)) { isCardHovered = hovering }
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

            HStack(spacing: 6) {
                // Saved / Pin indicators
                if prompt.isSaved {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.yellow.opacity(0.5))
                }
                if prompt.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.yellow.opacity(0.6))
                }

                // Metadata
                if let lastUsed = relativeLastUsed {
                    Text(lastUsed)
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.2))
                }
                if prompt.useCount > 0 {
                    Text("\(prompt.useCount)x")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.2))
                }

                Spacer()

                // Send-to-app buttons
                appIconStack(apps: runningAIApps, onSelect: onSendToApp)

                // Copy
                cardActionButton(icon: "square.on.square", help: "Copy") { onCopy() }

                // Done — save edits and collapse
                cardActionButton(icon: "checkmark", help: "Done") { onSaveEdit() }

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
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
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
                                _ = sentAppIds.insert(app.id)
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
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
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
                .padding(.horizontal, 4)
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
