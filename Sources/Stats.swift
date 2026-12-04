import Foundation
import AppKit
import IOKit
import IOKit.ps
import UserNotifications

// MARK: - libproc（macOS 12+ SDK 已向 Swift 导出 proc_listallpids / proc_pidinfo / proc_name）
// 旧版用 @_silgen_name 手写声明，在 Xcode 15+（macOS 14/15 SDK）会与 Darwin 模块里的
// 系统声明重名，编译报 "ambiguous use of proc_listallpids"。直接使用系统声明即可。

let PROC_PIDTASKINFO: Int32 = 4

/// struct proc_taskinfo（libproc.h，76 字节）
struct ProcTaskInfo {
    var pti_virtual_size: UInt64 = 0
    var pti_resident_size: UInt64 = 0
    var pti_total_user: UInt64 = 0
    var pti_total_system: UInt64 = 0
    var pti_threads_user: Int32 = 0
    var pti_threads_system: Int32 = 0
    var pti_threadpolicy: Int32 = 0
    var pti_faults: Int32 = 0
    var pti_cow_faults: Int32 = 0
    var pti_messages_sent: Int32 = 0
    var pti_messages_received: Int32 = 0
    var pti_syscalls_mach: Int32 = 0
    var pti_syscalls_unix: Int32 = 0
    var pti_csw: Int32 = 0
    var pti_pageins: Int32 = 0
}

// MARK: - 数据模型

struct SensorReading: Identifiable {
    var id: String { key }
    let key: String
    let label: String
    let value: Double
}

struct FanInfo: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let rpm: Double
    let min: Double
    let max: Double
    /// 当前目标转速（若可读）
    var target: Double?
    /// 是否处于手动模式（FS! 位掩码）
    var forced: Bool
}

struct BatteryInfo {
    let percent: Int
    let charging: Bool
    let acPowered: Bool
    let timeToEmptyMinutes: Int?
    let health: Double?        // 最大容量 / 设计容量（%）
    let cycles: Int?           // 循环次数
    let tempC: Double?         // 电池温度 °C
    let maxMah: Int?           // 系统报告最大容量 mAh
    let designMah: Int?        // 设计容量 mAh
}

// MARK: - 芯片信息（Intel / Apple Silicon 通用）

struct ChipInfo {
    let brand: String      // 展示名：Intel Core i5-7267U / Apple M4
    let modelID: String    // 机器码：MacBookPro14,2 / Mac16,10
    let modelName: String  // 可读型号：MacBook Pro 13英寸 2017（四个雷雳3端口）
    let shortName: String  // 菜单栏短名：i5-7267U / M4

    static func read() -> ChipInfo {
        func sysctlStr(_ name: String) -> String {
            var size = 0
            sysctlbyname(name, nil, &size, nil, 0)
            guard size > 1 else { return "" }
            var buf = [CChar](repeating: 0, count: size)
            sysctlbyname(name, &buf, &size, nil, 0)
            return String(cString: buf)
        }
        let raw = sysctlStr("machdep.cpu.brand_string")
        let model = sysctlStr("hw.model")
        let brand: String
        var short: String
        if raw.hasPrefix("Apple") {
            brand = raw                                    // "Apple M4"
            short = String(raw.dropFirst("Apple ".count))  // "M4"
        } else {
            // "Intel(R) Core(TM) i5-7267U CPU @ 3.10GHz" → "Intel Core i5-7267U"
            brand = raw
                .replacingOccurrences(of: "(R)", with: "")
                .replacingOccurrences(of: "(TM)", with: "")
                .replacingOccurrences(of: " CPU", with: "")
                .replacingOccurrences(of: "@", with: "")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: .whitespaces)
            if let r = brand.range(of: #"i\d-\w+"#, options: .regularExpression) {
                short = String(brand[r])                   // "i5-7267U"
            } else {
                short = String(brand.prefix(24))
            }
        }
        return ChipInfo(brand: brand, modelID: model,
                        modelName: DeviceModels.displayName(for: model), shortName: short)
    }
}

// MARK: - 功耗信息（AppleSmartBattery：系统功耗 / 适配器功率电压电流）

// MARK: - 功耗信息（三层数据源，覆盖所有 Mac 硬件形态）
//
// ① SMC PCPC —— 芯片（CPU 封装）实时功耗
// ② SMC PSTR —— 系统总实时功耗（台式机/无电池设备唯一可用源）
// ③ AppleSmartBattery —— 电池电压×电流（笔记本插电满电时≈0）+ 适配器功率/电压/电流
// Mac mini / Mac Studio（无电池）只走 ①②，笔记本三层全有。

struct PowerInfo {
    /// 性能：芯片功耗键在本机型上一旦命中就缓存，避免每 tick 重试不存在的 PCPC/PHPC/PPMR
    private static var chipKeyHit: String?
    private static let chipKeyCandidates = ["PCPC", "PHPC", "PPMR"]

    let chipWatts: Double?        // SMC PCPC 芯片封装功耗
    let smcSystemWatts: Double?   // SMC PSTR 系统总功耗
    let systemWatts: Double?      // 电池口径 |V×A|（笔记本）
    let adapterWatts: Double?     // 适配器额定功率
    let adapterVolts: Double?     // 适配器电压 V
    let adapterAmps: Double?      // 适配器电流 A
    let batteryVolts: Double?     // 电池电压 V
    let batteryAmps: Double?      // 电池电流 A（负=放电）
    let charging: Bool
    let onAC: Bool
    let hasBattery: Bool

