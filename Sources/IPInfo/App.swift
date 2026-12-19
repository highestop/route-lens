import SwiftUI
import AppKit
import Combine
import IPInfoCore

@main
struct RouteLensApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let model = AppModel()
    private let popover = NSPopover()
    private var status: NSStatusItem!
    private var host: NSHostingController<NetworkPanel>?
    private var modelChanges: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = AppBrand.symbolImage(size: 18)
        status.button?.setAccessibilityLabel("RouteLens")
        status.button?.target = self
        status.button?.action = #selector(toggle)

        let host = NSHostingController(rootView: NetworkPanel(model: model))
        host.sizingOptions = [.preferredContentSize]
        self.host = host
        popover.contentViewController = host
        updatePanelSize()
        popover.behavior = .transient

        NSApp.mainMenu = buildMainMenu()

        modelChanges = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            DispatchQueue.main.async {
                self?.updateStatusDescription()
                self?.updatePanelSize()
            }
        }
        model.start()
        updateStatusDescription()
    }

    /// Build standard macOS App + Edit menus so standard keyboard shortcuts (⌘C/⌘V/⌘A/⌘Z/⌘F/⌘R/⌘Q)
    /// always route cleanly through the AppKit responder chain in an accessory app.
    private func buildMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        // 1. App Menu
        let appMenu = NSMenu(title: "RouteLens")
        let about = appMenu.addItem(withTitle: "关于 RouteLens", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        about.target = NSApp
        appMenu.addItem(.separator())

        let refresh = appMenu.addItem(withTitle: "刷新全部", action: #selector(refreshNetwork), keyEquivalent: "r")
        refresh.target = self
        let tab1 = appMenu.addItem(withTitle: "本机网络", action: #selector(selectLocalTab), keyEquivalent: "1")
        tab1.target = self
        let tab2 = appMenu.addItem(withTitle: "域名拆解", action: #selector(selectTraceTab), keyEquivalent: "2")
        tab2.target = self
        let find = appMenu.addItem(withTitle: "聚焦域名搜索", action: #selector(focusDomainSearch), keyEquivalent: "f")
        find.target = self
        appMenu.addItem(.separator())

        let quit = appMenu.addItem(withTitle: "退出 RouteLens", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp

        let appItem = mainMenu.addItem(withTitle: "RouteLens", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu

        // 2. Standard Edit Menu (required for responder-chain copy/paste/select-all/undo in NSSearchField)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let editItem = mainMenu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "")
        editItem.submenu = editMenu

        return mainMenu
    }

    @objc private func toggle() {
        guard let button = status.button else { return }
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate()
            updatePanelSize()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            paintPopoverBackground()
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Fills the whole popover frame, arrow included, with the current appearance's opaque window
    /// background. The default popover material is composited by the window server, so window
    /// screenshots captured it as a dim translucent backdrop.
    private func paintPopoverBackground() {
        guard let frameView = popover.contentViewController?.view.window?.contentView?.superview,
              !frameView.subviews.contains(where: { $0 is PopoverBackgroundView }) else { return }
        let background = PopoverBackgroundView(frame: frameView.bounds)
        background.autoresizingMask = [.width, .height]
        frameView.addSubview(background, positioned: .below, relativeTo: nil)
    }

    func applicationDidResignActive(_ notification: Notification) {
        popover.performClose(nil)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(refreshNetwork) {
            return !(model.refreshing || model.tracing)
        }
        return true
    }

    @objc private func refreshNetwork() {
        model.refreshAll()
    }

    @objc private func selectLocalTab() {
        model.activeTab = .localEnv
    }

    @objc private func selectTraceTab() {
        model.activeTab = .domainTrace
    }

    @objc private func focusDomainSearch() {
        model.activeTab = .domainTrace
        model.requestSearchFocus()
    }

    private func updateStatusDescription() {
        if let summary = model.exitSummary {
            if summary.isSplit, let d = summary.domesticIP, let g = summary.globalIP {
                status.button?.toolTip = "RouteLens · 国内 \(d) / 代理 \(g)"
            } else if let ip = summary.domesticIP ?? summary.globalIP {
                status.button?.toolTip = "RouteLens · 公网出口 \(ip)"
            } else {
                status.button?.toolTip = "RouteLens"
            }
        } else {
            status.button?.toolTip = "RouteLens · 本机网络与域名链路透视"
        }
    }

    private func updatePanelSize() {
        guard let host else { return }
        host.view.layoutSubtreeIfNeeded()
        let fitted = host.sizeThatFits(in: NSSize(width: NetworkPanel.width, height: 0))
        if fitted.width > 0 && fitted.height > 0 {
            popover.contentSize = NSSize(width: NetworkPanel.width, height: ceil(fitted.height))
        }
    }
}

/// Opaque backdrop drawn with the effective appearance so Light and Dark both resolve correctly.
final class PopoverBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}
