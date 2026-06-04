/*
 * NotchXP (DynamicIsland)
 * Copyright (C) 2024-2026 NotchXP Contributors
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <https://www.gnu.org/licenses/>.
 */

import AVFoundation
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI
import SkyLightWindow

@main
struct DynamicNotchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Default(.menubarIcon) var showMenuBarIcon
    @Default(.windowPlacementMode) var windowPlacementMode
    @Environment(\.openWindow) var openWindow

    private var swiftUIMenuBarInsertion: Binding<Bool> {
        Binding(
            get: { showMenuBarIcon && windowPlacementMode != .menuBarDropDown },
            set: { newValue in
                // Ignore SwiftUI write-backs while drop-down mode is active;
                // otherwise MenuBarExtra teardown can incorrectly persist the
                // user setting to false and hide all menu bar entry points.
                guard windowPlacementMode != .menuBarDropDown else { return }
                showMenuBarIcon = newValue
            }
        )
    }

    var body: some Scene {
        MenuBarExtra("dynamic.island", systemImage: "square.on.square", isInserted: swiftUIMenuBarInsertion) {
            Button("Settings") {
                SettingsWindowController.shared.showWindow()
            }
            Divider()
            Button("Restart NotchXP") {
                guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return }

                let workspace = NSWorkspace.shared

                if let appURL = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier)
                {

                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.createsNewApplicationInstance = true

                    workspace.openApplication(at: appURL, configuration: configuration)
                }

                NSApplication.shared.terminate(self)
            }
            Button("Quit", role: .destructive) {
                NSApplication.shared.terminate(self)
            }
            .keyboardShortcut(KeyEquivalent("Q"), modifiers: .command)
        }
    }

    @CommandsBuilder
    var commands: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                SettingsWindowController.shared.showWindow()
            }
        }
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

extension AppDelegate {
    private static weak var _shared: AppDelegate?

    static var shared: AppDelegate? {
        _shared ?? NSApplication.shared.delegate as? AppDelegate
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private let promptOnlyMode = true
    var statusItem: NSStatusItem?
    var windows: [NSScreen: NSWindow] = [:]
    var viewModels: [NSScreen: DynamicIslandViewModel] = [:]
    var window: NSWindow?
    let vm: DynamicIslandViewModel = .init()
    @ObservedObject var coordinator = DynamicIslandViewCoordinator.shared
    var whatsNewWindow: NSWindow?
    var timer: Timer?
    let bluetoothAudioManager = BluetoothAudioManager.shared
    let idleAnimationManager = IdleAnimationManager.shared
    let mediaControlsStateCoordinator = MediaControlsStateCoordinator.shared
    let systemTimerBridge = SystemTimerBridge.shared
    var closeNotchWorkItem: DispatchWorkItem?
    private var previousScreens: [NSScreen]?
    private var onboardingWindowController: NSWindowController?
    private var cancellables = Set<AnyCancellable>()
    private var windowsHiddenForLock = false
    private var optionalShortcutHandlersRegistered = false
    private weak var focusWithoutDevToolsMenuItem: NSMenuItem?
    private weak var focusUseDevToolsMenuItem: NSMenuItem?
    private var statusMenu: NSMenu?
    private var dropDownOutsideClickGlobalMonitor: Any?
    private var dropDownOutsideClickLocalMonitor: Any?
    private var ignoreOutsideClickUntil: Date = .distantPast
    private var pendingDropDownHideWorkItem: DispatchWorkItem?
    
    // Debouncing mechanism for window size updates
    private var windowSizeUpdateWorkItem: DispatchWorkItem?

    
    private func debouncedUpdateWindowSize() {
        // Cancel any existing work item
        windowSizeUpdateWorkItem?.cancel()
        
        // Create new work item with delay
        let workItem = DispatchWorkItem { [weak self] in
            self?.updateWindowSizeIfNeeded()
        }
        
        // Store reference and schedule
        windowSizeUpdateWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        installTopMenuItemsIfNeeded()
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        // Cancel any pending window size updates
        windowSizeUpdateWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc func onScreenLocked(_: Notification) {
        print("Screen locked")
        hideWindowsForLock()
    }

    @objc func onScreenUnlocked(_: Notification) {
        print("Screen unlocked")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            self.restoreWindowsAfterLock()
            self.adjustWindowPosition(changeAlpha: true)
        }
    }

    private func hideWindowsForLock() {
        guard !windowsHiddenForLock else { return }
        windowsHiddenForLock = true

        if Defaults[.showOnAllDisplays] {
            for window in windows.values {
                window.alphaValue = 0
                window.orderOut(nil)
            }
        } else if let window = window {
            window.alphaValue = 0
            window.orderOut(nil)
        }
    }

    private func restoreWindowsAfterLock() {
        guard windowsHiddenForLock else { return }
        windowsHiddenForLock = false

        if Defaults[.showOnAllDisplays] {
            for window in windows.values {
                window.orderFrontRegardless()
                window.alphaValue = 1
            }
        } else if let window = window {
            window.orderFrontRegardless()
            window.alphaValue = 1
        }
    }
    
    private func cleanupWindows(shouldInvert: Bool = false) {
        if shouldInvert ? !Defaults[.showOnAllDisplays] : Defaults[.showOnAllDisplays] {
            for window in windows.values {
                window.close()
                NotchSpaceManager.shared.notchSpace.windows.remove(window)
            }
            windows.removeAll()
            viewModels.removeAll()
        } else if let window = window {
            window.close()
            NotchSpaceManager.shared.notchSpace.windows.remove(window)
            self.window = nil
        }
    }

    private func createDynamicIslandWindow(for screen: NSScreen, with viewModel: DynamicIslandViewModel)
        -> NSWindow
    {
        // Use the current required size instead of always using openNotchSize
        let baseSize = calculateRequiredNotchSize()
        let requiredSize = adjustedSizeForScreen(baseSize, screen: screen)
        
        let window = DynamicIslandWindow(
            contentRect: NSRect(
                x: 0, y: 0, width: requiredSize.width, height: requiredSize.height),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow],
            backing: .buffered,
            defer: false
        )

        window.animationBehavior = .none
        
        window.contentView = FirstMouseHostingView(
            rootView: ContentView()
                .environmentObject(viewModel)
                //.moveToSky()
        )
        
        window.orderFrontRegardless()
        NotchSpaceManager.shared.notchSpace.windows.insert(window)
        //SkyLightOperator.shared.delegateWindow(window)
        return window
    }