    static func read() -> PowerInfo? {
        // ① ② SMC 功率键（读不到说明机型不支持，对应行自动隐藏）
        // ⚠️ Apple Silicon 没有 Intel 的 PCPC（芯片封装功耗），实测候选：
        //    PHPC ≈ 10W（P-cluster 历史功耗），PPMR ≈ 12W，PP0b/PPbb/PP1b 为各簇功耗。
        //    按优先级取第一个有效值，保证 M 系列「Chip Power」不会空白。
        let chip: Double?
        if let hit = chipKeyHit {
            chip = SMC.shared.fixed(hit)           // 已命中机型：单次读取
        } else {
            // 首次探测：顺序试候选，命中即记录键名，后续 tick 直接读该键
            var found: (key: String, value: Double)?
            for k in chipKeyCandidates {
                if let v = SMC.shared.fixed(k) { found = (k, v); break }
            }
            chipKeyHit = found?.key
            chip = found?.value
        }
        let sysSMC = SMC.shared.fixed("PSTR")

        // ③ AppleSmartBattery（笔记本才有；Mac mini/Studio 无此服务）
        var adapterW: Double?
        var adapterV: Double?
        var adapterA: Double?
        var batV: Double?
        var batA: Double?
        var charging = false
        var onAC = false
        var hasBattery = false
        var sysVA: Double?

        var iter: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"), &iter) == KERN_SUCCESS {
            defer { IOObjectRelease(iter) }
            let entry = IOIteratorNext(iter)
            if entry != 0 {
                defer { IOObjectRelease(entry) }
                func propI(_ k: String) -> Int? {
                    guard let cf = IORegistryEntryCreateCFProperty(entry, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else { return nil }
                    return cf as? Int
                }
                func propB(_ k: String) -> Bool? {
                    guard let cf = IORegistryEntryCreateCFProperty(entry, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else { return nil }
                    return cf as? Bool
                }
                let v = propI("Voltage")     // mV
                let a = propI("Amperage")    // mA（负=放电）
                let adapter = IORegistryEntryCreateCFProperty(entry, "AdapterDetails" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
                adapterW = (adapter?["Watts"] as? Int).map(Double.init)
                adapterV = (adapter?["Voltage"] as? Int).map { Double($0) / 1000.0 }
                adapterA = (adapter?["Current"] as? Int).map { Double($0) / 1000.0 }
                charging = propB("IsCharging") ?? false
                onAC = propB("ExternalConnected") ?? false
                // Mac mini / Mac Studio 上 AppleSmartBattery 是一个空壳服务
                // （Voltage=0、Amperage=0、AdapterDetails 只有 FamilyCode=0），
                // 不能当成真电池，否则面板会显示一行全空的电源信息。
                hasBattery = (v ?? 0) > 0 || adapterW != nil || ((adapter?["Voltage"] as? Int) ?? 0) > 0
                if let v = v, let a = a {
                    let w = abs(Double(v) * Double(a)) / 1_000_000.0
                    sysVA = w >= 0.1 ? w : nil   // 满电静置时电流≈0，无意义则不显示
                    batV = Double(v) / 1000.0
                    batA = Double(a) / 1000.0
                }
            }
        }

        // 三层都没有任何数据才返回 nil
        if chip == nil && sysSMC == nil && !hasBattery { return nil }
        return PowerInfo(chipWatts: chip,
                         smcSystemWatts: sysSMC,
                         systemWatts: sysVA,
                         adapterWatts: adapterW,
                         adapterVolts: adapterV,
                         adapterAmps: adapterA,
                         batteryVolts: batV,
                         batteryAmps: batA,
                         charging: charging,
                         onAC: onAC,
                         hasBattery: hasBattery)
    }
}

/// 面板完整状态：仅当面板可见时才更新并发布（关闭时零 SwiftUI 重绘）
struct ProcInfo: Identifiable {
    var id: String { name }
    let name: String
    let cpu: Double
    let memMB: Double
}

struct IfaceRate: Identifiable {
    var id: String { name }
    let name: String
    let down: Double
    let up: Double
}

struct PanelState {
    var cpuTotal: Double = 0
    var cpuCores: [Double] = []
    var cpuUser: Double = 0
    var cpuSystem: Double = 0
    var loadavg: [Double] = []
    var memUsed: UInt64 = 0
    var memTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    var memApp: UInt64 = 0
    var memWired: UInt64 = 0
    var memCompressed: UInt64 = 0
    var memCached: UInt64 = 0
    var memFree: UInt64 = 0
    var swapTotal: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pageinRate: Double = 0
    var pageoutRate: Double = 0
    var memPressureLevel: Int = 1   // 1 正常 2 警告 3 严重
    var temps: [SensorReading] = []
    var fans: [FanInfo] = []
    var netDown: Double = 0
    var netUp: Double = 0
    var netPeakDown: Double = 0
    var netPeakUp: Double = 0
    var netSessionDown: UInt64 = 0
    var netSessionUp: UInt64 = 0
    var interfaces: [IfaceRate] = []
    var diskRead: Double = 0
    var diskWrite: Double = 0
    var battery: BatteryInfo?
    var power: PowerInfo?
    var powerHistory: [Double] = []
    var batteryAmpsHistory: [Double] = []
    var cpuHistory: [Double] = []
    var downHistory: [Double] = []
    var upHistory: [Double] = []
    var topCPU: [ProcInfo] = []
    var topMem: [ProcInfo] = []
    var gpuUsage: Double?
    var gpuTemp: Double?
}

/// GPU 占用率：IOAccelerator 注册表 PerformanceStatistics["Device Utilization %"]
/// 读不到返回 nil（对应 UI 自动隐藏 GPU 卡片）
func gpuUsage() -> Double? {
    var iter: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iter) }
    let entry = IOIteratorNext(iter)
    guard entry != 0 else { return nil }
    defer { IOObjectRelease(entry) }
    guard let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { return nil }
    if let u = stats["Device Utilization %"] as? Int { return Double(u) }
    if let u = stats["Device Utilization %"] as? Double { return u }
    return nil
}

// MARK: - 监控核心（ObservableObject）

final class SystemMonitor: ObservableObject {
    /// 面板状态 —— 唯一的 @Published 数据源
    @Published var panel = PanelState()

    /// 风扇滑块草稿值（按风扇 id 共享）。
    /// 主界面卡片与详情页各有一个 FanControlRow 实例，若各自用 @State draft，
    /// 由于 onChange 时序与视图创建时机不同，两处滑块位置会不一致。
    /// 提升到 monitor 后两个实例读写同一份数据，天然同步。
    @Published var fanDrafts: [String: Double] = [:]

    /// 风扇写入保护期：root helper 写入 SMC 后读回有 2~3 秒延迟，
    /// 这段时间内 refresh() 读到的是过渡态旧值（forced 仍为 false / target 仍为旧值）。
    /// 若不加保护，过渡帧会把用户刚拖好的草稿覆盖掉，滑块出现"闪回最左端"。
    /// 同时记录期望的手动/自动状态，使调速与恢复自动两条路径都能保持 UI 一致。
    private struct FanWriteGuard {
        let until: TimeInterval
        let forced: Bool
        let target: Double
        /// 手动调速必须锁住草稿防止闪回；恢复自动只锁徽章，
        /// 草稿要实时跟随转速，否则点完「恢复自动」滑块会卡住 3.5 秒。
        let lockDraft: Bool
    }
    private var fanWriteGuards: [String: FanWriteGuard] = [:]

    /// 读取保护状态；过期条目顺手清理，避免字典无限增长。
    private func fanWriteGuard(_ id: String) -> FanWriteGuard? {
        guard let g = fanWriteGuards[id] else { return nil }
        if Date().timeIntervalSince1970 < g.until { return g }
        fanWriteGuards[id] = nil
        return nil
    }

    /// UI 层查询：只有手动调速的保护期禁止 syncDraft 覆盖草稿。
    /// 恢复自动的保护期仅用于钉住「自动」徽章，草稿须实时跟随转速，避免延迟感。
    func fanWriteGuarded(_ id: String) -> Bool {
        guard let g = fanWriteGuard(id) else { return false }
        return g.lockDraft
    }

    /// 标记某风扇进入写入保护期；lockDraft 为真时才把草稿钉在目标转速上。
    private func guardFanWrite(_ id: String, forced: Bool, target: Double, lockDraft: Bool) {
        if lockDraft { fanDrafts[id] = target }
        fanWriteGuards[id] = FanWriteGuard(
            until: Date().timeIntervalSince1970 + 3.5,
            forced: forced, target: target, lockDraft: lockDraft)
    }

    /// 菜单栏专用数据（非响应式，不触发任何重绘）
    private(set) var barCPU: Double = 0
    private(set) var barMemFrac: Double = 0
    private(set) var barTemp: Double?
    private(set) var barFanRPM: Double?
    private(set) var barNetDown: Double?
    private(set) var barNetUp: Double?
    private(set) var barDiskRead: Double?
    private(set) var barDiskWrite: Double?
    private(set) var barBattery: BatteryInfo?
    private(set) var barPowerW: Double?
    /// 芯片信息（静态，启动时读取一次）
    private(set) var chip = ChipInfo.read()

    /// 面板是否可见（由 AppDelegate 在 popover show/close 时切换）
    var uiActive = false {
        didSet {
            if uiActive {
                // 从关闭到打开：清掉速率基线，避免长时间间隔产生畸形速率
                lastNet = nil
                lastDisk = nil
            }
        }
    }

