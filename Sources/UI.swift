import SwiftUI

// MARK: - 配色（复刻 MacMonitor 设计语言，跟随系统深浅色自动切换）

enum Palette {
    /// 深浅色动态颜色：随系统外观实时切换
    private static func dyn(_ light: Color, _ dark: Color) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
        })
    }

    // 主文字（浅色=藏青，深色=近白）
    static let navy = dyn(Color(red: 0.08, green: 0.15, blue: 0.23),
                          Color(red: 0.92, green: 0.94, blue: 0.97))
    // 次要文字
    static let subGray = dyn(Color(red: 0.47, green: 0.53, blue: 0.59), Color(white: 0.62))
    // 弱化文字
    static let faintGray = dyn(Color(red: 0.62, green: 0.67, blue: 0.71), Color(white: 0.45))
    // 卡片背景
    static let cardBg = dyn(Color.white.opacity(0.93), Color(white: 0.13).opacity(0.92))
    // 温度瓦片背景
    static let tileBg = dyn(Color(white: 1.0).opacity(0.75), Color(white: 0.22).opacity(0.55))
    // 头部状态胶囊背景
    static let capsuleBg = dyn(Color(white: 1.0).opacity(0.9), Color(white: 0.20).opacity(0.9))
    // 描边/分隔线
    static let line = dyn(Color(red: 0.08, green: 0.15, blue: 0.23).opacity(0.05),
                          Color.white.opacity(0.09))
    // 进度条/圆环轨道
    static let track = dyn(Color(red: 0.08, green: 0.15, blue: 0.23).opacity(0.07),
                           Color.white.opacity(0.11))
    // 面板背景渐变（浅色=薄荷白，深色=深蓝夜色）
    static let bgTop = dyn(Color(red: 0.97, green: 0.99, blue: 0.98), Color(red: 0.12, green: 0.15, blue: 0.21))
    static let bgBottom = dyn(Color(red: 0.91, green: 0.96, blue: 0.945), Color(red: 0.07, green: 0.09, blue: 0.14))
    static var background: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // 强调色（深浅色通用）
    static let cpu = Color(red: 0.03, green: 0.52, blue: 0.99)
    static let mem = Color(red: 0.10, green: 0.75, blue: 0.38)
    static let net = Color(red: 0.00, green: 0.66, blue: 0.93)
    static let power = Color(red: 0.96, green: 0.73, blue: 0.07)
    static let cyan = Color(red: 0.00, green: 0.78, blue: 0.87)
    static let tempRed = Color(red: 0.94, green: 0.30, blue: 0.28)
}

// MARK: - 圆环仪表（复刻 MacMonitor 卡片左上的圆环+图标）

struct GaugeRing: View {
    let progress: Double
    let color: Color
    let icon: String
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.track, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0.03), 1)))
                .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: icon)
                .font(.system(size: size * 0.3, weight: .semibold))
                .foregroundColor(color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 胶囊徽章（复刻 MacMonitor 的彩色 pill）

struct Pill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .monospacedDigit()
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.13)))
    }
}

// MARK: - 模块卡片容器（白色圆角 + 彩色小图标标题，复刻 "Temperature Overview" 卡样式）

struct ModuleCard<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    var onOpen: (() -> Void)? = nil
    /// 卡片内容含滑杆/开关等交互控件时置 true：不整卡包装按钮，避免手势冲突
    var contentInteractive: Bool = false
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        let card = VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Palette.navy)
                Spacer()
                if onOpen != nil {
                    // 整卡可点：箭头只作视觉指示（加大加亮）
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(hovering ? color : Palette.subGray)
                }
            }
            content
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(hovering && onOpen != nil ? color.opacity(0.45) : Palette.line, lineWidth: 1))
        .shadow(color: hovering && onOpen != nil ? color.opacity(0.18) : Palette.line, radius: hovering && onOpen != nil ? 10 : 6, y: 2)
        .onHover { hovering = $0 }

        if let onOpen = onOpen, !contentInteractive {
            Button(action: onOpen) { card }
                .buttonStyle(PressScaleStyle())
        } else {
            card
        }
    }
}

// MARK: - 竖条温度瓦片（复刻 Thermals 页的小卡：左侧彩色竖条 + 大数字 + 键名）