    private func positionWindow(_ window: NSWindow, on screen: NSScreen, changeAlpha: Bool = false)
    {
        if changeAlpha {
            window.alphaValue = 0
        }

        let origin = windowOrigin(for: screen, size: window.frame.size)
        
        window.setFrame(NSRect(
            x: origin.x,
            y: origin.y,
            width: window.frame.width,
            height: window.frame.height
        ), display: false)

        if shouldShowWindow(window, on: screen) {
            // Ensure the window is ordered to the front so it's actually visible
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
        }
        
        if changeAlpha {
            window.alphaValue = 1
        }
    }
    
    private func updateWindowSizeIfNeeded() {
        // Calculate required size based on current state
        let requiredSize = calculateRequiredNotchSize()
        let animateResize = shouldAnimateResize(for: requiredSize)
        resizeWindows(to: requiredSize, animated: animateResize, force: false)
    }

    private func updateWindowSizeForTabSwitch() {
        let requiredSize = calculateRequiredNotchSize()
        resizeWindows(to: requiredSize, animated: false, force: true)
    }
    
    private func calculateRequiredNotchSize() -> CGSize {
        // Check if inline sneak peek is showing and notch is closed
        let isInlineSneakPeekActive = vm.notchState == .closed && 
                                      coordinator.expandingView.show && 
                                      (coordinator.expandingView.type == .music || coordinator.expandingView.type == .timer) && 
                                      Defaults[.enableSneakPeek] && 
                                      Defaults[.sneakPeekStyles] == .inline
        
        // If inline sneak peek is active, use a wider width to accommodate the expanded content
        if isInlineSneakPeekActive {
            // Calculate required width for inline sneak peek:
            // Album art (~32) + Middle section (380) + Visualizer (~32) + horizontal padding (28) + clip shape margin (12)
            let inlineSneakPeekWidth: CGFloat = 460
            return CGSize(width: inlineSneakPeekWidth, height: vm.effectiveClosedNotchHeight)
        }
        
        // Use minimalistic or normal size based on settings
        var baseSize = Defaults[.enableMinimalisticUI] ? minimalisticOpenNotchSize : openNotchSize
        
        // Use a consistent height for different view types
        if coordinator.currentView == .home {
            baseSize.height = max(coordinator.promptPreferredHeight, baseSize.height)
        } else if coordinator.currentView == .timer {
            baseSize.height = 250 // Extra space for timer presets
        }
        
        let adjustedContentSize = statsAdjustedNotchSize(
            from: baseSize,
            isStatsTabActive: coordinator.currentView == .stats,
            secondRowProgress: coordinator.statsSecondRowExpansion
        )
        var result = addShadowPadding(
            to: adjustedContentSize,
            isMinimalistic: Defaults[.enableMinimalisticUI]
        )

        return result
    }

    /// Adjusts a base notch size for a specific screen by adding Dynamic Island
    /// shadow insets and top-offset only when the screen lacks a physical notch
    /// and the user has chosen the Dynamic Island style.
    private func adjustedSizeForScreen(_ baseSize: CGSize, screen: NSScreen) -> CGSize {
        guard shouldUseDynamicIslandMode(for: screen.localizedName) else {
            return baseSize
        }
        var adjusted = baseSize
        adjusted.width += dynamicIslandShadowInset * 2
        adjusted.height += dynamicIslandTopOffset
        return adjusted
    }

    func ensureWindowSize(_ size: CGSize, animated: Bool, force: Bool = false) {
        resizeWindows(to: size, animated: animated, force: force)
    }

    private func resizeWindows(to size: CGSize, animated: Bool, force: Bool) {
        guard size.width > 0, size.height > 0 else { return }

        if Defaults[.showOnAllDisplays] {
            for (screen, window) in windows {
                let screenSize = adjustedSizeForScreen(size, screen: screen)
                if force || window.frame.size != screenSize {
                    resizeWindow(window, on: screen, to: screenSize, animated: animated)
                }
            }
        } else if let window {
            let screen = window.screen ?? NSScreen.screens.first { $0.frame.intersects(window.frame) } ?? NSScreen.main ?? NSScreen.screens.first
            guard let screen else { return }
            let screenSize = adjustedSizeForScreen(size, screen: screen)
            if force || window.frame.size != screenSize {
                resizeWindow(window, on: screen, to: screenSize, animated: animated)
            }
        }
    }

