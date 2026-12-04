import Foundation
import IOKit

// MARK: - AppleSMC user-client ABI（对齐 osx-cpu-temp / smc-fuzzer 的 C 布局）
//
// 协议：selector 固定为 KERNEL_INDEX_SMC = 2，命令放在 data8 字段：
//   SMC_CMD_READ_KEYINFO = 9  → 输出 keyInfo（dataSize/dataType）
//   SMC_CMD_READ_BYTES   = 5  → 输出 bytes（需先填 keyInfo.dataSize）
//   SMC_CMD_READ_INDEX   = 8  → 输入 key=索引，输出 key=该索引处的键名
//
// ⚠️ Swift 会自行重排 struct 布局（算出 76 字节），内核期望 80 字节（C 布局），
//    因此用显式 padding 字段硬性对齐，总大小必须 80。

private typealias SMCBytes32 = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

private struct SMCKeyData {
    // C 偏移 0x00：key (4)
    var key: UInt32 = 0
    // C 偏移 0x04：SMCKeyData_vers_t = major/minor/build/reserved + UInt16 release (6)
    var versMajor: UInt8 = 0
    var versMinor: UInt8 = 0
    var versBuild: UInt8 = 0
    var versReserved: UInt8 = 0
    var versRelease: UInt16 = 0
    // 偏移 0x0A：2 字节对齐填充 → 下一字段从 0x0C 开始
    var pad1: UInt16 = 0
    // C 偏移 0x0C：SMCKeyData_pLimitData_t (16)
    var plVersion: UInt16 = 0
    var plLength: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
    // C 偏移 0x1C：SMCKeyData_keyInfo_t = dataSize/dataType/dataAttributes (12)
    // ⚠️ dataSize 在 C 头里是 IOByteCount32（固定 32 位），不是随架构变化的 IOByteCount。
    //    x86_64 下两者都是 4 字节所以没问题；arm64 下 IOByteCount 变 8 字节，
    //    会让后续 result/data8/bytes 全部偏移 4 字节，SMC 读取静默失败（所有键返回 nil）。
    var keyInfoDataSize: IOByteCount32 = 0
    var keyInfoDataType: UInt32 = 0
    var keyInfoAttributes: UInt8 = 0
    var pad2: UInt8 = 0
    var pad3: UInt8 = 0
    var pad4: UInt8 = 0
    // C 偏移 0x28：result/status/data8 + 1 字节填充
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var pad5: UInt8 = 0
    // C 偏移 0x2C：data32 (4)
    var data32: UInt32 = 0
    // C 偏移 0x30：bytes (32)
    var bytes = SMCBytes32(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

enum SMCError: Error { case notAvailable, kernelError(kern_return_t), keyNotFound, badResult(UInt8) }

final class SMC {
    static let shared = SMC()
    private var connection: io_connect_t = 0
    private(set) var opened = false

    private init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        let kr = IOServiceOpen(service, mach_task_self_, 0, &connection)
        opened = (kr == KERN_SUCCESS)
    }

    deinit {
        if opened { IOServiceClose(connection) }
    }

    private var lastReconnect = Date.distantPast

    /// 性能：键的 type/size 是硬件固有属性，永不变化。缓存后 raw() 从
    /// 「KEYINFO + BYTES 两次内核调用」降为「BYTES 一次」，温度全量扫描（159 键）省一半开销。
    /// 只缓存成功结果：瞬时读取失败不写入缓存，下次 tick 自然重试。
    private var keyInfoCache: [String: (type: String, size: Int)] = [:]

    /// 性能：风扇数量 FNum 是静态值，缓存避免每 tick 重复读取
    private var cachedFanCount: Int?

    /// 休眠唤醒后 SMC 用户连接可能失效，关闭重开即可恢复
    /// - Parameter force: 跳过 60 秒节流（用于系统唤醒事件）
    func reconnectIfNeeded(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastReconnect) > 60 else { return }
        lastReconnect = Date()
        if opened {
            IOServiceClose(connection)
            opened = false
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var c: io_connect_t = 0
        if IOServiceOpen(service, mach_task_self_, 0, &c) == KERN_SUCCESS {
            connection = c
            opened = true
            cachedFanCount = nil   // 重连后重新探测风扇数量，避免缓存到失败期的 0
        }
        NSLog("[MacMeter] SMC 重连: \(opened ? "成功" : "失败")")
    }

    /// 首次打开失败后的自动恢复：App 启动瞬间 IOServiceOpen 偶发失败（系统忙/服务未就绪），
    /// 旧逻辑里 refreshFans/refreshTemps 见 opened=false 直接返回空数据，永远不会再尝试打开，
    /// 风扇/温度卡片就永远不出现。此方法在未打开时立即重试（不受 60 秒节流限制），
    /// 开销为一次 IOServiceGetMatchingService + IOServiceOpen，未打开期间每秒一次可接受。
    func ensureOpen() {
        guard !opened else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var c: io_connect_t = 0
        if IOServiceOpen(service, mach_task_self_, 0, &c) == KERN_SUCCESS {
            connection = c
            opened = true
            cachedFanCount = nil
            keyInfoCache.removeAll()   // 重新缓存键元数据
            NSLog("[MacMeter] SMC 延迟打开成功")
        }
    }

    // MARK: 底层调用

    private func call(_ input: inout SMCKeyData, debug: Bool = false) -> SMCKeyData? {
        var output = SMCKeyData()
        var outSize = 80
        let kr = IOConnectCallStructMethod(connection, 2, &input, 80, &output, &outSize)
        if debug { print("  [call] key=\(Self.fourCCToString(input.key)) cmd=\(input.data8) kr=\(kr) result=\(output.result) outSize=\(outSize)") }
        guard kr == KERN_SUCCESS else { return nil }
        guard output.result == 0 else { return nil }
        return output
    }

    /// 读一个键的原始字节（KEYINFO → BYTES；元数据命中缓存时只需 BYTES 一步）
    func raw(_ key: String, debug: Bool = false) -> (type: String, size: Int, bytes: [UInt8])? {
        guard opened else { return nil }
        let meta: (type: String, size: Int)
        if let cached = keyInfoCache[key] {
            meta = cached
        } else {
            var input = SMCKeyData()
            input.key = Self.fourCC(key)
            input.data8 = 9 // READ_KEYINFO
            guard let info = call(&input, debug: debug) else { return nil }
            let ds = Int(info.keyInfoDataSize)
            guard ds > 0, ds <= 32 else { return nil }
            meta = (Self.fourCCToString(info.keyInfoDataType), ds)
            keyInfoCache[key] = meta
        }

        var input2 = SMCKeyData()
        input2.key = Self.fourCC(key)
        input2.data8 = 5 // READ_BYTES
        input2.keyInfoDataSize = IOByteCount32(meta.size)
        guard let data = call(&input2) else { return nil }
        let bytes = withUnsafeBytes(of: data.bytes) { Array($0.prefix(meta.size)) }
        return (type: meta.type, size: meta.size, bytes: bytes)
    }

    /// 枚举第 index 个键名（READ_INDEX）
    func keyName(at index: Int) -> String? {
        guard opened else { return nil }
        var input = SMCKeyData()
        // ⚠️ READ_INDEX 的索引放在 data32（不是 key）；Stats 等实现均如此。
        //    此前写在 key 字段导致 M 系列上枚举永远失败，候选表外的传感器无法补全。
        input.data32 = UInt32(index)
        input.data8 = 8 // READ_INDEX
        guard let out = call(&input) else { return nil }
        return Self.fourCCToString(out.key)
    }

    func keyCount() -> Int {
        guard let v = raw("#KEY"), v.size >= 4 else { return 0 }
        let b = v.bytes
        return Int(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
    }

    /// 写入键值（SMC_CMD_WRITE_BYTES = 6）。仅用于风扇控制等受控场景。
    @discardableResult
    func write(key: String, type: String, bytes: [UInt8]) -> Bool {
        guard opened, !bytes.isEmpty, bytes.count <= 32 else { return false }
        var input = SMCKeyData()
        input.key = Self.fourCC(key)
        input.data8 = 6 // WRITE_BYTES
        input.keyInfoDataSize = IOByteCount32(bytes.count)
        input.keyInfoDataType = Self.fourCC(type)
        _ = withUnsafeMutableBytes(of: &input.bytes) { dst in
            bytes.withUnsafeBytes { src in
                memcpy(dst.baseAddress!, src.baseAddress!, bytes.count)
            }
        }
        var output = SMCKeyData()
        var outSize = 80
        let kr = IOConnectCallStructMethod(connection, 2, &input, 80, &output, &outSize)
        return kr == KERN_SUCCESS && output.result == 0
    }

    // MARK: 风扇控制（写 F?Tg 目标转速 + FS! 手动模式位掩码）

    /// FS! 掩码（ui16，bit n = 第 n 个风扇强制手动模式）——仅 Intel 有此键
    func fanManualMask() -> UInt16? {
        guard let v = raw("FS! "), v.size >= 2 else { return nil }
        return UInt16(v.bytes[0]) << 8 | UInt16(v.bytes[1])
    }

    /// 风扇是否处于手动模式（跨架构统一入口）
    /// - Intel：`FS! ` 的 bit n；M 系列没有 FS! 键，改用 `F?Md`（大写，M1–M4）
    ///   或 `F?md`（小写，M5），值为 1 表示手动。
    /// - 读取失败时返回 nil（调用方据此保留上次状态，不要误判为自动）。
    func fanIsManual(_ index: Int) -> Bool? {
        if let mask = fanManualMask() {
            return (mask >> UInt16(index)) & 1 == 1
        }
        // Apple Silicon：模式键按代际大小写不同，逐个探测
        for key in [String(format: "F%dMd", index), String(format: "F%dmd", index)] {
            guard let v = raw(key), v.size >= 1 else { continue }
            if let val = Self.decode(v) { return val >= 0.5 }
        }
        return nil
    }

    @discardableResult
    func setFanManual(_ index: Int, manual: Bool) -> Bool {
        var mask = fanManualMask() ?? 0
        let bit = UInt16(1) << UInt16(index)
        if manual { mask |= bit } else { mask &= ~bit }
        return write(key: "FS! ", type: "ui16",
                     bytes: [UInt8(mask >> 8), UInt8(mask & 0xff)])
    }

    /// 写目标转速（fpe2：值 ×4，大端 2 字节）。调用方须保证 rpm 在 min~max 区间。
    @discardableResult
    func writeFanTarget(_ index: Int, rpm: Double) -> Bool {
        let v = UInt16(max(0, (rpm * 4).rounded()))
        return write(key: String(format: "F%dTg", index), type: "fpe2",
                     bytes: [UInt8(v >> 8), UInt8(v & 0xff)])
    }

    /// 读取目标转速（Intel=fpe2，Apple Silicon=flt，统一走 decode）
    func fanTarget(_ index: Int) -> Double? {
        guard let v = raw(String(format: "F%dTg", index)) else { return nil }
        return Self.decode(v)
    }

    /// 只读实时转速（F?Ac）——配合静态元数据缓存，每 tick 省去 name/min/max 三次读取
    /// ⚠️ Apple Silicon 上该键是 flt（小端 Float），不是 Intel 的 fpe2，必须按 keyInfo 类型解码
    func fanRPM(_ index: Int) -> Double? {
        guard let v = raw(String(format: "F%dAc", index)) else { return nil }
        return Self.decode(v)
    }

    /// 功耗/电压等定点或浮点键 → 数值
    /// Intel 是 sp78（8.8 大端定点），Apple Silicon 是 flt（小端 Float，单位直接是 W/V）。
    /// 必须按 keyInfo 返回的 type 解码，不能写死 sp78，否则 M 系列上 PSTR/PCPC 恒为 nil。
    func fixed(_ key: String) -> Double? {
        guard let v = raw(key) else { return nil }
        return Self.decode(v)
    }

    /// 恢复全部风扇自动模式（应用退出时调用）
    func restoreAllFansAuto() {
        let n = fanCount()
        for i in 0..<n { setFanManual(i, manual: false) }
    }

    // MARK: 数值解码

    static func decode(_ raw: (type: String, size: Int, bytes: [UInt8])?) -> Double? {
        guard let r = raw, r.size > 0 else { return nil }
        func be16(_ o: Int) -> UInt16 { UInt16(r.bytes[o]) << 8 | UInt16(r.bytes[o + 1]) }
        switch r.type {
        case "sp78": return Double(Int16(bitPattern: be16(0))) / 256.0
        case "sp5b": return Double(Int16(bitPattern: be16(0))) / 32.0
        case "sp1e": return Double(Int16(bitPattern: be16(0))) / 4.0
        case "fpe2": return Double(Int16(bitPattern: be16(0))) / 4.0
        case "flt":
            guard r.size >= 4 else { return nil }
            let bits = UInt32(r.bytes[0]) | UInt32(r.bytes[1]) << 8 | UInt32(r.bytes[2]) << 16 | UInt32(r.bytes[3]) << 24
            let f = Float(bitPattern: bits)
            return f.isFinite ? Double(f) : nil
        case "ui8 ": return Double(r.bytes[0])
        case "ui8": return Double(r.bytes[0])
        case "ui16": return Double(be16(0))
        case "si8": return Double(Int8(bitPattern: r.bytes[0]))
        case "si16": return Double(Int16(bitPattern: be16(0)))
        case "ui32":
            guard r.size >= 4 else { return nil }
            return Double(UInt32(r.bytes[3]) | UInt32(r.bytes[2]) << 8 | UInt32(r.bytes[1]) << 16 | UInt32(r.bytes[0]) << 24)
        case "ioft":
            guard r.size >= 8 else { return nil }
            var v: UInt64 = 0
            for i in 0..<8 { v |= UInt64(r.bytes[i]) << (8 * i) }
            return Double(v)
        default:
            return nil
        }
    }

    /// 温度（校验 0~130°C）
    func temperature(_ key: String) -> Double? {
        guard let d = Self.decode(raw(key)), d > 0, d < 130 else { return nil }
        return d
    }

    // MARK: 风扇

    struct FanReading {
        let rpm: Double
        let min: Double
        let max: Double
        let name: String
    }

    func fanCount() -> Int {
        if let n = cachedFanCount { return n }
        // 首选 FNum（Intel / 多数 M 系列都有）。
        if let v = raw("FNum"), v.size > 0 {
            let n = Int(v.bytes[0])
            if n > 0 { cachedFanCount = n; return n }
        }
        // 兜底：部分 Apple Silicon 机型（如 M1 Pro MacBook Pro）FNum 缺失或返回 0，
        // 但 F?Ac 实际可读。逐个探测转速键，避免把有风扇的机型误判成无风扇。
        var detected = 0
        for i in 0..<8 {
            guard raw(String(format: "F%dAc", i)) != nil else { break }
            detected = i + 1
        }
        // 探测完成（含"确实没有风扇"）也缓存，避免无风扇机型每秒重复探测 8 个键。
        if opened { cachedFanCount = detected }
        return detected
    }

    func fan(_ index: Int) -> FanReading? {
        func fanVal(_ k: String) -> Double? {
            guard let v = raw(k) else { return nil }
            if v.type == "fpe2", v.size >= 2 { return Double(UInt16(v.bytes[0]) << 8 | UInt16(v.bytes[1])) / 4.0 }
            return Self.decode(v)
        }
        let p = String(format: "F%d", index)
        // Apple Silicon 笔记本低负载时风扇完全停转，F?Ac 合法读到 0 RPM。
        // 只有「键读不到」才算失败；0 是真实测量值，不能丢掉，否则风扇卡片整体消失。
        guard let rpm = fanVal(p + "Ac"), rpm >= 0, rpm < 20000 else { return nil }
        // F0ID 的字节 4 之后是风扇描述名
        var name: String? = nil
        if let idv = raw(p + "ID"), idv.size > 4 {
            let s = String(bytes: idv.bytes[4...], encoding: .utf8)?
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
            if let s = s, !s.isEmpty { name = s }
        }
        let lo = fanVal(p + "Mn") ?? 0
        var hi = fanVal(p + "Mx") ?? 0
        // 个别 M 系列机型不暴露 F?Mx，给一个合理上限，避免 min=max=0 让滑杆失效。
        if hi <= lo { hi = lo > 0 ? lo * 4 : 6000 }
        return FanReading(rpm: rpm,
                          min: lo,
                          max: hi,
                          name: name ?? String(format: NSLocalizedString("Fan %d", comment: ""), index + 1))
    }

    // MARK: fourCC

    static func fourCC(_ s: String) -> UInt32 {
        var v: UInt32 = 0
        for b in s.utf8.prefix(4) { v = (v << 8) | UInt32(b) }
        return v
    }

    static func fourCCToString(_ v: UInt32) -> String {
        let b = [UInt8((v >> 24) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]
        return String(bytes: b.map { $0 == 0 ? 0x20 : $0 }, encoding: .ascii)?
            .trimmingCharacters(in: .whitespaces) ?? "????"
    }
}