struct ThermalTile: View {
    let reading: SensorReading

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(
                    LinearGradient(colors: [tempColor(reading.value), tempColor(reading.value).opacity(0.55)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(reading.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Palette.subGray)
                Text(String(format: "%.0f °C", reading.value))
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Palette.navy)
                Text(reading.key)
                    .font(.system(size: 9))
                    .foregroundColor(Palette.faintGray)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.tileBg))
    }
}

// MARK: - 详情页定义

enum DetailPage: String {
    case cpu, memory, temps, fans, network, disk, power

    var title: String {
        switch self {
        case .cpu: return L("Processor")
        case .memory: return L("Memory")
        case .temps: return L("Temperature")
        case .fans: return L("Fans")
        case .network: return L("Network")
        case .disk: return L("Disk")
        case .power: return L("Power")
        }
    }
}

// MARK: - 主控制台

struct RootView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var settings = SettingsStore.shared
    var onQuit: () -> Void = { NSApp.terminate(nil) }
    @State private var showSettings = false
    @State private var detail: DetailPage?

    var p: PanelState { monitor.panel }

    var body: some View {
        // ZStack 双页共存：返回主页面时滚动位置/设置展开状态原样保留
        ZStack {
            consolePage
                .opacity(detail == nil ? 1 : 0)
                .allowsHitTesting(detail == nil)
            if let d = detail {
                detailPage(d)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.97)),
                        removal: .opacity.combined(with: .scale(scale: 0.98))))
            }
        }
        .padding(12)
        .background(Palette.background) // 跟随系统深浅色自动切换
    }

    // 主控制台页（设置卡在 ScrollView 内部：总高度恒定，窗口不随设置展开变形）
    private var consolePage: some View {
        VStack(spacing: 10) {
            header
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    if showSettings {
                        settingsCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if settings.isEnabled(.overview) { overviewGrid }
                    if settings.isEnabled(.thermals), !p.temps.isEmpty { thermalsCard }
                    if settings.isEnabled(.fans), !p.fans.isEmpty { fansCard }
                    if settings.isEnabled(.network) { networkCard }
                    if settings.isEnabled(.disk) { diskCard }
                    if settings.isEnabled(.power) { powerCard }
                }
                .padding(.horizontal, 2)
            }
            // 底部尾缀
            Text("Made with ❤️ · Power by Healer.卢")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(Palette.faintGray)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 2)
        }
    }

    // 详情页
    private func detailPage(_ d: DetailPage) -> some View {
        VStack(spacing: 10) {
            detailHeader(d)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) { detailContent(d) }
                    .padding(.horizontal, 2)
            }
            // 底部尾缀
            Text("Made with ❤️ · Power by Healer.卢")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(Palette.faintGray)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 2)
        }
    }

    // 详情页顶部：返回 + 模块名 + 芯片徽章
    private func detailHeader(_ d: DetailPage) -> some View {
        HStack(spacing: 9) {
            Button(action: { openDetail(nil) }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Palette.navy)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(.ultraThinMaterial))
                    .overlay(Circle().strokeBorder(Palette.net.opacity(0.7), lineWidth: 1.5))
                    .shadow(color: Palette.navy.opacity(0.08), radius: 4, y: 1)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .help(L("Back") + " (Esc)")
            VStack(alignment: .leading, spacing: 0) {
                Text(d.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Palette.navy)
                Text(monitor.chip.modelID)
                    .font(.system(size: 9.5))
                    .foregroundColor(Palette.subGray)
            }
            Spacer()
            Text(monitor.chip.brand)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Palette.faintGray)
        }
    }

    @ViewBuilder
    private func detailContent(_ d: DetailPage) -> some View {
        switch d {
        case .cpu: cpuDetail
        case .memory: memoryDetail
        case .temps: tempsDetail
        case .fans: fansDetail
        case .network: networkDetail
        case .disk: diskDetail
        case .power: powerDetail
        }
    }

    // 顶部：Logo + 标题 + 状态胶囊 + 设置齿轮
    private var header: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: [Palette.cpu, Palette.net],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 30, height: 30)
                .overlay(Image(systemName: "waveform.path").font(.system(size: 14, weight: .bold)).foregroundColor(.white))
            VStack(alignment: .leading, spacing: 0) {
                Text("MacMeter")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Palette.navy)
                Text(L("Live System Monitoring"))
                    .font(.system(size: 10))
                    .foregroundColor(Palette.subGray)
            }
            Spacer()
            Text(monitor.chip.brand)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Palette.faintGray)
            HStack(spacing: 4) {
                Circle().fill(Palette.mem).frame(width: 6, height: 6)
                Text(L("Normal")).font(.system(size: 10.5, weight: .semibold)).foregroundColor(Palette.navy)
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(.ultraThinMaterial))
            Button(action: { withAnimation(.easeInOut(duration: 0.2)) { showSettings.toggle() } }) {
                Image(systemName: showSettings ? "gearshape.fill" : "gearshape")
                    .font(.system(size: 14))
                    .foregroundColor(showSettings ? Palette.net : Palette.subGray)
            }
            .buttonStyle(.plain)
            Button(action: onQuit) {
                Image(systemName: "power")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Palette.tempRed)
            }
            .buttonStyle(.plain)
            .help(L("Quit MacMeter"))
        }
    }

    // 设置面板：菜单栏内容 + 模块开关 + 刷新频率 + 告警/自启 + 自动清理
    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.net)
                Text(L("Console Settings")).font(.system(size: 13, weight: .bold)).foregroundColor(Palette.navy)
                Spacer()
            }

            togglesSection

            Divider().opacity(0.15)

            alertAndLaunchSection

            Divider().opacity(0.15)

            // 自动清理缓存
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $settings.autoClean) {
                    HStack(spacing: 6) {
                        Image(systemName: "trash").font(.system(size: 11)).foregroundColor(Palette.net)
                        Text(L("Auto clean caches")).font(.system(size: 12)).foregroundColor(Palette.navy)
                    }
                }
                .toggleStyle(.switch)

                Text(L("Scope: cache entries in ~/Library/Caches untouched for 3+ days. Apple system caches are skipped."))
                    .font(.system(size: 9.5))
                    .foregroundColor(Palette.faintGray)
                    .fixedSize(horizontal: false, vertical: true)

                if settings.autoClean {
                    Picker("", selection: $settings.cleanIntervalHours) {
                        Text(L("Every 6 hours")).tag(6)
                        Text(L("Every 12 hours")).tag(12)
                        Text(L("Daily")).tag(24)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                HStack {
                    Button(action: {
                        settings.lastCleanResult = L("Cleaning…")
                        CacheCleaner.shared.cleanNow { freed, count in
                            settings.lastCleanAt = Date()
                            if count > 0 {
                                settings.lastCleanResult = String(format: L("Freed %@ (%d items)"), Fmt.bytes(freed), count)
                            } else {
                                settings.lastCleanResult = L("Nothing to clean")
                            }
                        }
                    }) {
                        Label(L("Clean now"), systemImage: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Palette.net))
                    }
                    .buttonStyle(.plain)
                    if let result = settings.lastCleanResult {
                        Text(result).font(.system(size: 10)).foregroundColor(Palette.faintGray).lineLimit(1)
                    }
                    Spacer()
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Palette.net.opacity(0.25), lineWidth: 1))
        .shadow(color: Palette.line, radius: 6, y: 2)
    }

    // 菜单栏开关 + 模块开关 + 刷新频率（独立子视图，避开 ViewBuilder 10 视图上限）
    private var togglesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Menu bar items"))
                .font(.system(size: 10.5, weight: .semibold)).foregroundColor(Palette.subGray)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(Self.barItemOptions, id: \.id) { opt in
                    Toggle(isOn: Binding(
                        get: { settings.barItems.contains(opt.id) },
                        set: { on in
                            // 允许全部关闭（菜单栏兜底显示 MacMeter 字样）
                            if on { settings.barItems.insert(opt.id) }
                            else { settings.barItems.remove(opt.id) }
                        })) {
                        Text(opt.label).font(.system(size: 11)).foregroundColor(Palette.navy)
                    }
                    .toggleStyle(.switch)
                }
            }

            Text(L("Display modules"))
                .font(.system(size: 10.5, weight: .semibold)).foregroundColor(Palette.subGray)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(MonitorModule.allCases) { m in
                    Toggle(isOn: Binding(
                        get: { settings.isEnabled(m) },
                        set: { on in
                            if on { settings.enabledModules.insert(m.rawValue) }
                            else { settings.enabledModules.remove(m.rawValue) }
                        })) {
                        HStack(spacing: 6) {
                            Image(systemName: m.icon).font(.system(size: 11)).foregroundColor(Palette.net)
                            Text(m.title).font(.system(size: 12)).foregroundColor(Palette.navy)
                        }
                    }
                    .toggleStyle(.switch)
                }
            }

            Text(L("Refresh interval"))
                .font(.system(size: 10.5, weight: .semibold)).foregroundColor(Palette.subGray)
            Picker("", selection: $settings.interval) {
                Text("1s").tag(1.0)
                Text("2s").tag(2.0)
                Text("5s").tag(5.0)
                Text("10s").tag(10.0)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    // 温度告警 + 开机自启（独立属性，降低设置卡类型检查复杂度）
    private var alertAndLaunchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $settings.tempAlertEnabled) {
                HStack(spacing: 6) {
                    Image(systemName: "bell.badge").font(.system(size: 11)).foregroundColor(Palette.tempRed)
                    Text(L("Temperature alert")).font(.system(size: 12)).foregroundColor(Palette.navy)
                }
            }
            .toggleStyle(.switch)
            if settings.tempAlertEnabled {
                thresholdPicker
            }
            Toggle(isOn: $settings.launchAtLogin) {
                HStack(spacing: 6) {
                    Image(systemName: "rocket").font(.system(size: 11)).foregroundColor(Palette.net)
                    Text(L("Launch at login")).font(.system(size: 12)).foregroundColor(Palette.navy)
                }
            }
            .toggleStyle(.switch)
            if settings.launchAtLogin && !Bundle.main.bundleURL.path.hasPrefix("/Applications") {
                Text(L("Move the app to /Applications for reliable auto-start"))
                    .font(.system(size: 9.5)).foregroundColor(Palette.power)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var thresholdPicker: some View {
        Picker("", selection: $settings.tempAlertThreshold) {
            Text("75°C").tag(75)
            Text("80°C").tag(80)
            Text("85°C").tag(85)
            Text("90°C").tag(90)
            Text("95°C").tag(95)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    static let barItemOptions: [(id: String, label: String)] = [
        ("cpu", "CPU"), ("mem", "MEM"), ("temp", "°C"), ("fan", "RPM"),
        ("net", "↓↑"), ("disk", "R/W"), ("bat", "BAT"), ("pwr", "⚡W"), ("chip", "M4"),
    ]

    // 总览：2×2 圆环仪表卡（CPU / 内存 / 网络 / 电源）
    private var overviewGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            overviewButton(.cpu) { overviewTile(label: "CPU", color: Palette.cpu, icon: "cpu",
                         progress: p.cpuTotal / 100,
                         big: String(format: "%.0f%%", p.cpuTotal),
                         sub: cpuSub,
                         bottom: AnyView(Sparkline(values: p.cpuHistory, color: Palette.cpu).frame(height: 22))) }
            overviewButton(.memory) { overviewTile(label: L("Memory"), color: Palette.mem, icon: "memorychip",
                         progress: memFrac,
                         big: Fmt.bytes(p.memUsed),
                         sub: p.memTotal > 0 ? Fmt.bytes(p.memTotal) : "",
                         bottom: AnyView(VStack(spacing: 5) {
                             segmentedMemoryBar
                             HStack { Spacer(); Pill(text: String(format: "%.0f%%", memFrac * 100), color: Palette.mem) }
                         }.frame(height: 22))) }
            overviewButton(.network) { overviewTile(label: L("Network"), color: Palette.net, icon: "arrow.up.arrow.down",
                         progress: min((p.netDown + p.netUp) / 10_485_760, 1),
                         big: Fmt.rate(p.netDown + p.netUp),
                         sub: String(format: "↓%@ ↑%@", Fmt.rate(p.netDown), Fmt.rate(p.netUp)),
                         bottom: AnyView(HStack { Pill(text: netQuality, color: netQualityColor); Spacer()                     }.frame(height: 22)))
            }
            overviewButton(.power) { overviewTile(label: L("Power"), color: Palette.power, icon: "bolt",
                         progress: powerProgress,
                         big: powerBigText,
                         sub: powerSubText,
                         bottom: AnyView(HStack {
                             if systemWatts != nil {
                                 Pill(text: L("System Power"), color: Palette.power)
                             } else if let b = p.battery {
                                 Pill(text: b.charging ? L("Charging") : b.acPowered ? L("AC Power") : L("On battery"), color: b.charging ? Palette.mem : Palette.power)
                             }
                             Spacer()
                         }.frame(height: 22))) }
        }
    }

    private func openDetail(_ page: DetailPage?) {
        withAnimation(.easeInOut(duration: 0.15)) { detail = page }
        monitor.activeDetail = page?.rawValue
        monitor.processDetailActive = (page == .cpu || page == .memory)
    }

    private func overviewButton(_ page: DetailPage, @ViewBuilder content: () -> some View) -> some View {
        Button(action: { openDetail(page) }) { content() }
            .buttonStyle(PressScaleStyle())
    }

    private func overviewTile(label: String, color: Color, icon: String,
                              progress: Double, big: String, sub: String,
                              bottom: AnyView) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                GaugeRing(progress: progress, color: color, icon: icon)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 11)).foregroundColor(Palette.subGray)
                    Text(big)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(Palette.navy)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
            }
            Text(sub)
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundColor(Palette.faintGray)
                .lineLimit(1)
            bottom
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Palette.line, lineWidth: 1))
        .shadow(color: Palette.line, radius: 5, y: 2)
    }

    private var cpuSub: String {
        var parts: [String] = []
        if let t = p.temps.first(where: { $0.label == "CPU" })?.value ?? p.temps.first(where: { $0.label == "CPU Core" })?.value {
            parts.append(String(format: "%.0f °C", t))
        }
        if !p.cpuCores.isEmpty { parts.append(String(format: "%d %@ × %d", p.cpuCores.count, L("Cores"), p.cpuCores.count)) }
        return parts.joined(separator: " · ")
    }

    private var memFrac: Double {
        p.memTotal > 0 ? Double(p.memUsed) / Double(p.memTotal) : 0
    }

    private var segmentedMemoryBar: some View {
        GeometryReader { geo in
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 2).fill(Palette.mem.opacity(0.85))
                    .frame(width: geo.size.width * CGFloat(memFrac))
                RoundedRectangle(cornerRadius: 2).fill(Palette.track)
            }
            .clipShape(Capsule())
        }
    }

    private var netQuality: String {
        let total = p.netDown + p.netUp
        if total > 1_048_576 { return L("Excellent") }
        if total > 102_400 { return L("Good") }
        return L("Idle")
    }
    private var netQualityColor: Color {
        let total = p.netDown + p.netUp
        if total > 1_048_576 { return Palette.mem }
        if total > 102_400 { return Palette.net }
        return Palette.subGray
    }

    var batteryProgress: Double {
        p.battery.map { Double($0.percent) / 100 } ?? 0.6
    }
    var batteryText: String {
        p.battery.map { "\($0.percent)%" } ?? "—"
    }
    private var batterySub: String {
        guard let b = p.battery else { return L("No battery") }
        if b.charging { return L("Charging") }
        if let m = b.timeToEmptyMinutes { return String(format: "%dh %02dm", m / 60, m % 60) }
        return b.acPowered ? L("AC Power") : L("On battery")
    }

    // 总览电源卡：无电池机型（Mac mini / Studio / Mac Pro）优先显示系统功耗，
    // 避免显示「— / No battery」让人误以为功率采集失败。
    private var systemWatts: Double? {
        p.power?.smcSystemWatts ?? p.power?.systemWatts
    }
    private var powerBigText: String {
        if let w = systemWatts { return String(format: "%.1f W", w) }
        return batteryText
    }
    private var powerSubText: String {
        if systemWatts != nil {
            if let b = p.battery { return "\(b.percent)% · \(batterySub)" }
            return "AC Power"
        }
        return batterySub
    }
    private var powerProgress: Double {
        if let w = systemWatts { return min(max(w / 100.0, 0.02), 1) } // 100W 满量程
        return batteryProgress
    }

    // 温度：Thermals 页复刻
    private var thermalsCard: some View {
        ModuleCard(title: L("Temperature Overview"), icon: "thermometer.medium", color: Palette.tempRed, onOpen: { openDetail(.temps) }) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(p.temps.prefix(8)) { t in ThermalTile(reading: t) }
            }
            if p.temps.count > 8 {
                Text(String(format: L("%d more sensors"), p.temps.count - 8))
                    .font(.system(size: 10)).foregroundColor(Palette.faintGray)
            }
        }
    }

    // 风扇：Fans & Cooling 复刻（min / target·current / max 胶囊）+ 调速控制
    private var fansCard: some View {
        ModuleCard(title: L("Fans & Cooling"), icon: "fanblades", color: Palette.cyan,
                   onOpen: { openDetail(.fans) }, contentInteractive: monitor.fanCapability) {
            VStack(spacing: 10) {
                if monitor.fanCapability {
                    ForEach(Array(p.fans.enumerated()), id: \.element.id) { index, f in
                        FanControlRow(fan: f, monitor: monitor) { rpm in
                            monitor.setFanTarget(index: index, rpm: rpm)
                        } onAuto: {
                            monitor.restoreFanAuto(index: index)
                        }
                    }
                    // 卡内含滑杆不做整卡点击，用底部整宽按钮进详情
                    Button(action: { openDetail(.fans) }) {
                        HStack {
                            Spacer()
                            Text(L("Open fan details"))
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                            Spacer()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Palette.net)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Palette.net.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                } else {
                    // 只读展示（SMC 写入被锁定的机型）
                    ForEach(p.fans) { f in
                        VStack(spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(f.name).font(.system(size: 12))
                                Spacer()
                                Text(String(format: "%.0f RPM", f.rpm))
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(Palette.navy)
                            }
                            let span = Swift.max(f.max - f.min, 1)
                            MeterBar(fraction: (f.rpm - f.min) / span, color: Palette.cyan)
                            HStack(spacing: 6) {
                                Pill(text: String(format: "%@ %.0f", L("min"), f.min), color: Palette.subGray)
                                Spacer()
                                Pill(text: String(format: "%@ %.0f", L("target"), f.target ?? f.rpm), color: Palette.cyan)
                                Spacer()
                                Pill(text: String(format: "%@ %.0f", L("max"), f.max), color: Palette.subGray)
                            }
                        }
                    }

                    // 安装 / 更新 root 辅助工具（M 系列必须，用户态写入被固件拒绝）
                    // 细节优化：状态驱动文案与配色、安装中禁用防重复授权、失败给手动安装入口
                    Button(action: { monitor.installOrUpdateHelper() }) {
                        HStack(spacing: 6) {
                            Image(systemName: monitor.helperInstalling
                                  ? "arrow.triangle.2.circlepath"
                                  : "fanblades.fill")
                            Text(monitor.helperInstalling
                                 ? "安装中…"
                                 : monitor.helperOutdated
                                    ? "更新风扇辅助工具（M 系列必需）"
                                    : "启用风扇调速")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(monitor.helperInstalling
                                                   ? Palette.faintGray
                                                   : monitor.helperOutdated
                                                      ? Palette.power
                                                      : Palette.cyan))
                    }
                    .buttonStyle(.plain)
                    .disabled(monitor.helperInstalling)
                    .padding(.top, 2)
                    if monitor.helperOutdated && !monitor.helperInstalling {
                        Text("当前安装的是仅支持 Intel 芯片的旧版辅助工具。点击上方按钮并输入一次管理员密码完成升级，升级后 M 系列芯片即可使用风扇调速。")
                            .font(.system(size: 10)).foregroundColor(Palette.tempRed)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let msg = monitor.helperInstallResult {
                        Text(msg)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(msg.contains("已就绪") ? Palette.mem
                                             : (msg.contains("失败") || msg.contains("取消")) ? Palette.tempRed
                                             : Palette.subGray)
                            .fixedSize(horizontal: false, vertical: true)
                        if msg.contains("失败") || msg.contains("取消") {
                            Button(action: { monitor.copyHelperInstallCommand() }) {
                                Label("复制安装命令到终端（手动安装）", systemImage: "doc.on.doc")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(Palette.net)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 1)
                        }
                    } else {
                        Text("安装一个微型 root 辅助工具（与 Macs Fan Control 同原理）解锁风扇调速。只需输入一次管理员密码，永久生效；不联网、不上传任何数据。")
                            .font(.system(size: 9.5))
                            .foregroundColor(Palette.faintGray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }


    // 网络：Live Network Traffic 复刻（圆环 + 速率大字 + Down/Up 子卡 + 双趋势线 + 胶囊行）
    private var networkCard: some View {
        ModuleCard(title: L("Live Network Traffic"), icon: "globe", color: Palette.net, onOpen: { openDetail(.network) }) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    GaugeRing(progress: min((p.netDown + p.netUp) / 10_485_760, 1),
                              color: Palette.net, icon: "arrow.up.arrow.down", size: 52)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("Live Traffic")).font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                        Text(Fmt.rate(p.netDown + p.netUp))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(Palette.navy)
                    }
                    Spacer()
                    Pill(text: netQuality, color: netQualityColor)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                    rateSubCard(label: L("Down"), value: Fmt.rate(p.netDown),
                                frac: min(p.netDown / 10_485_760, 1), color: Palette.cpu)
                    rateSubCard(label: L("Up"), value: Fmt.rate(p.netUp),
                                frac: min(p.netUp / 1_048_576, 1), color: Palette.net)
                }
                ZStack {
                    Sparkline(values: p.downHistory, color: Palette.cpu).frame(height: 30)
                    Sparkline(values: p.upHistory, color: Palette.net).frame(height: 30).opacity(0.85)
                }
                HStack(spacing: 6) {
                    Pill(text: L("Last 60 seconds"), color: Palette.subGray)
                    Spacer()
                    if let peak = p.downHistory.max() {
                        Pill(text: String(format: "↓ %@ %@", L("Peak"), Fmt.rate(peak)), color: Palette.cpu)
                    }
                }
            }
        }
    }

    private func rateSubCard(label: String, value: String, frac: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 5, height: 5)
                Text(label).font(.system(size: 11)).foregroundColor(Palette.subGray)
            }
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(Palette.navy)
            MeterBar(fraction: frac, color: color)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(color.opacity(0.07)))
    }

    // 磁盘
    private var diskCard: some View {
        ModuleCard(title: L("Disk Activity"), icon: "internaldrive", color: Palette.navy, onOpen: { openDetail(.disk) }) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                rateSubCard(label: L("Read"), value: Fmt.rate(p.diskRead),
                            frac: min(p.diskRead / 104_857_600, 1), color: Palette.mem)
                rateSubCard(label: L("Write"), value: Fmt.rate(p.diskWrite),
                            frac: min(p.diskWrite / 104_857_600, 1), color: Palette.power)
            }
        }
    }

    // 电源
    // 电源：电量 + 功耗（系统功耗大字 + 趋势线 + 适配器子卡，复刻截图样式）
    private var powerCard: some View {
        ModuleCard(title: L("Power"), icon: "bolt", color: Palette.power) {
            VStack(spacing: 10) {
                // 状态行：电量 + 接电状态
                HStack(spacing: 10) {
                    GaugeRing(progress: batteryProgress, color: Palette.power, icon: "bolt", size: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("Battery")).font(.system(size: 10.5)).foregroundColor(Palette.subGray)
                        Text(batteryText)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(Palette.navy)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        if let b = p.battery {
                            Pill(text: b.charging ? L("Charging") : b.acPowered ? L("AC Power") : L("On battery"),
                                 color: b.charging ? Palette.mem : Palette.power)
                            if let m = b.timeToEmptyMinutes, !b.charging {
                                Text(String(format: "%dh %02dm", m / 60, m % 60))
                                    .font(.system(size: 10)).monospacedDigit().foregroundColor(Palette.faintGray)
                            }
                        }
                    }
                }
                // 功耗子卡（⚡系统功耗 SMC PSTR 优先 + 芯片功耗 + 趋势线 + 🔌适配器）
                if let pw = p.power {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill").font(.system(size: 11)).foregroundColor(Palette.power)
                            Text(L("System Power")).font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.navy)
                            Spacer()
                            Text((pw.smcSystemWatts ?? pw.systemWatts).map { String(format: "%.1f W", $0) } ?? "—")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(Palette.navy)
                        }
                        Sparkline(values: p.powerHistory, color: Palette.power).frame(height: 28)
                        Divider().opacity(0.15)
                        HStack(spacing: 6) {
                            Image(systemName: "cpu").font(.system(size: 11)).foregroundColor(Palette.cpu)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L("Chip Power")).font(.system(size: 11, weight: .semibold)).foregroundColor(Palette.navy)
                                if pw.onAC {
                                    Text(String(format: "%.1f V · %.2f A", pw.adapterVolts ?? 0, pw.adapterAmps ?? 0))
                                        .font(.system(size: 9.5)).monospacedDigit().foregroundColor(Palette.faintGray)
                                }
                            }
                            Spacer()
                            Text(pw.chipWatts.map { Fmt.watts($0) } ?? (pw.onAC ? (pw.adapterWatts.map { Fmt.watts($0) } ?? "—") : "—"))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(Palette.navy)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.thinMaterial))
                }
            }
        }
    }
}

