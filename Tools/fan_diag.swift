import Foundation

/// MacMeter 风扇诊断：在终端直接运行，打印本机 SMC 风扇相关键的原始读数。
/// 编译：swiftc -O Sources/SMC.swift Tools/fan_diag.swift -o fan_diag
@main
struct FanDiag {
    static func main() {
        let smc = SMC.shared
        print("=== MacMeter fan diagnostic ===")
        print("SMC connection: \(smc.opened ? "OK" : "FAILED")")
        guard smc.opened else {
            print("Cannot open AppleSMC user client. Try reinstalling with the Apple Silicon build.")
            return
        }

        func show(_ key: String) {
            guard let v = smc.raw(key) else {
                print("\(key) : <key not readable>")
                return
            }
            let hex = v.bytes.map { String(format: "%02X", $0) }.joined()
            let decoded = SMC.decode(v).map { String(format: "%.2f", $0) } ?? "n/a"
            print("\(key) : type=\(v.type) size=\(v.size) bytes=\(hex) decoded=\(decoded)")
        }

        print("Key count (#KEY): \(smc.keyCount())")
        show("FNum")
        let n = smc.fanCount()
        print("fanCount() = \(n)")
        for i in 0..<max(n, 2) {
            let p = String(format: "F%d", i)
            print("-- fan \(i) --")
            show(p + "Ac")
            show(p + "Mn")
            show(p + "Mx")
            show(p + "Tg")
            show(p + "Md")
            show(p + "md")
            show(p + "ID")
        }

        if n == 0 {
            print("RESULT: no fan detected (FNum missing/zero and F?Ac not readable)")
        } else if (0..<n).allSatisfy({ (smc.fanRPM($0) ?? -1) <= 0 }) {
            print("RESULT: fans exist but are PARKED at 0 RPM — normal on Apple Silicon laptops at low load")
        } else {
            print("RESULT: fan readings look normal")
        }
    }
}
