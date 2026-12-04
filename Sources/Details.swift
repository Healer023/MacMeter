import SwiftUI

// MARK: - 详情页公共组件（复刻截图：彩点状态头条 + 大数字 + 分段条）

struct StatusHeadline: View {
    let color: Color
    let text: String
    let sub: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(text)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Palette.navy)
            }
            Text(sub)
                .font(.system(size: 11))
                .foregroundColor(Palette.subGray)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatColumn: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10.5)).foregroundColor(Palette.subGray)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(Palette.navy)
        }
    }
}

struct SensorBarRow: View {
    let label: String
    let key: String
    let value: Double
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 11, weight: .medium)).foregroundColor(Palette.navy)
                Text(key).font(.system(size: 9)).foregroundColor(Palette.faintGray)
            }
            .frame(width: 90, alignment: .leading)
            MeterBar(fraction: min(value / 100, 1), color: tempColor(value))
            Text(String(format: "%.0f°C", value))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(Palette.navy)
                .frame(width: 44, alignment: .trailing)
        }
    }
}

struct TopProcessRow: View {
    let name: String
    let first: String
    let second: String
    let frac: Double
    let color: Color
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "app")
                .font(.system(size: 13))
                .foregroundColor(Palette.subGray)
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Palette.navy)
                .lineLimit(1)
            Spacer()
            Text(first).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundColor(Palette.navy)
            Text(second).font(.system(size: 11)).monospacedDigit().foregroundColor(Palette.subGray)
                .frame(width: 64, alignment: .trailing)
            MeterBar(fraction: frac, color: color)
                .frame(width: 34)
        }
    }
}

func uptimeText() -> String {
    let t = ProcessInfo.processInfo.systemUptime
    let d = Int(t) / 86400
    let h = Int(t) % 86400 / 3600
    return d > 0 ? String(format: "%d 天 %d 小时", d, h) : String(format: "%d 小时 %d 分", h, Int(t) % 3600 / 60)
}

struct HotZoneTile: View {
    let label: String
    let key: String
    let value: Double?
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(color)
                .frame(width: 10, height: 34)
                .opacity(value != nil ? 1 : 0.25)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 11, weight: .medium)).foregroundColor(Palette.navy.opacity(0.72))
                Text(value.map { String(format: "%.0f °C", $0) } ?? "—")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Palette.navy)
                Text(key).font(.system(size: 9.5)).foregroundColor(Palette.navy.opacity(0.55))
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.tileBg))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

// MARK: - 各模块详情页

extension RootView {