    private func resizeWindow(_ window: NSWindow, on screen: NSScreen, to size: CGSize, animated: Bool) {
        let screenFrame = screen.frame
        // Clamp width to screen width so the notch never extends beyond screen edges on scaled displays
        let clampedWidth = min(size.width, screenFrame.width)
        let clampedHeight = min(size.height, screenFrame.height)
        let targetSize = CGSize(width: clampedWidth, height: clampedHeight)
        let origin = windowOrigin(for: screen, size: targetSize)
        let targetFrame = NSRect(x: origin.x, y: origin.y, width: clampedWidth, height: clampedHeight)

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                window.animator().setFrame(targetFrame, display: true)
            }
        } else {
            window.setFrame(targetFrame, display: true)
        }
    }

    private func shouldAnimateResize(for newSize: CGSize) -> Bool {
        return true
    }

    private func shouldShowWindow(_ window: NSWindow, on screen: NSScreen) -> Bool {
        guard Defaults[.windowPlacementMode] == .menuBarDropDown else { return true }
        if Defaults[.showOnAllDisplays] {
            return viewModels[screen]?.notchState == .open
        }
        return vm.notchState == .open
    }

    private func isMenuBarDropDownOpen() -> Bool {
        if Defaults[.showOnAllDisplays] {
            return viewModels.values.contains { $0.notchState == .open }
        }
        return vm.notchState == .open
    }

    private func closeMenuBarDropDownWindows(animatedHide: Bool = true) {
        pendingDropDownHideWorkItem?.cancel()
        pendingDropDownHideWorkItem = nil

        if Defaults[.showOnAllDisplays] {
            for model in viewModels.values {
                model.close()
            }
            let hideWindows = { [weak self] in
                guard let self else { return }
                for window in self.windows.values {
                    window.orderOut(nil)
                }
            }
            if animatedHide {
                let workItem = DispatchWorkItem {
                    hideWindows()
                }
                pendingDropDownHideWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: workItem)
            } else {
                hideWindows()
            }
        } else {
            vm.close()
            let hideWindow = { [weak self] in
                self?.window?.orderOut(nil)
            }
            if animatedHide {
                let workItem = DispatchWorkItem {
                    hideWindow()
                }
                pendingDropDownHideWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: workItem)
            } else {
                hideWindow()
            }
        }
    }

    private func activateAndFocusDropDownWindows() {
        NSApp.activate(ignoringOtherApps: true)
        if Defaults[.showOnAllDisplays] {
            windows.values.first?.makeKeyAndOrderFront(nil)
        } else {
            window?.makeKeyAndOrderFront(nil)
        }
    }

    private func targetDropDownScreen() -> NSScreen? {
        let mousePoint = NSEvent.mouseLocation
        if let screenAtPointer = windows.keys.first(where: { $0.frame.contains(mousePoint) }) {
            return screenAtPointer
        }
        return windows.keys.first ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func pointIsInsideAnyDropDownWindow(_ point: NSPoint) -> Bool {
        if Defaults[.showOnAllDisplays] {
            for window in windows.values where window.isVisible {
                if window.frame.contains(point) { return true }
            }
            return false
        }
        guard let window, window.isVisible else { return false }
        return window.frame.contains(point)
    }

    private func updateDropDownOutsideClickMonitoring() {
        let shouldMonitor = Defaults[.windowPlacementMode] == .menuBarDropDown && isMenuBarDropDownOpen()
        if shouldMonitor {
            installDropDownOutsideClickMonitoringIfNeeded()
        } else {
            removeDropDownOutsideClickMonitoring()
        }
    }

    private func installDropDownOutsideClickMonitoringIfNeeded() {
        if dropDownOutsideClickGlobalMonitor == nil {
            dropDownOutsideClickGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleDropDownOutsideClick()
                }
            }
        }

        if dropDownOutsideClickLocalMonitor == nil {
            dropDownOutsideClickLocalMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                self?.handleDropDownOutsideClick()
                return event
            }
        }
    }

    private func removeDropDownOutsideClickMonitoring() {
        if let monitor = dropDownOutsideClickGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            dropDownOutsideClickGlobalMonitor = nil
        }
        if let monitor = dropDownOutsideClickLocalMonitor {
            NSEvent.removeMonitor(monitor)
            dropDownOutsideClickLocalMonitor = nil
        }
    }

    private func handleDropDownOutsideClick() {
        guard Defaults[.windowPlacementMode] == .menuBarDropDown else { return }
        guard isMenuBarDropDownOpen() else { return }
        guard Date() >= ignoreOutsideClickUntil else { return }
        let point = NSEvent.mouseLocation
        guard !pointIsInsideAnyDropDownWindow(point) else { return }
        closeMenuBarDropDownWindows(animatedHide: true)
        updateDropDownOutsideClickMonitoring()
    }

    @MainActor
    func toggleWindowFromMenuBar() {
        pendingDropDownHideWorkItem?.cancel()
        pendingDropDownHideWorkItem = nil

        if Defaults[.showOnAllDisplays] {
            let hasOpenWindow = viewModels.values.contains { $0.notchState == .open }
            if hasOpenWindow {
                closeMenuBarDropDownWindows(animatedHide: true)
            } else {
                // Ignore the click used to open the drop-down so it does not
                // immediately register as an outside click and close.
                ignoreOutsideClickUntil = Date().addingTimeInterval(0.65)
                adjustWindowPosition(changeAlpha: false)
                let targetScreen = targetDropDownScreen()
                for (screen, model) in viewModels {
                    if screen == targetScreen {
                        model.open()
                    } else {
                        model.close()
                    }
                }
                for (screen, window) in windows {
                    if screen == targetScreen {
                        window.orderFrontRegardless()
                    } else {
                        window.orderOut(nil)
                    }
                }
                if let targetScreen, let targetWindow = windows[targetScreen] {
                    NSApp.activate(ignoringOtherApps: true)
                    targetWindow.makeKeyAndOrderFront(nil)
                } else {
                    activateAndFocusDropDownWindows()
                }
            }
            updateDropDownOutsideClickMonitoring()
            return
        }

        if vm.notchState == .open {
            closeMenuBarDropDownWindows(animatedHide: true)
        } else {
            // Ignore the click used to open the drop-down so it does not
            // immediately register as an outside click and close.
            ignoreOutsideClickUntil = Date().addingTimeInterval(0.65)
            adjustWindowPosition(changeAlpha: false)
            vm.open()
            window?.orderFrontRegardless()
            activateAndFocusDropDownWindows()
        }
        updateDropDownOutsideClickMonitoring()
    }

    private func windowOrigin(for screen: NSScreen, size: CGSize) -> CGPoint {
        let screenFrame = screen.frame
        switch Defaults[.windowPlacementMode] {
        case .notch:
            let centerX = screenFrame.midX
            return CGPoint(
                x: centerX - (size.width / 2),
                y: screenFrame.maxY - size.height
            )
        case .menuBarDropDown:
            let visibleFrame = screen.visibleFrame
            let horizontalPadding: CGFloat = 12
            let verticalPadding: CGFloat = 6
            let x = max(
                visibleFrame.minX + horizontalPadding,
                min(visibleFrame.maxX - size.width - horizontalPadding, screenFrame.maxX - size.width - horizontalPadding)
            )
            let y = max(
                visibleFrame.minY,
                visibleFrame.maxY - size.height - verticalPadding
            )
            return CGPoint(x: x, y: y)
        }
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate._shared = self

        // Register as Services provider for "Save to NotchXP" context menu item
        NSApp.servicesProvider = self
        NSApp.registerServicesMenuSendTypes([.string], returnTypes: [])

        // Migrate legacy progress bar settings
        Defaults.Keys.migrateProgressBarStyle()
        Defaults.Keys.migrateMusicAuxControls()
        Defaults.Keys.migrateMusicControlSlots()
        Defaults.Keys.migrateThirdPartyDDCIntegration()

        Defaults.publisher(.enableThirdPartyDDCIntegration, options: [])
            .sink { _ in
                Defaults.Keys.syncLegacyThirdPartyDDCKeys()
            }
            .store(in: &cancellables)

        Defaults.publisher(.thirdPartyDDCProvider, options: [])
            .sink { _ in
                Defaults.Keys.syncLegacyThirdPartyDDCKeys()
            }
            .store(in: &cancellables)
        
        // Initialize idle animations only for full-feature mode.
        if !promptOnlyMode {
            idleAnimationManager.initializeDefaultAnimations()
        }

        applySelectedAppIcon()
        installTopMenuItemsIfNeeded()
        updateMenuBarStatusItemMode()

        Defaults.publisher(.focusMonitoringMode, options: [])
            .sink { [weak self] _ in
                self?.updateFocusMenuState()
            }
            .store(in: &cancellables)

        Defaults.publisher(.menubarIcon, options: [])
            .sink { [weak self] _ in
                self?.updateMenuBarStatusItemMode()
            }
            .store(in: &cancellables)

        Defaults.publisher(.windowPlacementMode, options: [])
            .sink { [weak self] _ in
                self?.updateMenuBarStatusItemMode()
            }
            .store(in: &cancellables)
        

        // Observe tab changes - use immediate resize to keep the notch pinned
        // Deferred to next run loop tick because @Published fires on willSet,
        // so coordinator.currentView still holds the OLD value at emission time.
        coordinator.$currentView.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateWindowSizeForTabSwitch()
            }
        }.store(in: &cancellables)

        coordinator.$promptPreferredHeight
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.updateWindowSizeIfNeeded()
            }
            .store(in: &cancellables)
        
        if !promptOnlyMode {
            // Observe stats settings changes - use debounced updates
            Defaults.publisher(.enableStatsFeature, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)
            
            Defaults.publisher(.showCpuGraph, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)
            
            Defaults.publisher(.showMemoryGraph, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)
            
            Defaults.publisher(.showGpuGraph, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)
            
            Defaults.publisher(.showNetworkGraph, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)
            
            Defaults.publisher(.showDiskGraph, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)

            Defaults.publisher(.openNotchWidth, options: []).sink { [weak self] _ in
                self?.debouncedUpdateWindowSize()
            }.store(in: &cancellables)

            MemoryUsageMonitor.shared.startMonitoring()

            TimerManager.shared.$activeSource
                .combineLatest(TimerManager.shared.$isTimerActive)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.debouncedUpdateWindowSize()
                }
                .store(in: &cancellables)
        }

        Defaults.publisher(.enableShortcuts, options: []).sink { [weak self] change in
            Task { @MainActor [weak self] in
                guard let self else { return }
                KeyboardShortcuts.isEnabled = change.newValue
                self.updateFeatureShortcutAvailability()
            }
        }.store(in: &cancellables)

        Defaults.publisher(.enableTimerFeature, options: []).sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateFeatureShortcutAvailability()
            }
        }.store(in: &cancellables)
        
        // Observe minimalistic UI setting changes - trigger window resize
        Defaults.publisher(.enableMinimalisticUI, options: []).sink { [weak self] _ in
            // Update window size IMMEDIATELY (no debouncing) to prevent position shift
            self?.updateWindowSizeIfNeeded()
        }.store(in: &cancellables)

        Defaults.publisher(.windowPlacementMode, options: []).sink { [weak self] _ in
            self?.adjustWindowPosition(changeAlpha: true)
            self?.updateWindowSizeIfNeeded()
        }.store(in: &cancellables)
        

        // Note: Polling setting removed - now uses event-driven private API detection only

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenConfigurationDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            forName: Notification.Name.selectedScreenChanged, object: nil, queue: nil
        ) { [weak self] _ in
            self?.adjustWindowPosition(changeAlpha: true)
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.notchHeightChanged, object: nil, queue: nil
        ) { [weak self] _ in
            self?.adjustWindowPosition()
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.automaticallySwitchDisplayChanged, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self = self, let window = self.window else { return }
            DispatchQueue.main.async {
                window.alphaValue =
                    self.coordinator.selectedScreen == self.coordinator.preferredScreen ? 1 : 0
            }
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.showOnAllDisplaysChanged, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self = self else { return }
            self.cleanupWindows(shouldInvert: true)

            if !Defaults[.showOnAllDisplays] {
                let viewModel = self.vm
                let window = self.createDynamicIslandWindow(
                    for: NSScreen.main ?? NSScreen.screens.first!, with: viewModel)
                self.window = window
                self.adjustWindowPosition(changeAlpha: true)
            } else {
                self.adjustWindowPosition()
            }
        }

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(onScreenLocked(_:)),
            name: NSNotification.Name(rawValue: "com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(onScreenUnlocked(_:)),
            name: NSNotification.Name(rawValue: "com.apple.screenIsUnlocked"), object: nil)

        KeyboardShortcuts.onKeyDown(for: .toggleSneakPeek) { [weak self] in
            guard let self = self else { return }
            guard Defaults[.enableShortcuts] else { return }

            self.coordinator.toggleSneakPeek(
                status: !self.coordinator.sneakPeek.show,
                type: .music,
                duration: 3.0
            )
        }

        KeyboardShortcuts.onKeyDown(for: .toggleNotchOpen) { [weak self] in
            guard let self = self else { return }
            guard Defaults[.enableShortcuts] else { return }

            let mouseLocation = NSEvent.mouseLocation

            var viewModel = self.vm

            if Defaults[.showOnAllDisplays] {
                for screen in NSScreen.screens {
                    if screen.frame.contains(mouseLocation) {
                        if let screenViewModel = self.viewModels[screen] {
                            viewModel = screenViewModel
                            break
                        }
                    }
                }
            }

            self.closeNotchWorkItem?.cancel()
            self.closeNotchWorkItem = nil

            switch viewModel.notchState {
            case .closed:
                viewModel.open()

                let workItem = DispatchWorkItem { [weak viewModel] in
                    viewModel?.close()
                }
                self.closeNotchWorkItem = workItem

                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: workItem)
            case .open:
                viewModel.close()
            }
        }

        KeyboardShortcuts.onKeyDown(for: .captureSelectedText) { [weak self] in
            guard let self = self else { return }
            guard Defaults[.enableShortcuts] else { return }
            guard AXIsProcessTrusted() else { return }

            // Save current clipboard state
            let pasteboard = NSPasteboard.general
            let previousChangeCount = pasteboard.changeCount
            let previousContents = pasteboard.string(forType: .string)

            // Simulate Cmd+C to copy selected text
            let source = CGEventSource(stateID: .combinedSessionState)
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true) // 'c' key
            keyDown?.flags = .maskCommand
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
            keyUp?.flags = .maskCommand
            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)

            // Read the clipboard after a short delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                let newChangeCount = pasteboard.changeCount
                guard newChangeCount != previousChangeCount,
                      let capturedText = pasteboard.string(forType: .string),
                      !capturedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    // Nothing was copied — restore and bail
                    pasteboard.clearContents()
                    if let prev = previousContents {
                        pasteboard.setString(prev, forType: .string)
                    }
                    return
                }

                // Skip if duplicate of most recent prompt
                if let first = Defaults[.savedPrompts].first,
                   first.content == capturedText {
                    // Restore clipboard
                    pasteboard.clearContents()
                    if let prev = previousContents {
                        pasteboard.setString(prev, forType: .string)
                    }
                    return
                }

                // Create and insert new prompt item
                let trimmedText = capturedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = String(trimmedText.prefix(50))
                let item = PromptItem(
                    title: title,
                    content: trimmedText,
                    createdDate: Date()
                )
                Defaults[.savedPrompts].insert(item, at: 0)

                // Restore original clipboard
                pasteboard.clearContents()
                if let prev = previousContents {
                    pasteboard.setString(prev, forType: .string)
                }

                // Show confirmation animation
                self.coordinator.toggleSneakPeek(
                    status: true,
                    type: .textCapture,
                    duration: 1.5
                )
            }
        }

        KeyboardShortcuts.isEnabled = Defaults[.enableShortcuts]
        registerOptionalShortcutHandlers()
        updateFeatureShortcutAvailability()

        if !Defaults[.showOnAllDisplays] {
            if let screen = NSScreen.main ?? NSScreen.screens.first {
                let viewModel = self.vm
                let window = createDynamicIslandWindow(for: screen, with: viewModel)
                self.window = window
                adjustWindowPosition(changeAlpha: true)
            }
        } else {
            adjustWindowPosition(changeAlpha: true)
        }
        
        if coordinator.firstLaunch {
            DispatchQueue.main.async {
                self.showOnboardingWindow()
            }
            playWelcomeSound()
        }
        
        previousScreens = NSScreen.screens

    }

    private func installTopMenuItemsIfNeeded() {
        guard let mainMenu = NSApp.mainMenu else { return }
        if mainMenu.items.contains(where: { $0.identifier?.rawValue == "NotchXP.Focus.Menu" }) {
            updateFocusMenuState()
            return
        }

        let insertionIndex = preferredMenuInsertionIndex(in: mainMenu)

        let focusMenuItem = NSMenuItem(title: "Focus", action: nil, keyEquivalent: "")
        focusMenuItem.identifier = NSUserInterfaceItemIdentifier("NotchXP.Focus.Menu")
        let focusSubmenu = NSMenu(title: "Focus")

        let withoutDevTools = NSMenuItem(
            title: "Use without DevTools",
            action: #selector(selectFocusWithoutDevTools),
            keyEquivalent: ""
        )
        withoutDevTools.target = self

        let useDevTools = NSMenuItem(
            title: "Use DevTools",
            action: #selector(selectFocusUseDevTools),
            keyEquivalent: ""
        )
        useDevTools.target = self

        focusSubmenu.addItem(withoutDevTools)
        focusSubmenu.addItem(useDevTools)
        focusMenuItem.submenu = focusSubmenu
        mainMenu.insertItem(focusMenuItem, at: insertionIndex)

        focusWithoutDevToolsMenuItem = withoutDevTools
        focusUseDevToolsMenuItem = useDevTools

        let accessibilityMenuItem = NSMenuItem(title: "Accessibility", action: nil, keyEquivalent: "")
        accessibilityMenuItem.identifier = NSUserInterfaceItemIdentifier("NotchXP.Accessibility.Menu")
        let accessibilitySubmenu = NSMenu(title: "Accessibility")

        let requestAccessibility = NSMenuItem(
            title: "Request Accessibility Access",
            action: #selector(requestAccessibilityAccess),
            keyEquivalent: ""
        )
        requestAccessibility.target = self

        let openAccessibility = NSMenuItem(
            title: "Open Accessibility Settings",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        openAccessibility.target = self

        accessibilitySubmenu.addItem(requestAccessibility)
        accessibilitySubmenu.addItem(openAccessibility)
        accessibilityMenuItem.submenu = accessibilitySubmenu
        mainMenu.insertItem(accessibilityMenuItem, at: insertionIndex + 1)

        let permissionsMenuItem = NSMenuItem(title: "Permissions", action: nil, keyEquivalent: "")
        permissionsMenuItem.identifier = NSUserInterfaceItemIdentifier("NotchXP.Permissions.Menu")
        let permissionsSubmenu = NSMenu(title: "Permissions")

        let requestFullDisk = NSMenuItem(
            title: "Request Full Disk Access",
            action: #selector(requestFullDiskAccess),
            keyEquivalent: ""
        )
        requestFullDisk.target = self

        let openFullDisk = NSMenuItem(
            title: "Open Full Disk Access Settings",
            action: #selector(openFullDiskAccessSettings),
            keyEquivalent: ""
        )
        openFullDisk.target = self

        let openDevTools = NSMenuItem(
            title: "Open Developer Tools Settings",
            action: #selector(openDeveloperToolsSettingsFromMenu),
            keyEquivalent: ""
        )
        openDevTools.target = self

        permissionsSubmenu.addItem(requestFullDisk)
        permissionsSubmenu.addItem(openFullDisk)
        permissionsSubmenu.addItem(NSMenuItem.separator())
        permissionsSubmenu.addItem(openDevTools)
        permissionsMenuItem.submenu = permissionsSubmenu
        mainMenu.insertItem(permissionsMenuItem, at: insertionIndex + 2)

        updateFocusMenuState()
    }

    private func preferredMenuInsertionIndex(in mainMenu: NSMenu) -> Int {
        if let index = mainMenu.items.firstIndex(where: { $0.title == "Window" }) {
            return index
        }
        if let index = mainMenu.items.firstIndex(where: { $0.title == "Help" }) {
            return index
        }
        return max(mainMenu.numberOfItems, 0)
    }

    private func updateFocusMenuState() {
        let mode = Defaults[.focusMonitoringMode]
        focusWithoutDevToolsMenuItem?.state = mode == .withoutDevTools ? .on : .off
        focusUseDevToolsMenuItem?.state = mode == .useDevTools ? .on : .off
    }

    @objc private func selectFocusWithoutDevTools() {
        Defaults[.focusMonitoringMode] = .withoutDevTools
        updateFocusMenuState()
    }

    @objc private func selectFocusUseDevTools() {
        Defaults[.focusMonitoringMode] = .useDevTools
        updateFocusMenuState()
    }

    @objc private func requestAccessibilityAccess() {
        AccessibilityPermissionStore.shared.requestAuthorizationPrompt()
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityPermissionStore.shared.openSystemSettings()
    }

    @objc private func requestFullDiskAccess() {
        FullDiskAccessPermissionStore.shared.requestAccessPrompt()
    }

    @objc private func openFullDiskAccessSettings() {
        FullDiskAccessPermissionStore.shared.openSystemSettings()
    }

    @objc private func openDeveloperToolsSettingsFromMenu() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_DevTools",
            "x-apple.systempreferences:com.apple.preference.security"
        ]

        for candidate in urls {
            guard let url = URL(string: candidate) else { continue }
            if NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private func registerOptionalShortcutHandlers() {
        guard !optionalShortcutHandlersRegistered else { return }
        optionalShortcutHandlersRegistered = true

        KeyboardShortcuts.onKeyDown(for: .startDemoTimer) {
            guard Defaults[.enableShortcuts], Defaults[.enableTimerFeature] else { return }
            TimerManager.shared.startDemoTimer(duration: 300)
        }
    }

    @MainActor
    private func updateFeatureShortcutAvailability() {
        updateShortcut(.startDemoTimer, isEnabled: Defaults[.enableShortcuts] && Defaults[.enableTimerFeature])
    }

    @MainActor
    private func updateShortcut(_ name: KeyboardShortcuts.Name, isEnabled: Bool) {
        if isEnabled {
            KeyboardShortcuts.enable(name)
        } else {
            KeyboardShortcuts.disable(name)
        }
    }
    
    func playWelcomeSound() {
        let audioPlayer = AudioPlayer()
        audioPlayer.play(fileName: "dynamic", fileExtension: "m4a")
    }
    
    func deviceHasNotch() -> Bool {
        if #available(macOS 12.0, *) {
            for screen in NSScreen.screens {
                if screen.safeAreaInsets.top > 0 {
                    return true
                }
            }
        }
        return false
    }
    
    @objc func screenConfigurationDidChange() {
        let currentScreens = NSScreen.screens

        let screensChanged =
            currentScreens.count != previousScreens?.count
            || Set(currentScreens.map { $0.localizedName })
                != Set(previousScreens?.map { $0.localizedName } ?? [])
            || Set(currentScreens.map { $0.frame }) != Set(previousScreens?.map { $0.frame } ?? [])

        previousScreens = currentScreens
        
        if screensChanged {
            DispatchQueue.main.async { [weak self] in
                self?.cleanupWindows()
                self?.adjustWindowPosition()
            }
        }
    }
    
    @objc func adjustWindowPosition(changeAlpha: Bool = false) {
        if Defaults[.showOnAllDisplays] {
            let currentScreens = Set(NSScreen.screens)
            
            for screen in windows.keys where !currentScreens.contains(screen) {
                if let window = windows[screen] {
                    window.close()
                    NotchSpaceManager.shared.notchSpace.windows.remove(window)
                    windows.removeValue(forKey: screen)
                    viewModels.removeValue(forKey: screen)
                }
            }
            
            for screen in currentScreens {
                if windows[screen] == nil {
                    let viewModel = DynamicIslandViewModel(screen: screen.localizedName)
                    let window = createDynamicIslandWindow(for: screen, with: viewModel)
                    
                    windows[screen] = window
                    viewModels[screen] = viewModel
                }
                
                if let window = windows[screen], let viewModel = viewModels[screen] {
                    positionWindow(window, on: screen, changeAlpha: changeAlpha)
                    
                    if viewModel.notchState == .closed {
                        viewModel.close()
                    }
                }
            }
        } else {
            let selectedScreen: NSScreen

            if let preferredScreen = NSScreen.screens.first(where: {
                $0.localizedName == coordinator.preferredScreen
            }) {
                coordinator.selectedScreen = coordinator.preferredScreen
                selectedScreen = preferredScreen
            } else if let fallbackScreen = NSScreen.main ?? NSScreen.screens.first {
                coordinator.selectedScreen = fallbackScreen.localizedName
                selectedScreen = fallbackScreen
            } else {
                return
            }
            
            vm.screen = selectedScreen.localizedName
            vm.notchSize = getClosedNotchSize(screen: selectedScreen.localizedName)
            
            if window == nil {
                window = createDynamicIslandWindow(for: selectedScreen, with: vm)
            }
            
            if let window = window {
                positionWindow(window, on: selectedScreen, changeAlpha: changeAlpha)
                
                if vm.notchState == .closed {
                    vm.close()
                }
            }
        }
    }
    
    @objc func togglePopover(_ sender: Any?) {
        if window?.isVisible == true {
            window?.orderOut(nil)
        } else {
            window?.orderFrontRegardless()
        }
    }

    private func updateMenuBarStatusItemMode() {
        let shouldUseStatusItem = Defaults[.windowPlacementMode] == .menuBarDropDown
        if shouldUseStatusItem {
            installMenuBarStatusItemIfNeeded()
        } else {
            removeMenuBarStatusItem()
        }
        updateDropDownOutsideClickMonitoring()
    }

    private func installMenuBarStatusItemIfNeeded() {
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }
        guard let statusItem, let button = statusItem.button else { return }

        let image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "NotchXP")
        image?.isTemplate = true
        button.image = image
        button.action = #selector(handleStatusItemClick(_:))
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Toggle NotchXP", action: #selector(handleToggleFromStatusItem), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Settings", action: #selector(handleSettingsFromStatusItem), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q"))
        menu.items.first?.target = self
        menu.items.dropFirst(2).first?.target = self
        statusMenu = menu
    }

    private func removeMenuBarStatusItem() {
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
        self.statusMenu = nil
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        ignoreOutsideClickUntil = Date().addingTimeInterval(0.25)
        guard let event = NSApp.currentEvent else {
            toggleWindowFromMenuBar()
            return
        }

        if event.type == .rightMouseUp {
            guard let menu = statusMenu else { return }
            statusItem?.menu = menu
            sender.performClick(nil)
            DispatchQueue.main.async { [weak self] in
                self?.statusItem?.menu = nil
            }
            return
        }

        toggleWindowFromMenuBar()
    }

    @objc private func handleToggleFromStatusItem() {
        toggleWindowFromMenuBar()
    }

    @objc private func handleSettingsFromStatusItem() {
        SettingsWindowController.shared.showWindow()
    }
    
    @objc func showMenu() {
        statusItem?.menu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
    
    @objc func quitAction() {
        NSApplication.shared.terminate(nil)
    }

    
    
    private func showOnboardingWindow() {
        if onboardingWindowController == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 600),
                styleMask: [.titled, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.center()
            window.title = "Onboarding"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.contentView = NSHostingView(rootView: OnboardingView(
                onFinish: {
                    window.orderOut(nil)
                    NSApp.setActivationPolicy(.accessory)
                    window.close()
                    NSApp.deactivate()
                },
                onOpenSettings: {
                    window.close()
                    SettingsWindowController.shared.showWindow()
                }
            ))
            window.isRestorable = false
            window.identifier = NSUserInterfaceItemIdentifier("OnboardingWindow")

            ScreenCaptureVisibilityManager.shared.register(window, scope: .panelsOnly)

            onboardingWindowController = NSWindowController(window: window)
        }

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindowController?.window?.makeKeyAndOrderFront(nil)
        onboardingWindowController?.window?.orderFrontRegardless()
    }

    // MARK: - Services Menu Handler

    /// Called by the system when "Save to NotchXP" is selected from the Services/context menu
    @objc func captureSelectedText(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Skip if duplicate of most recent prompt
        if let first = Defaults[.savedPrompts].first, first.content == trimmedText {
            return
        }

        let title = String(trimmedText.prefix(50))
        let item = PromptItem(
            title: title,
            content: trimmedText,
            createdDate: Date()
        )
        Defaults[.savedPrompts].insert(item, at: 0)

        self.coordinator.toggleSneakPeek(
            status: true,
            type: .textCapture,
            duration: 1.5
        )
    }
}

