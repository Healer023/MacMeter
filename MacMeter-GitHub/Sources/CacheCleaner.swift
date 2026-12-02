import Foundation

// MARK: - 缓存清理（安全白名单策略）
//
// 范围：仅 ~/Library/Caches 的一级子项（缓存目录本身设计为可随时重建）
// 安全规则：
//   1. 跳过 Apple 系统缓存（com.apple.*）——保守起见不动系统组件
//   2. 跳过 MacMeter 自己的缓存
//   3. 只清理超过 3 天未修改的条目（正在活跃使用的缓存不受影响）
//   4. 只清一级子项，不递归扫全盘

final class CacheCleaner {
    static let shared = CacheCleaner()
    private var timer: Timer?
    private var running = false

    private init() {}

    func start() {
        // 每 30 分钟检查一次是否到达清理时间点
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            self?.checkAndClean()
        }
        timer = t
        checkAndClean()   // 启动时也检查（比如错过的时间点）
    }

    func checkAndClean() {
        let s = SettingsStore.shared
        guard s.autoClean else { return }
        if let last = s.lastCleanAt,
           Date().timeIntervalSince(last) < Double(s.cleanIntervalHours) * 3600 {
            return
        }
        cleanNow { freed, count in
            let s = SettingsStore.shared
            s.lastCleanAt = Date()
            if count > 0 {
                s.lastCleanResult = String(format: NSLocalizedString("Freed %@ (%d items) · %@", comment: ""),
                                           Fmt.bytes(freed), count,
                                           DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short))
            } else {
                s.lastCleanResult = String(format: NSLocalizedString("Nothing to clean · %@", comment: ""),
                                           DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short))
            }
            NSLog("[MacMeter] 缓存清理完成: \(Fmt.bytes(freed)) / \(count) 项")
        }
    }

    /// 手动/自动清理入口（后台执行，主线程回调）
    func cleanNow(completion: ((UInt64, Int) -> Void)? = nil) {
        guard !running else { return }
        running = true
        DispatchQueue.global(qos: .utility).async {
            let result = Self.clean()
            DispatchQueue.main.async {
                self.running = false
                completion?(result.0, result.1)
            }
        }
    }

    // MARK: 核心清理逻辑

    private static let maxIdleAge: TimeInterval = 3 * 86400 // 超过 3 天未修改才清

    static func clean() -> (freed: UInt64, count: Int) {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return (0, 0) }
        guard let entries = try? fm.contentsOfDirectory(at: caches, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles]) else { return (0, 0) }

        var freed: UInt64 = 0
        var count = 0
        let now = Date()

        for entry in entries {
            let name = entry.lastPathComponent
            // 安全跳过规则
            if name == "com.healer.macmeter" { continue }        // 自己
            if name.lowercased().hasPrefix("com.apple.") { continue } // Apple 系统缓存
            guard let vals = try? entry.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]) else { continue }
            guard let mtime = vals.contentModificationDate, now.timeIntervalSince(mtime) > maxIdleAge else { continue }

            let size = directorySize(entry)
            do {
                try fm.removeItem(at: entry)
                freed += size
                count += 1
                NSLog("[MacMeter] 清理缓存: \(name) (\(Fmt.bytes(size)))")
            } catch {
                // 权限/占用中：跳过
            }
        }
        return (freed, count)
    }

    private static func directorySize(_ url: URL) -> UInt64 {
        let fm = FileManager.default
        var total: UInt64 = 0
        if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let file as URL in en {
                if let vals = try? file.resourceValues(forKeys: [.fileSizeKey]), let size = vals.fileSize {
                    total += UInt64(size)
                }
            }
        }
        return total
    }
}
