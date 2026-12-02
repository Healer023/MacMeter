import Foundation
import Combine
import ServiceManagement

func applyLaunchAtLogin(_ enabled: Bool) {
    let agentPath = "/Users/" + NSUserName() + "/Library/LaunchAgents/com.healer.macmeter.plist"
    let fm = FileManager.default
    if enabled {
        let execPath = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/MacMeter").path
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key><string>com.healer.macmeter</string>
            <key>ProgramArguments</key>
            <array><string>\(execPath)</string></array>
            <key>RunAtLoad</key><true/>
            <key>KeepAlive</key><false/>
        </dict>
        </plist>
        """
        try? plist.write(to: URL(fileURLWithPath: agentPath), atomically: true, encoding: .utf8)
        _ = runLaunchctl(["load", agentPath])
    } else {
        _ = runLaunchctl(["unload", agentPath])
        try? fm.removeItem(atPath: agentPath)
    }
}

func runLaunchctl(_ args: [String]) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = args
    p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/" + NSUserName(), "USER": NSUserName()]
    do {
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus == 0
    } catch { return false }
}

// MARK: - 设置存储（UserDefaults 持久化）

// MARK: - 监控模块定义

enum MonitorModule: String, CaseIterable, Identifiable {
    case overview, thermals, fans, network, disk, power
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return L("Overview")
        case .thermals: return L("Temperature")
        case .fans: return L("Fans")
        case .network: return L("Network")
        case .disk: return L("Disk")
        case .power: return L("Power")
        }
    }

    var icon: String {
        switch self {
        case .overview: return "gauge"
        case .thermals: return "thermometer.medium"
        case .fans: return "fanblades"
        case .network: return "arrow.up.arrow.down"
        case .disk: return "internaldrive"
        case .power: return "bolt"
        }
    }
}

// MARK: - 设置存储（UserDefaults 持久化）

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()
    private var bootstrapped = false

    /// 控制台显示的模块
    @Published var enabledModules: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabledModules), forKey: "enabledModules") }
    }

    /// 监控刷新频率（秒）
    @Published var interval: Double {
        didSet { UserDefaults.standard.set(interval, forKey: "refreshInterval") }
    }

    /// 菜单栏是否显示温度（保留旧开关的兼容）
    @Published var showBarTemp: Bool {
        didSet { UserDefaults.standard.set(showBarTemp, forKey: "showBarTemp") }
    }

    /// 菜单栏显示内容项：cpu / mem / temp / fan / net / disk / bat
    @Published var barItems: Set<String> {
        didSet { UserDefaults.standard.set(Array(barItems), forKey: "barItems") }
    }

    /// 温度告警开关
    @Published var tempAlertEnabled: Bool {
        didSet {
            if bootstrapped { UserDefaults.standard.set(tempAlertEnabled, forKey: "tempAlertEnabled") }
        }
    }
    /// 温度告警阈值（°C）
    @Published var tempAlertThreshold: Int {
        didSet {
            if bootstrapped { UserDefaults.standard.set(tempAlertThreshold, forKey: "tempAlertThreshold") }
        }
    }
    /// 开机自启
    @Published var launchAtLogin: Bool {
        didSet {
            if bootstrapped {
                UserDefaults.standard.set(launchAtLogin, forKey: "launchAtLogin")
                applyLaunchAtLogin(launchAtLogin)
            }
        }
    }

    /// 自动清理缓存
    @Published var autoClean: Bool {
        didSet { UserDefaults.standard.set(autoClean, forKey: "autoClean") }
    }
    /// 清理间隔（小时）：6 / 12 / 24
    @Published var cleanIntervalHours: Int {
        didSet { UserDefaults.standard.set(cleanIntervalHours, forKey: "cleanIntervalHours") }
    }
    @Published var lastCleanAt: Date? {
        didSet {
            if let d = lastCleanAt { UserDefaults.standard.set(d, forKey: "lastCleanAt") }
            else { UserDefaults.standard.removeObject(forKey: "lastCleanAt") }
        }
    }
    @Published var lastCleanResult: String? {
        didSet {
            if let r = lastCleanResult { UserDefaults.standard.set(r, forKey: "lastCleanResult") }
            else { UserDefaults.standard.removeObject(forKey: "lastCleanResult") }
        }
    }

    private init() {
        let d = UserDefaults.standard
        if let saved = d.stringArray(forKey: "enabledModules") {
            enabledModules = Set(saved)
        } else {
            enabledModules = Set(MonitorModule.allCases.map(\.rawValue))
        }
        let v = d.double(forKey: "refreshInterval")
        interval = (v >= 1 && v <= 30) ? v : 2.0
        showBarTemp = d.object(forKey: "showBarTemp") == nil ? true : d.bool(forKey: "showBarTemp")
        if let savedBar = d.stringArray(forKey: "barItems") {
            barItems = Set(savedBar)
        } else {
            barItems = ["cpu", "mem", "temp"]   // 与旧版行为一致
        }
        autoClean = d.bool(forKey: "autoClean") // 默认关闭
        let h = d.integer(forKey: "cleanIntervalHours")
        cleanIntervalHours = (h == 6 || h == 12 || h == 24) ? h : 24
        lastCleanAt = d.object(forKey: "lastCleanAt") as? Date
        lastCleanResult = d.string(forKey: "lastCleanResult")
        tempAlertEnabled = d.object(forKey: "tempAlertEnabled") == nil ? true : d.bool(forKey: "tempAlertEnabled")
        let th = d.integer(forKey: "tempAlertThreshold")
        tempAlertThreshold = (th >= 70 && th <= 100) ? th : 90
        launchAtLogin = d.bool(forKey: "launchAtLogin")
        bootstrapped = true
    }

    func isEnabled(_ m: MonitorModule) -> Bool {
        enabledModules.contains(m.rawValue)
    }

    /// 兼容旧开关：菜单栏温度由 barItems 驱动
    var barShowsTemp: Bool {
        get { barItems.contains("temp") }
        set { if newValue { barItems.insert("temp") } else { barItems.remove("temp") } }
    }
}