    /// SMC 是否可访问（动态读取：延迟打开成功后 UI 空态随之更新）
    var smcAvailable: Bool { smc.opened }
    private let smc = SMC.shared
    private var tempKeys: [(key: String, label: String)] = []
    /// 菜单栏温度专用键（关闭面板时只读这一个，省掉其余传感器扫描）
    private var primaryTempKey: String?
    private var lastCPULoad: [(used: Int, total: Int)] = []
    private var lastCPUSums: (user: Int, system: Int, total: Int) = (0, 0, 0)
    private var lastNet: (rx: UInt64, tx: UInt64, t: Date)?
    private var lastDisk: (r: UInt64, w: UInt64, t: Date)?
    private var lastVMPage: (pageins: UInt64, pageouts: UInt64, t: Date)?
    private var lastPageinRate: Double = 0
    private var lastPageoutRate: Double = 0
    private var lastMemComp: (app: UInt64, wired: UInt64, compressed: UInt64, cached: UInt64, free: UInt64) = (0, 0, 0, 0, 0)
    private var lastNetIf: [UInt16: (rx: UInt64, tx: UInt64, t: Date)] = [:]
    private var sessionDown: UInt64 = 0
    private var sessionUp: UInt64 = 0
    private var lastProcSamples: [pid_t: (cpuNS: UInt64, memMB: Double, t: Date)] = [:]
    /// SMC 瞬时读取失败时的粘性数据（保留上次好值，防止 UI 闪断）
    private var lastGoodFans: [FanInfo] = []
    private var lastGoodTemps: [SensorReading] = []
    /// 温度是慢变量：全量 159 键最多每 2 秒扫描一次（详情页打开时 CPU 占用减半）
    private var lastFullTempScan: Date = .distantPast
    /// 风扇静态元数据缓存（name/min/max 不会变化，只读一次）
    private var fanStaticCache: [Int: (name: String, min: Double, max: Double)] = [:]

    // Intel Mac 常见温度键（部分为隐藏键，必须直接按名读取）
    private let tempCandidates: [(key: String, label: String)] = [
        ("TC0P", "CPU"), ("TC0D", "CPU"), ("TC0H", "CPU"), ("TC0E", "CPU"), ("TC0F", "CPU"),
        ("TC0C", "CPU Core"), ("TC1C", "CPU Core"), ("TC2C", "CPU Core"), ("TC3C", "CPU Core"),
        ("TC4C", "CPU Core"), ("TC5C", "CPU Core"), ("TC6C", "CPU Core"), ("TC7C", "CPU Core"),
        ("TCXC", "CPU"), ("TCSA", "CPU"), ("TCGC", "GPU"),
        ("TG0P", "GPU"), ("TG0D", "GPU"), ("TG0H", "GPU"),
        ("TM0P", "Memory"), ("TM0S", "Memory"),
        ("TA0P", "Ambient"), ("TA0V", "Ambient"), ("TA1P", "Ambient"),
        ("TB1T", "Battery"), ("TB2T", "Battery"), ("TB0P", "Battery"),
        ("TN0P", "Mainboard"), ("TN0D", "Mainboard"),
        ("TS0P", "Palm Rest"), ("TS1P", "Palm Rest"),
        ("TW0P", "Wireless"), ("TP0P", "Power"),
    ]
    // Apple Silicon（M1/M2/M3/M4）常见温度键
    private let tempCandidatesAS: [(key: String, label: String)] = [
        ("Tp01", "CPU Core"), ("Tp02", "CPU Core"), ("Tp03", "CPU Core"), ("Tp04", "CPU Core"),
        ("Tp05", "CPU Core"), ("Tp06", "CPU Core"), ("Tp07", "CPU Core"), ("Tp08", "CPU Core"),
        ("Tp09", "CPU Core"), ("Tp10", "CPU Core"), ("Tp11", "CPU Core"), ("Tp12", "CPU Core"),
        ("Tp13", "CPU Core"), ("Tp14", "CPU Core"), ("Tp15", "CPU Core"), ("Tp16", "CPU Core"),
        ("Tg05", "GPU"), ("Tg06", "GPU"), ("Tg0D", "GPU"), ("Tg0P", "GPU"),
        ("Ta01", "Ambient"), ("Ta02", "Ambient"), ("Ta03", "Ambient"), ("Ta04", "Ambient"),
        ("Ta05", "Ambient"), ("Ta06", "Ambient"), ("Ta0P", "Ambient"), ("TaLP", "Ambient"),
        ("Ts0S", "System"), ("Ts0P", "System"), ("Ts1S", "System"),
        ("Tm02", "Memory"), ("Tm03", "Memory"), ("Tm04", "Memory"), ("Tm06", "Memory"),
        ("Tm07", "Memory"), ("Tm08", "Memory"), ("Tm09", "Memory"), ("Tm11", "Memory"),
        ("Tm12", "Memory"), ("Tm13", "Memory"), ("Tm14", "Memory"), ("Tm15", "Memory"),
    ]

    init() {
        detectTempKeys()
    }

    private func detectTempKeys() {
        guard smc.opened else { return }
        var found: [(key: String, label: String)] = []
        var seen = Set<String>()
        for c in (tempCandidates + tempCandidatesAS) where smc.temperature(c.key) != nil && !seen.contains(c.key) {
            found.append((c.key, c.label))
            seen.insert(c.key)
        }
        // 枚举可见键补充（有些机型温度键不在候选表里）
        let total = smc.keyCount()
        for i in 0..<total {
            guard let name = smc.keyName(at: i), name.count == 4, !seen.contains(name) else { continue }
            let c = name.first ?? "?"
            if (c == "T" || c == "t"), smc.temperature(name) != nil {
                found.append((name, Self.guessLabel(name)))
                seen.insert(name)
            }
        }
        tempKeys = found
        // 菜单栏温度键：TCXC = CPU 封装 PECI 数字温度（实时响应最快最准）
        // > 核心温度键 > 其他 CPU 键；TC0P 是散热器近端温度有滞后，仅作最后兜底
        primaryTempKey = found.first(where: { $0.key == "TCXC" })?.key
            ?? found.first(where: { $0.key == "TC1C" })?.key
            ?? found.first(where: { $0.key == "TC2C" })?.key
            ?? found.first(where: { $0.label == "CPU Core" })?.key
            ?? found.first(where: { $0.label == "CPU" && $0.key != "TC0P" })?.key
            ?? found.first(where: { $0.label == "CPU" })?.key
    }

    /// 按键名前缀猜测传感器类别（兼容 Apple Silicon 命名）
    static func guessLabel(_ key: String) -> String {
        let p = key.prefix(2).lowercased()
        if p == "tc" { return "CPU" }
        if p == "tp" { return "CPU Core" }
        if p == "tg" { return "GPU" }
        if p == "ta" { return "Ambient" }
        if p == "tm" { return "Memory" }
        if p == "ts" { return "System" }
        if p == "tb" { return "Battery" }
        if p == "tn" { return "Mainboard" }
        if p == "tw" { return "Wireless" }
        if p == "td" { return "Storage" }
        return key
    }

    // MARK: 定时刷新入口
    // 性能策略：
    //   面板关闭（常态）→ 只采集菜单栏配置项需要的最小数据集，零 SwiftUI 重绘
    //   面板打开 → 按控制台开关采集用户启用的模块，每 tick 只发布一次