    // 处理器详情
    var cpuDetail: some View {
        let status: (Color, String) = p.cpuTotal < 60 ? (Palette.mem, L("Load normal")) :
            p.cpuTotal < 85 ? (Palette.power, L("Elevated load")) : (Palette.tempRed, L("Busy"))
        return VStack(spacing: 10) {
            ModuleCard(title: DetailPage.cpu.title, icon: "cpu", color: Palette.cpu) {
                VStack(alignment: .leading, spacing: 10) {
                    StatusHeadline(color: status.0, text: status.1,
                                   sub: p.topCPU.first.map { String(format: "%@ 占 %.0f%%，是占用最多的一项", $0.name, $0.cpu) } ?? L("All processes are light"))
                    HStack(spacing: 14) {
                        GaugeRing(progress: p.cpuTotal / 100, color: Palette.cpu, icon: "cpu", size: 62)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(String(format: "%.0f", p.cpuTotal))
                                    .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                                    .foregroundColor(Palette.navy)
                                Text("%").font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.subGray)
                            }
                            Text(L("usage")).font(.system(size: 10)).foregroundColor(Palette.subGray)
                        }
                        Spacer()
                        StatColumn(label: L("User"), value: String(format: "%.0f%%", p.cpuUser))
                        StatColumn(label: L("System"), value: String(format: "%.0f%%", p.cpuSystem))
                        StatColumn(label: L("Temp"), value: p.temps.first(where: { $0.label == "CPU" }).map { String(format: "%.0f°C", $0.value) } ?? "—")
                    }
                    if !p.loadavg.isEmpty {
                        HStack(spacing: 6) {
                            Text(L("Average load")).font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                            Text(p.loadavg.map { String(format: "%.2f", $0) }.joined(separator: " · "))
                                .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundColor(Palette.navy)
                            Spacer()
                        }
                    }
                }
            }
            ModuleCard(title: L("Cores"), icon: "dial.min", color: Palette.cpu) {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                        ForEach(Array(p.cpuCores.enumerated()), id: \.offset) { i, v in
                            VStack(spacing: 4) {
                                GaugeRing(progress: v / 100, color: Palette.cpu, icon: "", size: 36)
                                Text(String(i)).font(.system(size: 9)).foregroundColor(Palette.faintGray)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Text(String(format: L("%d cores"), p.cpuCores.count))
                            .font(.system(size: 11, weight: .semibold)).foregroundColor(Palette.navy)
                        Spacer()
                        Text(L("Uptime") + " " + uptimeText())
                            .font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                    }
                }
            }
            ModuleCard(title: L("CPU · Live"), icon: "waveform", color: Palette.cpu) {
                VStack(spacing: 8) {
                    Sparkline(values: p.cpuHistory, color: Palette.cpu).frame(height: 60)
                    HStack(spacing: 6) {
                        Pill(text: L("Live"), color: Palette.cpu)
                        Spacer()
                        if let peak = p.cpuHistory.max() {
                            Pill(text: String(format: "%@ %.0f%%", L("Peak"), peak), color: Palette.subGray)
                        }
                        Pill(text: String(format: "%@ %.0f%%", L("Average"), p.cpuHistory.isEmpty ? 0 : p.cpuHistory.reduce(0, +) / Double(p.cpuHistory.count)), color: Palette.subGray)
                    }
                }
            }
            if !p.topCPU.isEmpty {
                ModuleCard(title: L("Top usage"), icon: "list.bullet", color: Palette.subGray) {
                    VStack(spacing: 8) {
                        ForEach(p.topCPU) { pr in
                            TopProcessRow(name: pr.name,
                                          first: String(format: "%.1f%%", pr.cpu),
                                          second: Fmt.bytes(UInt64(pr.memMB * 1_048_576)),
                                          frac: min(pr.cpu / 100, 1), color: Palette.cpu)
                        }
                    }
                }
            }
        }
    }

    // 内存详情
    var memoryDetail: some View {
        let frac = p.memTotal > 0 ? Double(p.memUsed) / Double(p.memTotal) : 0
        let status: (Color, String) = p.memPressureLevel >= 3 ? (Palette.tempRed, L("Memory tight")) :
            p.memPressureLevel == 2 ? (Palette.power, L("Nearly full")) : (Palette.mem, L("Memory normal"))
        return VStack(spacing: 10) {
            ModuleCard(title: DetailPage.memory.title, icon: "memorychip", color: Palette.mem) {
                VStack(alignment: .leading, spacing: 10) {
                    StatusHeadline(color: status.0, text: status.1,
                                   sub: p.memPressureLevel >= 2 ? L("System is swapping frequently") : L("All processes are light"))
                    HStack(spacing: 14) {
                        GaugeRing(progress: frac, color: Palette.mem, icon: "", size: 62)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(String(format: "%.0f", frac * 100))
                                    .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                                    .foregroundColor(Palette.navy)
                                Text("%").font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.subGray)
                            }
                            Text(L("usage")).font(.system(size: 10)).foregroundColor(Palette.subGray)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(L("Used")).font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(Fmt.bytes(p.memUsed))
                                    .font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
                                    .foregroundColor(Palette.navy)
                                Text("/ " + Fmt.bytes(p.memTotal)).font(.system(size: 10)).foregroundColor(Palette.subGray)
                            }
                        }
                    }
                }
            }
            ModuleCard(title: L("Composition"), icon: "chart.bar.horizontal", color: Palette.mem) {
                VStack(alignment: .leading, spacing: 10) {
                    GeometryReader { geo in
                        let total = Swift.max(p.memApp + p.memWired + p.memCompressed + p.memCached + p.memFree, 1)
                        HStack(spacing: 2) {
                            Rectangle().fill(Palette.cpu).frame(width: geo.size.width * CGFloat(Double(p.memApp) / Double(total)))
                            Rectangle().fill(Palette.net).frame(width: geo.size.width * CGFloat(Double(p.memWired) / Double(total)))
                            Rectangle().fill(Palette.power).frame(width: geo.size.width * CGFloat(Double(p.memCompressed) / Double(total)))
                            Rectangle().fill(Palette.mem.opacity(0.5)).frame(width: geo.size.width * CGFloat(Double(p.memCached) / Double(total)))
                            Rectangle().fill(Palette.track).frame(width: geo.size.width * CGFloat(Double(p.memFree) / Double(total)))
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 8)
                    VStack(spacing: 5) {
                        compositionRow(color: Palette.cpu, label: L("App memory"), bytes: p.memApp)
                        compositionRow(color: Palette.net, label: L("Wired"), bytes: p.memWired)
                        compositionRow(color: Palette.power, label: L("Compressed"), bytes: p.memCompressed)
                        compositionRow(color: Palette.mem.opacity(0.5), label: L("Cached files"), bytes: p.memCached)
                        compositionRow(color: Palette.subGray, label: L("Available"), bytes: p.memFree)
                    }
                }
            }
            ModuleCard(title: L("Swap"), icon: "arrow.triangle.swap", color: Palette.power) {
                VStack(spacing: 8) {
                    HStack {
                        StatColumn(label: L("Page ins"), value: Fmt.rate(p.pageinRate))
                        StatColumn(label: L("Page outs"), value: Fmt.rate(p.pageoutRate))
                        Spacer()
                    }
                    HStack {
                        Text(L("Swap")).font(.system(size: 11)).foregroundColor(Palette.subGray)
                        Spacer()
                        Text(Fmt.bytes(p.swapUsed) + " / " + Fmt.bytes(p.swapTotal))
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundColor(Palette.navy)
                    }
                    MeterBar(fraction: p.swapTotal > 0 ? Double(p.swapUsed) / Double(p.swapTotal) : 0, color: Palette.power)
                }
            }
            // 内存清理优化（通过 root 辅助工具执行 purge）
            ModuleCard(title: L("Memory Cleaner"), icon: "wand.and.rays", color: Palette.net) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button(action: { monitor.purgeMemory() }) {
                            Label(L("Clean memory"), systemImage: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Capsule().fill(monitor.helperInstalled ? Palette.net : Palette.faintGray))
                        }
                        .buttonStyle(.plain)
                        .disabled(monitor.purging || monitor.helperInstalling)
                        // 安装辅助工具（同一 helper 兼管风扇调速与 purge；点击先弹确认提示）
                        Button(action: {
                            helperInstallPurgeAfter = true
                            showHelperInstallPrompt = true
                        }) {
                            Label(L("Install fan helper"),
                                  systemImage: monitor.helperInstalling ? "arrow.triangle.2.circlepath" : "arrow.down.circle")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(monitor.helperInstalled ? Palette.net : .white)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().strokeBorder(Palette.net, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(monitor.helperInstalling)
                        Spacer()
                    }
                    if monitor.helperInstallResult != nil || monitor.purgeResult != nil {
                        Text(monitor.purgeResult ?? monitor.helperInstallResult ?? "")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(monitor.purgeResult?.hasPrefix(L("Purge completed")) == true ? Palette.mem : Palette.subGray)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L("Releases file caches and idle memory pages via the privileged helper. Reclaims memory for the active apps."))
                            .font(.system(size: 9.5))
                            .foregroundColor(Palette.faintGray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !p.topMem.isEmpty {
                ModuleCard(title: L("Top usage"), icon: "list.bullet", color: Palette.subGray) {
                    VStack(spacing: 8) {
                        ForEach(p.topMem) { pr in
                            TopProcessRow(name: pr.name,
                                          first: Fmt.bytes(UInt64(pr.memMB * 1_048_576)),
                                          second: String(format: "%.1f%%", pr.cpu),
                                          frac: min(pr.memMB / Swift.max(Double(p.topMem.first?.memMB ?? 1), 1), 1), color: Palette.mem)
                        }
                    }
                }
            }
        }
    }

    private func compositionRow(color: Color, label: String, bytes: UInt64) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 11)).foregroundColor(Palette.subGray)
            Spacer()
            Text(Fmt.bytes(bytes)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundColor(Palette.navy)
        }
    }

    // 温度详情
    var tempsDetail: some View {
        let maxTemp = p.temps.map { $0.value }.max() ?? 0
        let status: (Color, String) = maxTemp < 75 ? (Palette.mem, L("Temperature normal")) :
            maxTemp < 85 ? (Palette.power, L("Slightly high")) : (Palette.tempRed, L("Overheating"))
        let cpuTemp = p.temps.filter { $0.label == "CPU" || $0.label == "CPU Core" }.map { ($0.value, $0.key) }.max(by: { $0.0 < $1.0 })
        let gpuTemp = p.temps.filter { $0.label == "GPU" }.map { ($0.value, $0.key) }.max(by: { $0.0 < $1.0 })
        let memTemp = p.temps.filter { $0.label == "Memory" }.map { ($0.value, $0.key) }.max(by: { $0.0 < $1.0 })
        let batTemp = p.temps.filter { $0.label == "Battery" }.map { ($0.value, $0.key) }.max(by: { $0.0 < $1.0 })
        return VStack(spacing: 10) {
            ModuleCard(title: DetailPage.temps.title, icon: "flame", color: Palette.tempRed) {
                VStack(alignment: .leading, spacing: 8) {
                    StatusHeadline(color: status.0, text: status.1, sub: String(format: L("%d sensors detected"), p.temps.count))
                }
            }
            ModuleCard(title: L("Hot Zones"), icon: "thermometer.medium", color: Palette.tempRed) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    HotZoneTile(label: L("Processor"), key: cpuTemp?.1 ?? "—", value: cpuTemp?.0, color: Palette.tempRed)
                    HotZoneTile(label: "GPU", key: gpuTemp?.1 ?? "—", value: gpuTemp?.0, color: Palette.purple)
                    HotZoneTile(label: L("Memory"), key: memTemp?.1 ?? "—", value: memTemp?.0, color: Palette.mem)
                    HotZoneTile(label: L("Battery"), key: batTemp?.1 ?? "—", value: batTemp?.0, color: Palette.mem)
                }
            }
            ModuleCard(title: L("All sensors"), icon: "sensor.tag.radiowaves.forward", color: Palette.subGray) {
                // 159 个传感器用 LazyVStack 按需创建视图，避免每次刷新一次性重建全部行
                LazyVStack(spacing: 9) {
                    ForEach(p.temps) { s in
                        SensorBarRow(label: s.label, key: s.key, value: s.value)
                    }
                }
            }
        }
    }

    // 风扇详情
    var fansDetail: some View {
        VStack(spacing: 10) {
            ModuleCard(title: DetailPage.fans.title, icon: "fanblades", color: Palette.cyan) {
                VStack(spacing: 10) {
                    if monitor.fanCapability {
                        ForEach(Array(p.fans.enumerated()), id: \.element.id) { index, f in
                            FanControlRow(fan: f, monitor: monitor) { rpm in
                                monitor.setFanTarget(index: index, rpm: rpm)
                            } onAuto: {
                                monitor.restoreFanAuto(index: index)
                            }
                        }
                    } else {
                        ForEach(p.fans) { f in
                            VStack(spacing: 5) {
                                HStack {
                                    Text(f.name).font(.system(size: 12)).foregroundColor(Palette.navy)
                                    Spacer()
                                    Text(String(format: "%.0f RPM", f.rpm))
                                        .font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
                                        .foregroundColor(Palette.navy)
                                }
                                MeterBar(fraction: (f.rpm - f.min) / Swift.max(f.max - f.min, 1), color: Palette.cyan)
                            }
                        }
                        Text(L("Fan control is locked by your Mac's firmware (common on 2016+ Touch Bar models). Speeds are managed automatically by macOS."))
                            .font(.system(size: 10)).foregroundColor(Palette.subGray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // 网络详情
    var networkDetail: some View {
        let total = p.netDown + p.netUp
        let status: (Color, String) = total > 1_048_576 ? (Palette.cpu, L("High speed")) :
            total > 102_400 ? (Palette.net, L("Active")) : (Palette.mem, L("Idle"))
        return VStack(spacing: 10) {
            ModuleCard(title: DetailPage.network.title, icon: "globe", color: Palette.net) {
                VStack(alignment: .leading, spacing: 10) {
                    StatusHeadline(color: status.0, text: status.1,
                                   sub: String(format: "↓%@ ↑%@", Fmt.rate(p.netDown), Fmt.rate(p.netUp)))
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 1) {
                            Label(L("Down"), systemImage: "arrow.down").font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                            Text(Fmt.rate(p.netDown)).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit().foregroundColor(Palette.cpu)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Label(L("Up"), systemImage: "arrow.up").font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                            Text(Fmt.rate(p.netUp)).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit().foregroundColor(Palette.net)
                        }
                        Spacer()
                    }
                    HStack(spacing: 14) {
                        StatColumn(label: L("Peak Down"), value: Fmt.rate(p.netPeakDown))
                        StatColumn(label: L("Peak Up"), value: Fmt.rate(p.netPeakUp))
                        Spacer()
                    }
                    ZStack {
                        Sparkline(values: p.downHistory, color: Palette.cpu).frame(height: 44)
                        Sparkline(values: p.upHistory, color: Palette.net).frame(height: 44).opacity(0.8)
                    }
                    HStack(spacing: 6) {
                        Pill(text: L("Live"), color: Palette.net)
                        Spacer()
                        Pill(text: String(format: "%@ ↓%@", L("Cumulative"), Fmt.bytes(p.netSessionDown)), color: Palette.subGray)
                        Pill(text: String(format: "%@ ↑%@", L("Cumulative"), Fmt.bytes(p.netSessionUp)), color: Palette.subGray)
                    }
                }
            }
            if !p.interfaces.isEmpty {
                ModuleCard(title: L("Interfaces"), icon: "cable.connector", color: Palette.subGray) {
                    VStack(spacing: 8) {
                        ForEach(p.interfaces) { it in
                            HStack {
                                Text(it.name).font(.system(size: 12, weight: .medium)).foregroundColor(Palette.navy)
                                Spacer()
                                Text(String(format: "⬇%@ ⬆%@", Fmt.rateShort(it.down), Fmt.rateShort(it.up)))
                                    .font(.system(size: 11)).monospacedDigit().foregroundColor(Palette.subGray)
                            }
                        }
                    }
                }
            }
        }
    }

    // 磁盘详情
    var diskDetail: some View {
        let total = p.diskRead + p.diskWrite
        let status: (Color, String) = total > 52_428_800 ? (Palette.power, L("Busy")) :
            total > 1_048_576 ? (Palette.net, L("Active")) : (Palette.mem, L("Idle"))
        return VStack(spacing: 10) {
            ModuleCard(title: DetailPage.disk.title, icon: "internaldrive", color: Palette.navy) {
                VStack(alignment: .leading, spacing: 10) {
                    StatusHeadline(color: status.0, text: status.1,
                                   sub: String(format: "R:%@ W:%@", Fmt.rate(p.diskRead), Fmt.rate(p.diskWrite)))
                    HStack(spacing: 16) {
                        StatColumn(label: L("Read"), value: Fmt.rate(p.diskRead))
                        StatColumn(label: L("Write"), value: Fmt.rate(p.diskWrite))
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        MeterBar(fraction: min(p.diskRead / 104_857_600, 1), color: Palette.mem)
                        MeterBar(fraction: min(p.diskWrite / 104_857_600, 1), color: Palette.power)
                    }
                }
            }
        }
    }

    // 电源详情：功耗拆分瓦片 + 电池与供电（截图 02/06 版式）
    var powerDetail: some View {
        let pw = p.power
        let hasBattery = pw?.hasBattery == true || p.battery != nil
        return VStack(spacing: 10) {
            // 功耗拆分瓦片
            ModuleCard(title: L("Power Breakdown"), icon: "bolt.fill", color: Palette.power) {
                // 无数据（nil）的瓦片直接不显示，避免一排 "—"
                let tiles: [(Color, String, Double?)] = [
                    (Palette.cpu, L("Chip Power"), pw?.chipWatts),
                    (Palette.power, L("System Power"), pw?.smcSystemWatts ?? pw?.systemWatts),
                    (Palette.net, L("Adapter power"), (pw?.adapterWatts != nil && pw?.onAC == true) ? pw?.adapterWatts : nil),
                ]
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(tiles, id: \.1) { t in
                        if t.2 != nil {
                            powerTile(color: t.0, label: t.1, value: t.2)
                        }
                    }
                }
            }
            // 实时电压电流
            if pw != nil {
                ModuleCard(title: L("Live Voltage & Current"), icon: "waveform.path.ecg", color: Palette.net) {
                    VStack(spacing: 8) {
                        if let bv = pw?.batteryVolts, pw?.hasBattery == true {
                            kvRow(label: L("Battery voltage"), value: String(format: "%.3f V", bv))
                        }
                        if let ba = pw?.batteryAmps, pw?.hasBattery == true {
                            kvRow(label: L("Battery current"),
                                  value: abs(ba) < 0.1
                                    ? String(format: "%.0f mA (%@)", abs(ba) * 1000, ba >= 0 ? L("charging") : L("discharging"))
                                    : String(format: "%.2f A (%@)", abs(ba), ba >= 0 ? L("charging") : L("discharging")))
                        }
                        if let av = pw?.adapterVolts, pw?.onAC == true {
                            kvRow(label: L("Adapter voltage (rated)"), value: String(format: "%.2f V", av))
                        }
                        if let aa = pw?.adapterAmps, pw?.onAC == true {
                            kvRow(label: L("Adapter current (rated)"), value: String(format: "%.2f A", aa))
                        }
                        if hasBattery || pw?.onAC == true {
                            Text(L("Battery V/I update live — values are tiny on a full battery; adapter V/I are the rated specs"))
                                .font(.system(size: 10)).foregroundColor(Palette.subGray)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(L("Desktop models have no battery voltage/current; system power is reported above."))
                                .font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            // 电池与供电（有电池的机型）
            if hasBattery {
                batterySupplyCard
            }
        }
    }

    private func kvRow(label: String, value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundColor(Palette.subGray)
            Spacer()
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundColor(Palette.navy)
        }
    }

    private func powerTile(color: Color, label: String, value: Double?) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11, weight: .medium)).foregroundColor(Palette.navy.opacity(0.72))
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.tileBg))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
        .overlay(alignment: .trailing) {
            Text(value.map { String(format: "%.1f W", $0) } ?? "—")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(Palette.navy)
                .padding(.trailing, 10)
        }
        .frame(height: 52)
    }

    // 电池与供电：AC → System → 电池 流向 + 健康圆环 + 容量条
    private var batterySupplyCard: some View {
        let b = p.battery
        let pw = p.power
        let flowIn = pw?.adapterWatts ?? pw?.systemWatts
        let flowBattery = pw?.systemWatts ?? 0
        return ModuleCard(title: L("Battery & Power"), icon: "battery.100", color: Palette.mem) {
            VStack(alignment: .leading, spacing: 10) {
                // 功率流向：AC → System → 电池
                HStack(spacing: 8) {
                    flowChip(label: "AC", watts: pw?.onAC == true ? (flowIn ?? 0) : 0, color: Palette.mem)
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundColor(Palette.mem)
                    flowChip(label: "System", watts: flowIn ?? 0, color: Palette.cpu)
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundColor(Palette.cpu)
                    flowChip(label: L("Battery"), watts: flowBattery, color: Palette.power)
                }
                // 健康四联圆环
                HStack(spacing: 10) {
                    miniRing(progress: Double(b?.percent ?? 0) / 100, icon: "battery.100", color: Palette.mem, label: L("Battery"), value: "\(b?.percent ?? 0)%")
                    miniRing(progress: (b?.health ?? 0) / 100, icon: "heart.fill", color: Palette.mem, label: L("Max capacity"), value: (b?.health ?? 0).map { String(format: "%.0f%%", $0) } ?? "—")
                    miniRing(progress: min((b?.tempC ?? 0) / 60, 1), icon: "thermometer.medium", color: Palette.power, label: L("Temp"), value: (b?.tempC ?? 0).map { String(format: "%.0f °C", $0) } ?? "—")
                    miniRing(progress: min(Double(b?.cycles ?? 0) / 1000, 1), icon: "arrow.triangle.2.circlepath", color: Palette.net, label: L("Cycles"), value: b?.cycles.map { "\($0)" } ?? "—")
                }
                // 容量条
                if let mx = b?.maxMah, let d = b?.designMah, d > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L("Capacity")).font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                            Spacer()
                            Text(String(format: "%d%%", Int(Double(mx) / Double(d) * 100)))
                                .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundColor(Palette.navy)
                        }
                        MeterBar(fraction: Double(mx) / Double(d), color: Palette.mem)
                        HStack {
                            Text("max \(mx) mAh").font(.system(size: 9)).foregroundColor(Palette.faintGray)
                            Spacer()
                            Text("design \(d) mAh").font(.system(size: 9)).foregroundColor(Palette.faintGray)
                        }
                    }
                }
                Text(L("Max capacity comes from macOS reporting; raw capacity may differ. Battery status: normal"))
                    .font(.system(size: 9)).foregroundColor(Palette.faintGray)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func flowChip(label: String, watts: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 10)).foregroundColor(Palette.subGray)
            Text(String(format: "%.2f W", watts))
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(Palette.navy)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.12)))
    }

    private func miniRing(progress: Double, icon: String, color: Color, label: String, value: String) -> some View {
        VStack(spacing: 4) {
            GaugeRing(progress: min(max(progress, 0), 1), color: color, icon: icon, size: 38)
            VStack(spacing: 0) {
                Text(label).font(.system(size: 9.5)).foregroundColor(Palette.subGray)
                Text(value).font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit().foregroundColor(Palette.navy)
            }
        }
        .frame(maxWidth: .infinity)
    }

}