extension Notification.Name {
    static let selectedScreenChanged = Notification.Name("SelectedScreenChanged")
    static let notchHeightChanged = Notification.Name("NotchHeightChanged")
    static let showOnAllDisplaysChanged = Notification.Name("showOnAllDisplaysChanged")
    static let automaticallySwitchDisplayChanged = Notification.Name("automaticallySwitchDisplayChanged")
}

extension CGRect: @retroactive Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(origin.x)
        hasher.combine(origin.y)
        hasher.combine(size.width)
        hasher.combine(size.height)
    }

    public static func == (lhs: CGRect, rhs: CGRect) -> Bool {
        return lhs.origin == rhs.origin && lhs.size == rhs.size
    }
}

@MainActor
final class MediaControlsStateCoordinator {
    static let shared = MediaControlsStateCoordinator()

    private var cancellables = Set<AnyCancellable>()

    private init() {
        let masterPublisher = Defaults.publisher(.showStandardMediaControls)
        let minimalisticPublisher = Defaults.publisher(.enableMinimalisticUI)

        Publishers.CombineLatest(masterPublisher, minimalisticPublisher)
            .receive(on: RunLoop.main)
            .sink { [weak self] masterChange, minimalisticChange in
                self?.handleStateChange(
                    showStandard: masterChange.newValue,
                    minimalistic: minimalisticChange.newValue
                )
            }
            .store(in: &cancellables)
    }