    func refresh() {
        let settings = SettingsStore.shared
        let bar = settings.barItems

        // 休眠唤醒自愈：风扇被采集但读不到（连接失效）→ 重连 SMC
        if smc.opened, smc.fanCount() == 0, bar.contains("fan") || (uiActive && settings.isEnabled(.fans)) {
            smc.reconnectIfNeeded()
        }

        // GPU 占用（总览 GPU 格用；读不到自动隐藏，不增加菜单栏常驻开销）
        let gpuU = uiActive && settings.isEnabled(.overview) ? gpuUsage() : nil

        let cpu = refreshCPU()
        let mem = refreshMemory()
        barCPU = cpu.total
        barMemFrac = mem.total > 0 ? Double(mem.used) / Double(mem.total) : 0

        // 温度：面板打开（温度模块/详情页）→ 全量扫描；关闭时只读主温度键（性能：1 次 SMC 读取替代 ~20 次）
        let wantTempsFull = uiActive && (settings.isEnabled(.thermals) || activeDetail == "temps")
        let temps = wantTempsFull ? refreshTemps() : []
        // 性能：主温度只读一次，菜单栏与温度告警共用（原来重复读两次）
        let primaryTemp: Double? = (bar.contains("temp") || settings.tempAlertEnabled)
            ? (primaryTempKey.flatMap { smc.temperature($0) }
                ?? temps.first(where: { $0.label == "CPU" })?.value
                ?? temps.first(where: { $0.label == "CPU Core" })?.value)
            : nil
        barTemp = bar.contains("temp") ? primaryTemp : nil

        // 温度告警（面板关闭也持续监控主 CPU 温度；面板打开时覆盖全部传感器）
        if settings.tempAlertEnabled {
            checkTempAlert(primaryTemp, key: primaryTempKey ?? "CPU", sensor: "CPU")
            if uiActive {
                for t in temps where t.key != primaryTempKey {
                    checkTempAlert(t.value, key: t.key, sensor: t.label)
                }
            }
        }

        var p = panel
        if uiActive {
            p.cpuTotal = cpu.total
            p.cpuCores = cpu.cores
            p.cpuUser = cpu.user
            p.cpuSystem = cpu.system
            p.loadavg = Self.loadAverage()
            p.memUsed = mem.used
            p.memTotal = mem.total
            p.memApp = lastMemComp.app
            p.memWired = lastMemComp.wired
            p.memCompressed = lastMemComp.compressed
            p.memCached = lastMemComp.cached
            p.memFree = lastMemComp.free
            p.pageinRate = lastPageinRate
            p.pageoutRate = lastPageoutRate
            let swap = Self.swapUsage()
            p.swapTotal = swap?.total ?? 0
            p.swapUsed = swap?.used ?? 0
            p.memPressureLevel = Self.memoryPressureLevel(usedFrac: mem.total > 0 ? Double(mem.used) / Double(mem.total) : 0)
            p.temps = temps
            p.gpuUsage = gpuU
            p.gpuTemp = temps.first(where: { $0.label == "GPU" })?.value
            if settings.isEnabled(.overview) {
                p.cpuHistory.append(cpu.total)
                if p.cpuHistory.count > 120 { p.cpuHistory.removeFirst(p.cpuHistory.count - 120) }
            } else { p.cpuHistory = [] }
        }

        // 风扇：菜单栏需要 或 面板模块开启
        if bar.contains("fan") || (uiActive && (settings.isEnabled(.fans) || activeDetail == "fans")) {
            // 性能：面板关闭时只读 RPM（barOnly 跳过 F?Tg / 手动掩码——菜单栏用不到，
            // Intel 取样显示这两个调用占刷新耗时的约 3/4）
            let fans = refreshFans(barOnly: !uiActive)
            barFanRPM = fans.first?.rpm
            if uiActive { p.fans = fans }
        } else {
            barFanRPM = nil
            if uiActive { p.fans = [] }
        }

        // 网络
        if bar.contains("net") || (uiActive && (settings.isEnabled(.network) || activeDetail == "network")) {
            let net = refreshNet()
            barNetDown = net.down
            barNetUp = net.up
            if uiActive {
                p.netDown = net.down
                p.netUp = net.up
                p.netPeakDown = Swift.max(p.netPeakDown, net.down)
                p.netPeakUp = Swift.max(p.netPeakUp, net.up)
                p.netSessionDown = net.sessionDown
                p.netSessionUp = net.sessionUp
                p.interfaces = net.ifaces
                p.downHistory.append(net.down)
                p.upHistory.append(net.up)
                if p.downHistory.count > 120 { p.downHistory.removeFirst(p.downHistory.count - 120) }
                if p.upHistory.count > 120 { p.upHistory.removeFirst(p.upHistory.count - 120) }
            }
        } else {
            barNetDown = nil
            barNetUp = nil
            if uiActive { p.netDown = 0; p.netUp = 0; p.downHistory = []; p.upHistory = []; p.interfaces = [] }
            lastNet = nil
            lastNetIf = [:]
        }

        // 占用最多的进程（仅 CPU/内存详情页打开时采样）
        if uiActive && processDetailActive {
            let tops = topProcesses()
            p.topCPU = tops.cpu
            p.topMem = tops.mem
        }

        // 磁盘
        if bar.contains("disk") || (uiActive && (settings.isEnabled(.disk) || activeDetail == "disk")) {
            let disk = refreshDisk()
            barDiskRead = disk.read
            barDiskWrite = disk.write
            if uiActive { p.diskRead = disk.read; p.diskWrite = disk.write }
        } else {
            barDiskRead = nil
            barDiskWrite = nil
            if uiActive { p.diskRead = 0; p.diskWrite = 0 }
            lastDisk = nil
        }

        // 电源 + 功耗
        if bar.contains("bat") || bar.contains("pwr") || (uiActive && (settings.isEnabled(.power) || activeDetail == "power")) {
            barBattery = refreshBattery()
            let pw = PowerInfo.read()   // 只读一次，菜单栏与面板共用
            barPowerW = pw.flatMap { $0.smcSystemWatts ?? $0.systemWatts ?? $0.adapterWatts }
            if uiActive {
                p.battery = barBattery
                p.power = pw
                if let pw = pw, let w = pw.smcSystemWatts ?? pw.systemWatts ?? pw.adapterWatts {
                    p.powerHistory.append(w)
                    if p.powerHistory.count > 120 { p.powerHistory.removeFirst(p.powerHistory.count - 120) }
                }
                if let pw = pw, let a = pw.batteryAmps {
                    p.batteryAmpsHistory.append(a)
                    if p.batteryAmpsHistory.count > 120 { p.batteryAmpsHistory.removeFirst(p.batteryAmpsHistory.count - 120) }
                }
            }
        } else {
            barBattery = nil
            barPowerW = nil
            if uiActive { p.battery = nil; p.power = nil }
        }

        if uiActive { panel = p }   // 每个 tick 只发布一次
    }

    /// CPU/内存详情页打开时置 true（控制 top 进程采样开关）
    var processDetailActive = false
    /// 当前打开的详情页（控制对应模块按需采集）
    var activeDetail: String?

    // MARK: 温度告警（带回滞：超阈值报一次，回落 3°C 重新武装）

    private var alertFired: Set<String> = []

    private func checkTempAlert(_ value: Double?, key: String?, sensor: String) {
        guard let v = value, let k = key else { return }
        let threshold = Double(SettingsStore.shared.tempAlertThreshold)
        if v >= threshold {
            if !alertFired.contains(k) {
                alertFired.insert(k)
                postTempNotification(sensor: sensor, temp: v)
            }
        } else if v < threshold - 3, alertFired.contains(k) {
            alertFired.remove(k)
        }
    }