// MARK: - 按压缩放按钮样式（点击动画）

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 单风扇控制行（滑杆调速 + 自动按钮）

struct FanControlRow: View {
    let fan: FanInfo
    /// 共享 monitor：滑块草稿存于 monitor.fanDrafts，主界面与详情页读写同一份，天然同步
    @ObservedObject var monitor: SystemMonitor
    /// 返回是否写入成功；失败时滑块回弹到当前实际状态
    var onApply: (Double) -> Bool
    var onAuto: () -> Bool
    @State private var dragging = false
    @State private var applyFailed = false

    /// 共享草稿值（按风扇 id 存储），两个 FanControlRow 实例读写同一份
    private func draftValue() -> Double { monitor.fanDrafts[fan.id] ?? fan.min }

    /// 共享草稿的 Binding：SwiftUI 闭包内 monitor 是引用类型，可直接改其 @Published 字典
    private func draftBinding() -> Binding<Double> {
        Binding(get: { monitor.fanDrafts[fan.id] ?? fan.min },
                set: { monitor.fanDrafts[fan.id] = $0 })
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(fan.name).font(.system(size: 11)).foregroundColor(Palette.subGray)
                if fan.forced {
                    Pill(text: L("Manual"), color: Palette.power)
                } else {
                    Pill(text: L("Auto"), color: Palette.mem)
                }
                if applyFailed {
                    Pill(text: L("Write failed"), color: Palette.tempRed)
                }
                Spacer()
                Text(String(format: "%.0f RPM", fan.rpm))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Palette.navy)
            }
            Slider(value: draftBinding(),
                   in: fan.min...max(fan.max, fan.min + 4)) { editing in
                dragging = editing
                if !editing {
                    applyFailed = !onApply(draftValue())
                    if applyFailed { syncDraft() }  // 写入失败立刻回弹，避免滑块与真实转速不一致
                }
            }
            HStack(spacing: 6) {
                Pill(text: String(format: "%@ %.0f", L("min"), fan.min), color: Palette.subGray)
                Spacer()
                // 目标胶囊：手动=滑块目标值（无效目标回落实际转速）；自动=当前实际转速
                Text(fan.forced
                     ? ((fan.target ?? 0) >= fan.min ? String(format: "%.0f RPM", draftValue()) : String(format: "%.0f RPM", fan.rpm))
                     : String(format: "%.0f RPM", fan.rpm))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(fan.forced ? Palette.power : Palette.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(fan.forced ? Palette.power.opacity(0.12) : Palette.cyan.opacity(0.12)))
                Spacer()
                Pill(text: String(format: "%@ %.0f", L("max"), fan.max), color: Palette.subGray)
            }
            Button(action: {
                applyFailed = !onAuto()
                syncDraft()  // 以实际转速为准，不写死 min
            }) {
                Label(L("Restore auto"), systemImage: "arrow.clockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(Palette.mem)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.thinMaterial))
        .onAppear { syncDraft() }
        // macOS 14+ 监听具体数值字段：面板刷新后把草稿同步到真实目标/转速
        .onChange(of: fan.rpm) { _ in syncDraft() }
        .onChange(of: fan.target) { _ in syncDraft() }
        .onChange(of: fan.forced) { _ in syncDraft() }
    }

    /// 草稿同步：主界面与详情页共用 monitor.fanDrafts，两处位置始终一致
    /// - 手动模式：跟随目标转速（无效目标回落实际转速）
    /// - 自动模式：跟随实际转速，不写死 min
    private func syncDraft(_ f: FanInfo? = nil) {
        let cur = f ?? fan
        guard !dragging else { return }   // 拖动中不被数据刷新覆盖
        let lo = cur.min
        let hi = max(cur.max, lo + 4)
        let candidate: Double
        if cur.forced {
            let t = cur.target ?? 0
            candidate = t >= lo ? t : cur.rpm
        } else {
            candidate = cur.rpm
        }
        monitor.fanDrafts[fan.id] = min(max(candidate, lo), hi)
    }
}

// MARK: - 迷你趋势线

struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let maxV = Swift.max(values.max() ?? 1, 0.001)
            let n = values.count
            Path { pth in
                guard n > 1 else { return }
                for (i, v) in values.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(max(n - 1, 1))
                    let y = geo.size.height - (geo.size.height * CGFloat(v / maxV)) * 0.9 - geo.size.height * 0.05
                    if i == 0 { pth.move(to: CGPoint(x: x, y: y)) }
                    else { pth.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - 进度条

struct MeterBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.75), color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: geo.size.width * CGFloat(min(Swift.max(fraction, 0), 1)))
            }
        }
        .frame(height: 5)
    }
}

// MARK: - 温度颜色

func tempColor(_ v: Double) -> Color {
    if v < 50 { return Palette.mem }
    if v < 75 { return Palette.power }
    return Palette.tempRed
}