    private func handleStateChange(showStandard: Bool, minimalistic: Bool) {
        if !showStandard && !minimalistic {
            cacheAndDisableMusicLiveActivity()
        } else {
            restoreMusicLiveActivity(clearCache: showStandard)
        }

        if showStandard {
            restoreMusicControlWindowIfNeeded()
        } else {
            cacheAndDisableMusicControlWindow()
        }
    }

    private func cacheAndDisableMusicLiveActivity() {
        if Defaults[.cachedMusicLiveActivityPreference] == nil {
            Defaults[.cachedMusicLiveActivityPreference] = DynamicIslandViewCoordinator.shared.musicLiveActivityEnabled
        }

        if DynamicIslandViewCoordinator.shared.musicLiveActivityEnabled {
            DynamicIslandViewCoordinator.shared.musicLiveActivityEnabled = false
        }
    }

    private func restoreMusicLiveActivity(clearCache: Bool) {
        guard let cached = Defaults[.cachedMusicLiveActivityPreference] else { return }

        if DynamicIslandViewCoordinator.shared.musicLiveActivityEnabled != cached {
            DynamicIslandViewCoordinator.shared.musicLiveActivityEnabled = cached
        }

        if clearCache {
            Defaults[.cachedMusicLiveActivityPreference] = nil
        }
    }

    private func cacheAndDisableMusicControlWindow() {
        if Defaults[.cachedMusicControlWindowPreference] == nil {
            Defaults[.cachedMusicControlWindowPreference] = Defaults[.musicControlWindowEnabled]
        }

        if Defaults[.musicControlWindowEnabled] {
            Defaults[.musicControlWindowEnabled] = false
        }

        MusicControlWindowManager.shared.hide()
    }

    private func restoreMusicControlWindowIfNeeded() {
        guard let cached = Defaults[.cachedMusicControlWindowPreference] else { return }
        Defaults[.musicControlWindowEnabled] = cached
        Defaults[.cachedMusicControlWindowPreference] = nil
    }
}