    private func postTempNotification(sensor: String, temp: Double) {
        // 防御：非打包环境（CLI 探针等）没有 bundle，UNUserNotificationCenter 会抛异常
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "温度告警"
            content.body = String(format: "%@ 温度 %.0f°C，已超过设定阈值", sensor, temp)
            content.sound = .default
            let req = UNNotificationRequest(identifier: "temp-\(sensor)-\(Int(Date().timeIntervalSince1970))",
                                            content: content, trigger: nil)
            center.add(req)
        }
    }

    /// 占用最多的进程（原生 libproc 采样：proc_listallpids + proc_pidinfo，不依赖外部 ps）
    /// CPU% = 两次采样的 CPU 时间差 / 采样间隔
    func topProcesses() -> (cpu: [ProcInfo], mem: [ProcInfo]) {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return ([], []) }
        var pids = [pid_t](repeating: 0, count: Int(count) + 1)
        let n = proc_listallpids(&pids, Int32(pids.count))
        guard n > 0 else { return ([], []) }

        let now = Date()
        var samples: [pid_t: (name: String, cpuNS: UInt64, memMB: Double)] = [:]
        for i in 0..<Int(n) {
            let pid = pids[i]
            if pid <= 0 { continue }
            var ti = ProcTaskInfo()
            let got = withUnsafeMutableBytes(of: &ti) { ptr -> Int32 in
                proc_pidinfo(pid, PROC_PIDTASKINFO, 0, ptr.baseAddress, Int32(MemoryLayout<ProcTaskInfo>.size))
            }
            guard got == MemoryLayout<ProcTaskInfo>.size else { continue }
            var nameBuf = [CChar](repeating: 0, count: 2048)
            proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            let name = String(cString: nameBuf)
            guard !name.isEmpty else { continue }
            let memMB = Double(ti.pti_resident_size) / 1_048_576
            samples[pid] = (name, ti.pti_total_user + ti.pti_total_system, memMB)
        }

        // 与上次快照做差 → CPU%
        var withCPU: [ProcInfo] = []
        for (pid, s) in samples {
            var cpuPct: Double = 0
            if let last = lastProcSamples[pid], now.timeIntervalSince(last.t) > 0 {
                let dNS = s.cpuNS >= last.cpuNS ? s.cpuNS - last.cpuNS : 0
                cpuPct = Double(dNS) / (now.timeIntervalSince(last.t) * 1e7) // 100% = 1e9 ns/s
            }
            if cpuPct > 0.1 || s.memMB > 30 {
                withCPU.append(ProcInfo(name: s.name, cpu: cpuPct, memMB: s.memMB))
            }
        }
        lastProcSamples = samples.mapValues { (cpuNS: $0.cpuNS, memMB: $0.memMB, t: now) }
        return (Array(withCPU.sorted { $0.cpu > $1.cpu }.prefix(6)),
                Array(withCPU.sorted { $0.memMB > $1.memMB }.prefix(6)))
    }

    // MARK: CPU

    private func refreshCPU() -> (total: Double, cores: [Double], user: Double, system: Double) {
        var numCPU: natural_t = 0
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPU, &info, &count)
        guard kr == KERN_SUCCESS, let arr = info else { return (0, [], 0, 0) }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: arr),
                          vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        var loads: [Double] = []
        var newLoad: [(used: Int, total: Int)] = []
        var sumUser = 0, sumSys = 0, sumTotal = 0
        for i in 0..<Int(numCPU) {
            let base = i * Int(CPU_STATE_MAX)
            let user = Int(arr[base + Int(CPU_STATE_USER)])
            let sys = Int(arr[base + Int(CPU_STATE_SYSTEM)])
            let nice = Int(arr[base + Int(CPU_STATE_NICE)])
            let idle = Int(arr[base + Int(CPU_STATE_IDLE)])
            sumUser += user + nice
            sumSys += sys
            let used = user + sys + nice
            let total = used + idle
            sumTotal += total
            newLoad.append((used, total))
            if lastCPULoad.count == Int(numCPU) {
                let du = Swift.max(used - lastCPULoad[i].used, 0)
                let dt = Swift.max(total - lastCPULoad[i].total, 0)
                loads.append(dt > 0 ? Double(du) / Double(dt) * 100 : 0)
            } else {
                loads.append(0)
            }
        }
        lastCPULoad = newLoad
        // 用户/系统占比（整体 tick 差值）
        var userPct: Double = 0
        var sysPct: Double = 0
        if lastCPUSums.total > 0 {
            let du = Swift.max(sumUser - lastCPUSums.user, 0)
            let ds = Swift.max(sumSys - lastCPUSums.system, 0)
            let dt = Swift.max(sumTotal - lastCPUSums.total, 0)
            if dt > 0 {
                userPct = Double(du) / Double(dt) * 100
                sysPct = Double(ds) / Double(dt) * 100
            }
        }
        lastCPUSums = (sumUser, sumSys, sumTotal)
        let avg = loads.isEmpty ? 0 : loads.reduce(0, +) / Double(loads.count)
        return (avg, loads, userPct, sysPct)
    }

    static func loadAverage() -> [Double] {
        var avgs = [Double](repeating: 0, count: 3)
        guard getloadavg(&avgs, 3) >= 0 else { return [] }
        return avgs.map { ($0 * 100).rounded() / 100 }
    }

    // MARK: 内存（构成分解 + 交换区 + 分页速率 + 压力等级）

    private func refreshMemory() -> (used: UInt64, total: UInt64) {
        var stat = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stat) { p -> kern_return_t in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, ProcessInfo.processInfo.physicalMemory) }
        let pageSize = UInt64(vm_kernel_page_size)
        let used = (UInt64(stat.active_count) + UInt64(stat.wire_count) + UInt64(stat.compressor_page_count)) * pageSize

        // 构成分解（页 → 字节）
        lastMemComp = (UInt64(stat.active_count) * pageSize,
                       UInt64(stat.wire_count) * pageSize,
                       UInt64(stat.compressor_page_count) * pageSize,
                       (UInt64(stat.inactive_count) + UInt64(stat.speculative_count)) * pageSize,
                       UInt64(stat.free_count) * pageSize)

        // 分页速率（换入/换出，累计计数差值）
        let now = Date()
        let pageins = UInt64(stat.pageins)
        let pageouts = UInt64(stat.pageouts)
        if let last = lastVMPage, now.timeIntervalSince(last.t) > 0 {
            let dt = now.timeIntervalSince(last.t)
            let di = pageins >= last.pageins ? pageins - last.pageins : 0
            let do_ = pageouts >= last.pageouts ? pageouts - last.pageouts : 0
            lastPageinRate = Double(di) * Double(pageSize) / dt
            lastPageoutRate = Double(do_) * Double(pageSize) / dt
        }
        lastVMPage = (pageins, pageouts, now)

        return (used, ProcessInfo.processInfo.physicalMemory)
    }

    /// 交换区用量（sysctl vm.swapusage："total = 1024.00M used = 0.00M free = 1024.00M"）
    static func swapUsage() -> (total: UInt64, used: UInt64)? {
        var size = 0
        guard sysctlbyname("vm.swapusage", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("vm.swapusage", &buf, &size, nil, 0) == 0 else { return nil }
        let s = String(cString: buf)
        func parse(_ label: String) -> UInt64? {
            guard let r = s.range(of: label + " = ([\\d.]+)M", options: .regularExpression) else { return nil }
            let numStr = s[r].replacingOccurrences(of: label + " = ", with: "").replacingOccurrences(of: "M", with: "")
            guard let mb = Double(numStr) else { return nil }
            return UInt64(mb * 1_048_576)
        }
        guard let total = parse("total"), let used = parse("used") else { return nil }
        return (total, used)
    }

    /// 内存压力等级（1 正常 2 警告 3 严重；读不到时按占用比例推算）
    static func memoryPressureLevel(usedFrac: Double) -> Int {
        var size = 0
        if sysctlbyname("kern.memorystatus_vm_pressure_level", nil, &size, nil, 0) == 0, size == MemoryLayout<Int32>.size {
            var level: Int32 = 0
            sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
            if level >= 1 && level <= 4 { return Int(level) }
        }
        if usedFrac < 0.7 { return 1 }
        if usedFrac < 0.85 { return 2 }
        return 3
    }

    // MARK: 温度

    private func refreshTemps() -> [SensorReading] {
        if !smc.opened { smc.ensureOpen() }
        guard smc.opened else { return lastGoodTemps }
        // 159 个 SMC 温度键逐秒读取代价较高；温度本身变化很慢，2 秒一次足够。
        // 失败期（lastGoodTemps 为空）不节流，保证首次加载与故障恢复能立即重试。
        if !lastGoodTemps.isEmpty,
           Date().timeIntervalSince(lastFullTempScan) < 2 {
            return lastGoodTemps
        }
        lastFullTempScan = Date()
        let found = tempKeys.compactMap { c in
            smc.temperature(c.key).map { SensorReading(key: c.key, label: c.label, value: $0) }
        }
        // SMC 偶发读取失败（与其他 SMC 客户端并发冲突时）：保留上次好数据，UI 不闪断
        if found.count < tempKeys.count / 2 && !lastGoodTemps.isEmpty {
            return lastGoodTemps
        }
        if !found.isEmpty { lastGoodTemps = found }
        return found
    }

    // MARK: 风扇

    /// - Parameter barOnly: 菜单栏模式（面板关闭）——只读转速，跳过目标转速与手动掩码。
    ///   写入保护期覆盖仅在面板 UI 可见时有意义，菜单栏模式无需完整状态。
    private func refreshFans(barOnly: Bool = false) -> [FanInfo] {
        // 首次启动 SMC 偶发打开失败：立即重试打开，而不是直接放弃（否则风扇卡片永远不出现）
        if !smc.opened { smc.ensureOpen() }
        guard smc.opened else { return lastGoodFans }
        func readAll() -> [FanInfo] {
            let n = smc.fanCount()
            guard n > 0 else { return [] }
            var result: [FanInfo] = []
            for i in 0..<n {
                // 性能优化：name/min/max 为静态元数据，缓存后每 tick 只读 Ac+Tg 两个键
                let rpm = smc.fanRPM(i)
                // 0 RPM 是 Apple Silicon 风扇停转的真实读数，不是读取失败；
                // 只有 nil（键不存在或读失败）才整体走粘性兜底。
                guard let rpm = rpm, rpm >= 0, rpm < 20000 else { return [] }
                let base: (name: String, min: Double, max: Double)
                if let s = fanStaticCache[i] {
                    base = s
                } else if let f = smc.fan(i) {
                    base = (f.name, f.min, f.max)
                    fanStaticCache[i] = base
                } else {
                    return []
                }
                // 安全防御：过滤手动→自动切换过渡期的畸形低转速（如 348/369）。
                // ⚠️ Apple Silicon 的 flt 读数会有 ±1~2 RPM 抖动（实测 F0Ac=999 / F0Mn=1000），
                //    不能再用严格 >= min，否则 M 系列风扇永远被判无效而不显示。
                //    保留 10% 容差：既能容纳抖动，又能挡住过渡期异常值。
                if rpm > 0, base.min > 0, rpm < base.min * 0.9 { return [] }
                var tgt = barOnly ? nil : smc.fanTarget(i)
                if let t = tgt, t < base.min {
                    // SMC 模式切换瞬间 F?Tg 可能读到 0：低于 min 视为无效，用上次好值兜底
                    tgt = lastGoodFans.first(where: { $0.id == base.name })?.target
                }
                // 手动模式判定：M 系列读 F?Md/F?md，Intel 读 FS! 掩码。
                // 读取失败（nil）时沿用上次值，避免瞬时读失败把手动误显示成自动。
                let forced: Bool
                if barOnly {
                    forced = false
                } else if let m = smc.fanIsManual(i) {
                    forced = m
                } else {
                    forced = lastGoodFans.first(where: { $0.id == base.name })?.forced ?? false
                }
                // 写入保护期：SMC 读回滞后 2~3 秒，用共享草稿钉住手动状态与目标转速，
                // 避免写入后的过渡帧把徽章 / 大数字 / 滑块闪回自动态（Intel 版同步写入无此问题）。
                var finalTarget = tgt
                var finalForced = forced
                if let guardState = fanWriteGuard(base.name) {
                    finalForced = guardState.forced
                    finalTarget = guardState.target
                }
                result.append(FanInfo(name: base.name, rpm: rpm, min: base.min, max: base.max,
                                      target: finalTarget,
                                      forced: finalForced))
            }
            return result
        }
        var result = readAll()
        if result.isEmpty {
            // 瞬时读取失败：重连 SMC 再试一次
            smc.reconnectIfNeeded()
            result = readAll()
        }
        // 仍失败：保留上次好数据（粘性值），避免菜单栏/卡片闪断消失
        if result.isEmpty && !lastGoodFans.isEmpty {
            return lastGoodFans
        }
        // barOnly 模式（target/forced 为占位值）不回写粘性缓存，
        // 避免污染面板重开时的兜底数据
        if !result.isEmpty && !barOnly { lastGoodFans = result }
        return result
    }

    // MARK: 风扇控制辅助工具（root setuid，root 可写 SMC——2026+ 锁定机型也适用）

    static let helperPath = "/usr/local/bin/macmeter-fanctl"

    var helperInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: Self.helperPath)
    }

    @discardableResult
    static func runHelper(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: helperPath)
        p.arguments = args
        // 干净环境：防止继承 WorkBuddy/终端的沙箱代理变量导致 exec 被拦截
        p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/" + NSUserName()]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do {
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
        } catch { return nil }
    }

    /// 风扇调速能力：辅助工具可用 或 直接写可用（老款 Mac）
    private var _canControlFans: Bool?
    /// 发布给 UI 的能力标志（安装辅助工具后更新）
    @Published var fanCapability: Bool = false
    /// Apple Silicon 上旧版辅助工具（只认 FS!/fpe2）必须升级，否则滑块可见但写入永远失败
    @Published var helperOutdated = false

    var canControlFans: Bool {
        if let c = _canControlFans { return c }
        let isAS = isAppleSilicon
        if helperInstalled, let status = Self.runHelper(["status"]) {
            // status 首行 arch=apple_silicon 是新 helper（v2.1.5+）的标志
            let hasArchTag = status.contains("arch=")
            if isAS && !hasArchTag {
                helperOutdated = true
                NSLog("[MacMeter] 检测到旧版辅助工具（Intel 专用），需升级")
                _canControlFans = false
                return false
            }
            helperOutdated = false
            NSLog("[MacMeter] 风扇控制: 辅助工具可用\(isAS ? " (Apple Silicon)" : "")")
            _canControlFans = true
            return true
        }
        // Apple Silicon 用户态无法直接写 SMC —— 必须走 root 辅助工具
        if isAS {
            _canControlFans = false
            NSLog("[MacMeter] Apple Silicon 风扇写入需 root 辅助工具")
            return false
        }
        // Intel 直接写探测（老款 Mac / root 环境）
        guard smc.opened, smc.fanCount() > 0 else { return false }
        let mask = smc.fanManualMask() ?? 0
        let ok = smc.write(key: "FS! ", type: "ui16",
                           bytes: [UInt8(mask >> 8), UInt8(mask & 0xff)])
        _canControlFans = ok
        NSLog("[MacMeter] 风扇控制: \(ok ? "直接写入可用" : "被锁定（需安装辅助工具）")")
        return ok
    }

    var isAppleSilicon: Bool {
        var size = 0
        sysctlbyname("hw.optional.arm64", nil, &size, nil, 0)
        return size > 0
    }

    func recheckFanCapability() {
        _canControlFans = nil
        helperOutdated = false
        fanCapability = canControlFans
    }

    /// 内存清理：通过 root 辅助工具执行 /usr/sbin/purge（回收空闲页与文件缓存）
    @Published var purging = false
    @Published var purgeResult: String?

    /// 辅助工具安装/更新（osascript admin 一次性授权）
    @Published var helperInstalling = false
    @Published var helperInstallResult: String?
    /// 从内存清理入口触发更新时，装好自动执行一次清理
    var autoPurgeAfterInstall = false

    func installOrUpdateHelper() {
        guard !helperInstalling else { return }
        guard let src = Bundle.main.path(forResource: "macmeter-fanctl", ofType: nil) else {
            helperInstallResult = "应用包内未找到辅助工具，请重新安装 MacMeter"
            return
        }
        helperInstalling = true
        helperInstallResult = "安装中…（请在弹出的窗口输入开机密码）"
        DispatchQueue.global(qos: .userInitiated).async {
            let script = "mkdir -p /usr/local/bin && cp '\(src)' /usr/local/bin/macmeter-fanctl && chown root:wheel /usr/local/bin/macmeter-fanctl && chmod 4755 /usr/local/bin/macmeter-fanctl"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "do shell script \"\(script)\" with prompt \"MacMeter 需要安装风扇控制辅助工具（请输入开机密码）\" with administrator privileges"]
            // 干净环境：防止继承沙箱代理变量导致子进程 exec 被拦截
            p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/" + NSUserName(), "USER": NSUserName()]
            var ok = false
            do {
                try p.run()
                p.waitUntilExit()
                ok = p.terminationStatus == 0
            } catch { }
            DispatchQueue.main.async {
                self.helperInstalling = false
                self.recheckFanCapability()
                self.helperInstallResult = ok ? "风扇调速已就绪，可以拖动滑块调整转速" : "安装已取消或失败 — 可点下方「复制安装命令」在终端手动完成"
                if ok && self.autoPurgeAfterInstall {
                    self.autoPurgeAfterInstall = false
                    self.purgeMemory()
                }
            }
        }
    }

    /// 授权弹窗失败时的备用方案：把等价的安装命令复制到剪贴板，用户可在终端手动执行
    func copyHelperInstallCommand() {
        guard let src = Bundle.main.path(forResource: "macmeter-fanctl", ofType: nil) else { return }
        let cmd = "sudo mkdir -p /usr/local/bin && sudo cp '\(src)' /usr/local/bin/macmeter-fanctl && sudo chown root:wheel /usr/local/bin/macmeter-fanctl && sudo chmod 4755 /usr/local/bin/macmeter-fanctl"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
    }

    func purgeMemory() {
        guard !purging else { return }
        guard helperInstalled else {
            purgeResult = L("Install the fan control helper first (Settings → Fans → Enable fan control)")
            return
        }
        purging = true
        purgeResult = L("Purging…")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Self.runHelper(["purge"]) != nil
            DispatchQueue.main.async {
                self.purging = false
                self.purgeResult = ok ? L("Purge completed — file caches released")
                    : L("Helper may be outdated — reinstall it via the Fans card, then retry")
            }
        }
    }

    /// 设置风扇目标转速（须在 min~max 区间内）
    @discardableResult
    func setFanTarget(index: Int, rpm: Double) -> Bool {
        guard index >= 0, index < panel.fans.count else { return false }
        let info = panel.fans[index]
        guard rpm >= info.min, rpm <= info.max else { return false }
        let ok: Bool
        if helperInstalled {
            ok = Self.runHelper(["set", "\(index)", "\(Int(rpm.rounded()))"]) != nil
        } else {
            guard smc.setFanManual(index, manual: true) else { return false }
            ok = smc.writeFanTarget(index, rpm: rpm)
        }
        if ok {
            // 写入成功后 SMC 读回仍滞后，先钉住期望状态；
            // 紧随的 refresh() 会读到过渡态旧值，由保护期挡在 UI 之外。
            guardFanWrite(info.name, forced: true, target: rpm, lockDraft: true)
        }
        refresh()
        return ok
    }

    /// 恢复风扇自动模式
    @discardableResult
    func restoreFanAuto(index: Int) -> Bool {
        guard index >= 0, index < panel.fans.count else { return false }
        let info = panel.fans[index]
        let ok: Bool
        if helperInstalled {
            ok = Self.runHelper(["auto", "\(index)"]) != nil
        } else {
            ok = smc.setFanManual(index, manual: false)
        }
        if ok {
            // 恢复自动只钉住「自动」徽章（防止过渡帧闪回手动），
            // 但不锁草稿：syncDraft 须实时跟随实际转速，否则滑块卡住 3.5 秒。
            guardFanWrite(info.name, forced: false, target: info.rpm, lockDraft: false)
        }
        refresh()
        return ok
    }

    /// 退出时恢复全部风扇自动（含辅助工具路径）
    func restoreAllFansOnExit() {
        if helperInstalled {
            for i in 0..<max(smc.fanCount(), 0) { _ = Self.runHelper(["auto", "\(i)"]) }
        } else if canControlFans {
            smc.restoreAllFansAuto()
        }
    }

    // MARK: 网络（sysctl NET_RT_IFLIST2，手动按字节偏移解析）
    //
    // ⚠️ Swift 导入的 if_msghdr2 布局与内核实际布局不一致，必须手动偏移解析。
    // 内核实测偏移（macOS 12 x86_64）：msgLen@0(u16LE) type@3(u8, 0x12=RTM_IFINFO2)
    //   if_data64 基址@32：ifi_type@32  mtu@40  ibytes@96  obytes@104
    // 偏移已与 netstat -ibn 数值对照验证一致。

    private func netBytes() -> (rx: UInt64, tx: UInt64, perIf: [UInt16: (rx: UInt64, tx: UInt64)])? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len: Int = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return nil }

        func le64(_ base: Int) -> UInt64 {
            var v: UInt64 = 0
            for i in 0..<8 { v |= UInt64(buf[base + i]) << (8 * i) }
            return v
        }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var perIf: [UInt16: (rx: UInt64, tx: UInt64)] = [:]
        var pos = 0
        while pos + 112 <= len {
            let msgLen = Int(buf[pos]) | Int(buf[pos + 1]) << 8
            guard msgLen > 0 else { break }
            if buf[pos + 3] == 0x12 { // RTM_IFINFO2
                let ifiType = buf[pos + 32]
                if ifiType != 0x18 { // 排除回环
                    let idx = UInt16(buf[pos + 4]) | UInt16(buf[pos + 5]) << 8
                    let irx = le64(pos + 96)
                    let itx = le64(pos + 104)
                    rx += irx
                    tx += itx
                    perIf[idx, default: (0, 0)] = ((perIf[idx]?.rx ?? 0) + irx, (perIf[idx]?.tx ?? 0) + itx)
                }
            }
            pos += msgLen
        }
        return (rx, tx, perIf)
    }

    /// 接口索引 → 名称（en0 / en1...）
    static func ifaceName(_ idx: UInt16) -> String {
        var buf = [CChar](repeating: 0, count: 128)
        guard if_indextoname(UInt32(idx), &buf) != nil else { return "if\(idx)" }
        return String(cString: buf)
    }

    private func refreshNet() -> (down: Double, up: Double, ifaces: [IfaceRate], sessionDown: UInt64, sessionUp: UInt64) {
        guard let cur = netBytes() else { return (0, 0, [], sessionDown, sessionUp) }
        let now = Date()
        var down: Double = 0
        var up: Double = 0
        if let last = lastNet, now.timeIntervalSince(last.t) > 0 {
            let dt = now.timeIntervalSince(last.t)
            // 计数器在睡眠唤醒/网卡重置后可能归零，必须防下溢（UInt64 减出负数会崩溃）
            let dRx = cur.rx >= last.rx ? cur.rx - last.rx : 0
            let dTx = cur.tx >= last.tx ? cur.tx - last.tx : 0
            down = Double(dRx) / dt
            up = Double(dTx) / dt
            sessionDown += dRx
            sessionUp += dTx
        }
        // 每接口速率
        var ifaces: [IfaceRate] = []
        for (idx, cur2) in cur.perIf {
            var idown: Double = 0
            var iup: Double = 0
            if let lastIf = lastNetIf[idx], now.timeIntervalSince(lastIf.t) > 0 {
                let drx = cur2.rx >= lastIf.rx ? cur2.rx - lastIf.rx : 0
                let dtx = cur2.tx >= lastIf.tx ? cur2.tx - lastIf.tx : 0
                idown = Double(drx) / now.timeIntervalSince(lastIf.t)
                iup = Double(dtx) / now.timeIntervalSince(lastIf.t)
            }
            ifaces.append(IfaceRate(name: Self.ifaceName(idx), down: idown, up: iup))
        }
        lastNetIf = cur.perIf.mapValues { (rx: $0.rx, tx: $0.tx, t: now) }
        lastNet = (cur.rx, cur.tx, now)
        ifaces.sort { ($0.down + $0.up) > ($1.down + $1.up) }
        return (down, up, Array(ifaces.prefix(5)), sessionDown, sessionUp)
    }

    // MARK: 磁盘（IOKit IOBlockStorageDriver Statistics）

    private func diskTotals() -> (r: UInt64, w: UInt64)? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iter) }
        var r: UInt64 = 0
        var w: UInt64 = 0
        var any = false
        var entry = IOIteratorNext(iter)
        while entry != 0 {
            // ⚠️ 必须把当前对象捕获为常量：defer 在作用域结束时执行，而循环末尾会
            //    给 entry 赋下一个对象。直接 defer { IOObjectRelease(entry) } 会释放错对象，
            //    导致后续 IORegistryEntrySearchCFProperty 读到失效对象 → 磁盘速率恒为 0（M 系列必现）。
            let current = entry
            defer { IOObjectRelease(current) }
            if let cf = IORegistryEntrySearchCFProperty(current, kIOServicePlane, "Statistics" as CFString, kCFAllocatorDefault, 0),
               let dict = cf as? [String: Any] {
                r += dict["Bytes (Read)"] as? UInt64 ?? 0
                w += dict["Bytes (Write)"] as? UInt64 ?? 0
                any = true
            }
            entry = IOIteratorNext(iter)
        }
        return any ? (r, w) : nil
    }

    private func refreshDisk() -> (read: Double, write: Double) {
        guard let cur = diskTotals() else { return (0, 0) }
        let now = Date()
        var read: Double = 0
        var write: Double = 0
        if let last = lastDisk, now.timeIntervalSince(last.t) > 0 {
            let dt = now.timeIntervalSince(last.t)
            // 同样防计数器重置导致的 UInt64 下溢
            let dR = cur.r >= last.r ? cur.r - last.r : 0
            let dW = cur.w >= last.w ? cur.w - last.w : 0
            read = Double(dR) / dt
            write = Double(dW) / dt
        }
        lastDisk = (cur.r, cur.w, now)
        return (read, write)
    }

    // MARK: 电源

    private func refreshBattery() -> BatteryInfo? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for ps in sources {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
            // ⚠️ 键名在不同 macOS 版本可能是 "Type" 或 "Power Source Type"，两者都接受
            let typeStr = (desc["Type"] as? String) ?? (desc["Power Source Type"] as? String) ?? ""
            guard typeStr == "InternalBattery" else { continue }
            let cur = desc["Current Capacity"] as? Int ?? 0
            let max = desc["Max Capacity"] as? Int ?? 100
            let state = desc["Power Source State"] as? String ?? ""
            let charging = desc["Is Charging"] as? Bool ?? false
            let pct = max > 0 ? Int(Double(cur) / Double(max) * 100) : 0
            var minutes: Int? = nil
            let est = IOPSGetTimeRemainingEstimate()
            if !charging, est > 0, est.isFinite {
                minutes = Int(est / 60)
            }
            // 健康度 / 循环 / 温度 / 容量：AppleSmartBattery 注册表（台式机无此服务）
            var health: Double? = nil
            var cycles: Int? = nil
            var tempC: Double? = nil
            var maxMah: Int? = nil
            var designMah: Int? = nil
            var biter: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"), &biter) == KERN_SUCCESS {
                defer { IOObjectRelease(biter) }
                let bent = IOIteratorNext(biter)
                if bent != 0 {
                    defer { IOObjectRelease(bent) }
                    func propI(_ k: String) -> Int? {
                        guard let cf = IORegistryEntryCreateCFProperty(bent, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else { return nil }
                        return cf as? Int
                    }
                    let rawMax = propI("AppleRawMaxCapacity") ?? propI("MaxCapacity")
                    let design = propI("DesignCapacity")
                    if let r = rawMax, let d = design, d > 0 {
                        maxMah = r
                        designMah = d
                        health = Double(r) / Double(d) * 100
                    }
                    cycles = propI("CycleCount")
                    if let t = propI("Temperature"), t > 0 {   // 百分之一摄氏度
                        tempC = Double(t) / 100.0
                    }
                }
            }
            return BatteryInfo(percent: pct,
                               charging: charging,
                               acPowered: state == "AC Power",
                               timeToEmptyMinutes: minutes,
                               health: health,
                               cycles: cycles,
                               tempC: tempC,
                               maxMah: maxMah,
                               designMah: designMah)
        }
        return nil
    }
}

