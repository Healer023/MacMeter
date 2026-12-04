import AppKit
import SwiftUI
import Combine

func L(_ s: String) -> String { NSLocalizedString(s, comment: "") }

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let monitor = SystemMonitor()
    private let popover = NSPopover()
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        if let button = item.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.toolTip = "MacMeter"
        }

        popover.behavior = .transient
        popover.contentSize = NSSize(width: 380, height: 620)
        let host = NSHostingController(
            rootView: RootView(monitor: monitor).frame(width: 380, height: 620)
        )
        host.preferredContentSize = NSSize(width: 380, height: 620) // 明确面板尺寸，避免宿主视图测量为 0
        popover.contentViewController = host

        // 面板可见性：用通知（比 KVO 更可靠），只有打开时才更新 @Published 并执行重活
        NotificationCenter.default.addObserver(
            self, selector: #selector(popoverDidShow),
            name: NSPopover.didShowNotification, object: popover)
        NotificationCenter.default.addObserver(
            self, selector: #selector(popoverDidClose),
            name: NSPopover.didCloseNotification, object: popover)

        // 刷新定时器（tolerance 允许系统合并定时器唤醒，降低功耗）；频率由控制台设置驱动
        let settings = SettingsStore.shared
        startTimer(interval: settings.interval)
        settings.$interval.dropFirst().sink { [weak self] v in self?.startTimer(interval: v) }
            .store(in: &cancellables)
        monitor.refresh()
        updateBarTitle()
        monitor.fanCapability = monitor.canControlFans   // 风扇能力初始探测
        CacheCleaner.shared.start()   // 定时缓存清理调度

        // 休眠唤醒后 SMC 连接会失效：监听系统唤醒事件自动重连
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleSystemWake()
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleSystemWake()
        }
        NSLog("[MacMeter] 启动完成")
    }

    private func handleSystemWake() {
        NSLog("[MacMeter] 系统唤醒 → 重连 SMC 并刷新")
        SMC.shared.reconnectIfNeeded(force: true)
        monitor.refresh()
        updateBarTitle()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func popoverDidShow() {
        NSLog("[MacMeter] 面板已显示")
        monitor.uiActive = true
        monitor.refresh()   // 打开瞬间立即填充面板数据，避免显示空白
        updateBarTitle()
    }

    @objc private func popoverDidClose() {
        NSLog("[MacMeter] 面板已关闭")
        monitor.uiActive = false
    }

    /// 双击 / Applications 里的 MacMeter.app（或重复 open 命令）也能打开控制台
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSLog("[MacMeter] reopen 事件 → 打开面板")
        showPanel()
        return true
    }

    /// 退出时把风扇交还给系统自动控制（若曾手动调速）
    func applicationWillTerminate(_ notification: Notification) {
        monitor.restoreAllFansOnExit()
    }

    private func startTimer(interval: Double) {
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.monitor.refresh()
            self.updateBarTitle()
        }
        t.tolerance = min(0.2, interval * 0.1)  // 定时器合并，省电
        timer = t
    }

    /// 上次状态栏标题文本：内容不变时跳过重建与重绘（取样显示每秒无条件赋值造成多余开销）
    private var lastBarTitle: String?

    private func updateBarTitle() {
        guard let button = statusItem?.button else { return }
        let items = SettingsStore.shared.barItems
        var parts: [String] = []
        if items.contains("cpu") { parts.append(String(format: "CPU %.0f%%", monitor.barCPU)) }
        if items.contains("mem") { parts.append(String(format: "MEM %.0f%%", monitor.barMemFrac * 100)) }
        if items.contains("temp"), let t = monitor.barTemp { parts.append(String(format: "🌡%.0f°", t)) }
        if items.contains("fan"), let f = monitor.barFanRPM { parts.append(String(format: "🌀%.0f", f)) }
        if items.contains("net") {
            parts.append(String(format: "⬇%@ ⬆%@", Fmt.rateShort(monitor.barNetDown ?? 0), Fmt.rateShort(monitor.barNetUp ?? 0)))
        }
        if items.contains("disk") {
            parts.append(String(format: "R:%@ W:%@", Fmt.rateShort(monitor.barDiskRead ?? 0), Fmt.rateShort(monitor.barDiskWrite ?? 0)))
        }
        if items.contains("bat"), let b = monitor.barBattery {
            parts.append(b.charging ? "🔋\(b.percent)%⚡" : "🔋\(b.percent)%")
        }
        if items.contains("pwr"), let w = monitor.barPowerW {
            parts.append("⚡" + Fmt.watts(w))
        }
        if items.contains("chip") {
            parts.append(monitor.chip.shortName)
        }
        if parts.isEmpty { parts = ["MacMeter"] }   // 全关时兜底
        let title = parts.joined(separator: " ")
        guard title != lastBarTitle else { return } // 数值无变化：不重建不重绘
        lastBarTitle = title
        button.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ]
        )
    }

    private func showPanel() {
        guard let button = statusItem?.button else { return }
        // 激活应用，避免 transient popover 因应用未激活而秒关
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.becomeKey()
        NSLog("[MacMeter] show() 完成 isShown=\(popover.isShown)")
    }

    @objc private func togglePopover(_ sender: Any?) {
        NSLog("[MacMeter] 状态栏点击触发")
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPanel()
        }
    }
}