// MARK: - 格式化工具

enum Fmt {
    static func rate(_ bps: Double) -> String {
        if bps >= 1_048_576 { return String(format: "%.1f MB/s", bps / 1_048_576) }
        if bps >= 1024 { return String(format: "%.1f KB/s", bps / 1024) }
        return String(format: "%.0f B/s", bps)
    }

    /// 菜单栏紧凑速率（↓2.1K ↑340B）
    static func rateShort(_ bps: Double) -> String {
        if bps >= 1_048_576 { return String(format: "%.1fM", bps / 1_048_576) }
        if bps >= 1024 { return String(format: "%.0fK", bps / 1024) }
        return String(format: "%.0fB", bps)
    }

    static func bytes(_ b: UInt64) -> String {
        let v = Double(b)
        if v >= 1_073_741_824 { return String(format: "%.1f GB", v / 1_073_741_824) }
        if v >= 1_048_576 { return String(format: "%.0f MB", v / 1_048_576) }
        if v >= 1024 { return String(format: "%.0f KB", v / 1024) }
        return "\(b) B"
    }

    /// 功率紧凑格式（⚡13.4W / ⚡0.8W）
    static func watts(_ w: Double) -> String {
        w >= 100 ? String(format: "%.0fW", w) : String(format: "%.1fW", w)
    }
}
