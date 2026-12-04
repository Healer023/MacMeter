# MacMeter

![macOS](https://img.shields.io/badge/macOS-12%2B-blue.svg)
![Arch](https://img.shields.io/badge/arch-Apple%20Silicon%20%7C%20Intel%20%7C%20Universal-green.svg)
![Version](https://img.shields.io/badge/version-v2.2.15-orange.svg)
![License](https://img.shields.io/badge/license-Personal%20use-lightgrey.svg)

一个常驻 macOS 菜单栏的系统监控工具：CPU、内存、温度、风扇、网络、磁盘、电源一屏掌握。
界面为玻璃拟态卡片式设计，支持深浅色自动切换与中英双语。

> **v2.2.15（最终版）**：基于 Intel 实机取样（sample）做最后两项性能优化——菜单栏常态下风扇只读转速、跳过目标转速与手动掩码读取（Intel 实测该项占刷新耗时约 3/4），状态栏标题内容不变时跳过重绘；常驻内存与空闲 CPU 进一步下降。此版本为功能与性能的收敛版，之后进入只修 bug 阶段。提供 **Apple Silicon 专用 / Intel 专用 / Universal 通用** 三种安装包。

---

## 界面预览

| 总览 + 温度 | 风扇 + 网络 |
|---|---|
| ![总览与温度](docs/screenshots/01-overview-dark.png) | ![风扇与网络](docs/screenshots/02-fans-network-dark.png) |

| 磁盘 + 电源 | 浅色模式 |
|---|---|
| ![磁盘与电源](docs/screenshots/03-disk-power-dark.png) | ![浅色模式](docs/screenshots/04-overview-light.png) |

> 截图由 MacMeter 真实视图与实时采集数据渲染，测试机：Apple M4 / Mac16,10 / macOS 15.4。完整长图见 [`docs/screenshots/panel-dark-full.png`](docs/screenshots/panel-dark-full.png)。

---

## 下载安装包（三选一）

| 安装包 | 适用机型 | 说明 |
|---|---|---|
| `MacMeter-v2.2.15-apple-silicon.dmg` / `.zip` | M1 / M2 / M3 / M4 | **arm64 专用**，体积最小，无 Rosetta 依赖，M 系列用户推荐 |
| `MacMeter-v2.2.15-intel.dmg` / `.zip` | Intel 芯片 Mac | **x86_64 专用**，不含 arm 代码 |
| `MacMeter-v2.2.15-universal.dmg` / `.zip` | 全部 Mac | 双架构通用，一份文件到处可用 |

安装：把 `MacMeter.app` 拖入「应用程序」后打开。首次打开若提示"无法验证开发者"：系统设置 → 隐私与安全性 → 仍要打开。
可在 [Releases](../../releases) 或随项目交付的 `releases/` 目录获取。

---

## 核心功能

| 模块 | 能力 |
|---|---|
| 菜单栏 | CPU / 内存 / 温度 / 风扇 / 网络 / 磁盘 / 电池 / 功率 / 芯片型号，9 项自由勾选 |
| 总览 | CPU 总占用 + 系统占比 + 每核心占用 + 迷你趋势线；GPU 占用格、内存压力格（v2.2.6） |
| 温度 | 自动探测 SMC 传感器（CPU / GPU / 内存 / 环境 / 无线等），热区概览四联卡（v2.2.6），Intel 与 Apple Silicon 键位均支持 |
| 风扇 | 实时 RPM、min / target / max；老款 Intel Mac 直接调速，Apple Silicon 装一次辅助工具后可调 |
| 网络 | 上下行速率、峰值、按网卡分解、60 秒趋势线（sysctl 路由表手动解析） |
| 磁盘 | IOBlockStorageDriver 读写速率实时刷新 |
| 电源 | 系统功耗（PSTR）、芯片功耗（PCPC / PHPC）、功耗拆分瓦片、电池健康度 / 循环 / 温度 / 容量四联环（v2.2.6） |
| 体验 | 玻璃拟态、深浅色跟随、按压缩放动画、详情页右滑转场、滚动位置保留、活动监视器快捷入口（v2.2.6） |
| 实用工具 | 温度告警（带回滞）、开机自启、缓存自动清理、内存清理（需辅助工具） |

### v2.2.12：菜单栏芯片项标签通用化

| 改动 | 说明 |
|---|---|
| `M4` → 「芯片」 | 设置页「Menu bar items」中芯片项标签原本写死为 `M4`，仅 Apple Silicon 机型准确；改为通用的「芯片」，Intel 机型同样适用 |

### v2.2.11：可读设备型号 + 卡片箭头调整

| 改动 | 说明 |
|---|---|
| 机器码 → 可读型号 | 顶部主界面与详情页标题下原本显示 `MacBookPro14,2` / `Mac16,10`，现在显示「MacBook Pro 13英寸 2017（四个雷雳3端口）」/「Mac mini 2024」 |
| 内置 164 条机型映射 | 覆盖 2006–2026 全部 Mac：MacBook、MacBook Air、MacBook Pro、iMac、iMac Pro、Mac mini、Mac Studio、Mac Pro；未知机型回退原始标识符 |
| 鼠标悬停看机器码 | 主界面顶部显示精简名（去掉端口说明），详情页显示完整名；悬停提示里保留「可读名 (机器码)」 |
| 去掉右上角箭头 | 温度概览与风扇卡片右上角的 `chevron.right` 已隐藏，整卡点击跳转详情页不变 |

### v2.2.10：恢复自动不再有延迟

| 问题 | 原因 | 修复 |
|---|---|---|
| v2.2.9 中点「恢复自动」后，徽章立刻变「自动」，但滑块位置卡在旧转速约 3.5 秒 | v2.2.9 的保护期对调速与恢复自动一视同仁，都把草稿钉住；恢复自动其实不需要锁草稿，锁了反而挡住实时刷新 | `FanWriteGuard` 增加 `lockDraft`：手动调速 `true`（继续防闪回），恢复自动 `false`（只钉徽章，草稿跟随实际转速） |

### v2.2.9：修复调速后滑块闪回

| 问题 | 原因 | 修复 |
|---|---|---|
| 点击调速、松手瞬间滑块闪回最左端（最小转速），2~3 秒后才跳回目标值 | Intel 版写 SMC 是同步立即生效；M 系列必须走 root helper，写入后 `refresh()` 立刻执行，但 SMC 读回的仍是过渡态旧值（`forced=false`、`target` 为旧值）。三个 `onChange` 任一触发 `syncDraft()`，就把用户刚拖好的草稿覆盖成旧的实际转速 | 写入成功后进入 **3.5 秒保护期**：数据层用共享草稿钉住期望的手动/自动状态与目标转速，UI 层 `syncDraft` 在保护期内直接跳过 |
| 恢复自动模式时同样可能闪回旧手动目标 | 自动写入也有读回延迟 | 恢复自动同样进入保护期，草稿钉在当前实际转速，徽章正确显示「自动」 |
| 写入失败需要立即回弹 | 保护期不能挡住失败路径 | 仅写入成功才建立保护；失败时照常 `syncDraft()` 回弹到真实状态 |

### v2.2.8：暗色模式可读性 + 温度扫描降频

| 问题 | 修复 |
|---|---|
| 深色模式下「功耗拆分」「热区概览」瓦片是灰色底 + 灰色小字，几乎看不清 | 两处写死的 `Color.white.opacity(0.5)` 改为动态 `Palette.tileBg`；标签改用主文字色降低透明度，数值保持高对比 |
| 温度详情页两张卡都叫「热区概览」 | 第一张状态卡改回「温度」 |
| 台式机「实时电压电流」只剩一行极淡小字 | 改为清晰的友好说明，字号与对比度提升 |
| 159 个传感器每秒全量重扫、列表一次性重建 | 全量扫描降为 2 秒一次（失败时立即重试），列表改 `LazyVStack` 按需渲染；清理无效 overlay |

### v2.2.7：修复 Apple Silicon 笔记本风扇页不显示

| 问题 | 原因 | 修复 |
|---|---|---|
| M1 Pro / M1 Max MacBook Pro 装好后没有风扇卡片，进不了风扇详情页 | Apple Silicon 笔记本低负载时风扇完全停转，`F?Ac` 读到 **0 RPM**；旧代码把 `0` 当成「读取失败」清空风扇列表 | `0 RPM` 作为真实读数保留，只有键读不到才走粘性兜底 |
| 部分机型 `FNum` 缺失或返回 0 | 风扇数量只信 `FNum` 一个键 | 增加 `F?Ac` 逐键探测兜底，识别实际存在的风扇 |
| 个别机型不暴露 `F?Mx` | min/max 都变成 0，滑杆范围失效 | 给合理上限回退值，卡片可正常显示 |
| 0 RPM 时用户误以为软件坏了 | 没有任何解释文案 | 风扇卡片增加「Apple 芯片低负载停转属正常」提示 |

> 注意：Apple 芯片 MacBook 风扇在轻负载下停转是苹果的正常设计，运行视频导出、编译等持续高负载任务数分钟后才会起转。v2.2.7 之前，风扇停转期间 MacMeter 会把风扇卡片整个隐藏，造成"没有风扇选项卡"的错觉。

### v2.2.6：整合 Intel 版全部界面改进

| 来源 | 新样式 | 说明 |
|---|---|---|
| 总览 | GPU 占用格 + 内存压力格 + CPU 系统占比胶囊 | GPU 读不到时自动隐藏，不影响 M 系列无独显机型 |
| 温度详情 | 热区概览四联卡（CPU / GPU / 内存 / 电池） | 每卡显示对应 SMC 键名和实时温度 |
| 电源详情 | 功耗拆分瓦片 + 电池健康四联环 + 容量条 | 健康度来自 AppleRawMaxCapacity / DesignCapacity，台式机自动隐藏 |
| 全局 | 顶栏版本号与机型、设置卡片化、底部「活动监视器」快捷入口 | 标题徽章、渐变按钮、按压缩放动画 |
| 风扇 | 自绘青色粗轨滑杆 + 大号目标转速 + 三胶囊 | **保留 M 系列共享 draft 与写入失败回弹** |

> 合并策略：UI / Details 采用 Intel 新样式，SMC / Stats 底层保留 M 系列全部修复（ABI、flt 解码、磁盘对象释放、跨架构模式判定、功耗键缓存），新增中英文案 22 键全部齐备。

---

## Apple Silicon 适配说明

这一版最初在 Intel MacBook Pro 2017 上调试通过，迁移到 M 系列后出现三项失效。根因与修复如下：

1. **SMC 结构体 ABI 错位**
   - `SMCKeyData_keyInfo_t.dataSize` 在 C 头中是 **固定 32 位** 的 `IOByteCount32`。
   - 旧代码写成 `IOByteCount`：x86_64 下恰好是 4 字节，arm64 下变成 8 字节，导致 `result / data8 / bytes` 整体偏移 4 字节，内核静默拒绝，所有 SMC 键返回空。
   - 修复：显式使用 `IOByteCount32`，并保留 80 字节 C 布局。修复后 M4 上可读取 **1322 个 SMC 键**。

2. **Apple Silicon 数据类型不是 Intel 的那套**
   - Intel 风扇/温度是 `fpe2` / `sp78`；M 系列多为 `flt`（小端 Float）。
   - 旧代码把实时转速写死为 `fpe2`，把功耗写死为 `sp78`，因此风扇和功耗恒为空。
   - 修复：统一按 keyInfo 返回的 type 解码；`F0Ac` 为 `flt` RPM、`PSTR` 为 `flt` 瓦特。
   - 另外 M4 实测 `F0Ac=999` 而 `F0Mn=1000`，旧代码用严格 `rpm >= min` 过滤会把正常读数当异常丢弃，已改为 10% 容差。

3. **磁盘统计对象被提前释放**
   - `diskTotals()` 在循环里写 `defer { IOObjectRelease(entry) }`，而 Swift 的 defer 在作用域结束才执行，此时 `entry` 已被赋成下一个对象，导致读到的统计失效、速率恒为 0。
   - 修复：先把当前对象捕获为 `let current = entry` 再 defer 释放。

附带修复：`READ_INDEX` 索引应写入 `data32` 而非 `key`；移除与 Xcode 15+ SDK 冲突的 `proc_listallpids` 手写声明。

### v2.1.5 修复

4. **风扇调速在 M 系列上可用了（需一次管理员授权）**
   - Apple Silicon 用户态写 SMC 必被拒，但 **root 可写**。旧 helper 只认 Intel 的 `FS!`/`fpe2`，在 M4 上连状态都读错（显示 0 RPM）。
   - 新 helper 运行时按 keyInfo 类型探测（`flt` / `fpe2` / `ui8`），自动识别 `F0Md`/`F0md` 模式键与 `F0Tg` 目标键，M3/M4 上存在 `Ftst` 时自动执行解锁。
   - 芯片功耗：M 系列没有 `PCPC`，改用 `PHPC`（实测 3.8~10 W）。总览电源卡在无电池机型优先显示系统功耗。风扇滑块与详情页共用同一 monitor 状态，自动模式跟随实际转速。

### v2.2.0 最终版改进

5. **安装流程全中文**：补齐 4 个此前缺失的本地化键，风扇辅助工具的按钮、升级提示、结果反馈、失败重试全部显示中文。
6. **安装区细节优化**：安装中按钮禁用防重复授权；提供"复制安装命令到终端"手动兜底；新旧 helper 用颜色区分状态。
7. **采样性能优化**：SMC 键元数据（type/size）缓存，温度全量扫描的内核调用减半；风扇数量 `FNum` 缓存；芯片功耗命中键缓存，跳过不存在的候选探测；主温度读取去重。实测每 tick 约 18ms（1 秒刷新间隔下约占单核 1.8%）。
8. **三架构发行包**：一次构建产出 Apple Silicon / Intel / Universal 三种 DMG + ZIP。

### v2.2.1 修复

9. **手动模式不显示**：`forced` 标志原先只读 Intel 的 `FS! ` 掩码，而 M 系列根本没有这个键，导致设成手动后仍显示「自动」。新增跨架构统一入口 `SMC.fanIsManual()`——Intel 读 `FS! `位，Apple Silicon 读 `F0Md`/`F0md`（值为 1 即手动）；读取失败时沿用上次值，避免瞬时失败误判。M4 实机验证：手动时 `F0Md=1`、界面显示「手动」，恢复自动后 `F0Md=0`、界面回到「自动」。
10. **主/子界面滑块不同步**：原先两处 `FanControlRow` 各用独立 `@State draft`，视图创建时机与 `onChange` 时序不同会导致位置不一致。草稿值提升为 `SystemMonitor.fanDrafts`（按风扇 id 共享），两处读写同一份数据；手动模式跟随目标转速，自动模式跟随实际转速。

> ⚠️ Mac mini / Mac Studio 没有真实电池，电源面板显示系统功耗而不是电量，属正常行为。部分 M 系列机型的风扇写入可能被固件拒绝，此时 App 会明确提示失败而不会假装成功。

---

## 安装

### 方式一：下载发行包

见上方「下载安装包」表格，三选一即可。

### 方式二：源码构建

需要 macOS 12+ 与 Xcode 命令行工具（含 Swift 5）：

```bash
git clone <your-repo-url>
cd MacMeter
bash build.sh
open build/MacMeter.app
```

`build.sh` 会分别编译 `x86_64` 与 `arm64` 并用 `lipo` 合成 Universal 二进制。
一次制作全部三种架构的 DMG / ZIP：

```bash
bash make_release.sh
# 产物：dist/MacMeter-v<version>-{apple-silicon,intel,universal}.{dmg,zip}
```

---

## 使用

- 点击菜单栏图标打开 / 关闭控制台；点击面板外区域自动关闭。
- 面板右上角齿轮打开设置：勾选模块、切换 1 / 2 / 5 秒刷新、配置菜单栏显示项、温度告警、开机自启、缓存清理。
- 点击任意卡片进入详情页，Esc 或左上角返回。
- 退出：面板右上角电源按钮。退出时会自动把风扇交还系统控制。

完整操作手册见 [`docs/软件介绍.md`](docs/软件介绍.md)。

---

## 技术实现

- **语言**：Swift 5 + SwiftUI + AppKit，无第三方依赖。
- **SMC**：IOKit `AppleSMC` user client，selector 2，80 字节 C 结构体手工对齐。
- **CPU / 内存**：`host_processor_info`、`host_statistics64`、`sysctl vm.swapusage`。
- **网络**：`sysctl NET_RT_IFLIST2`，手动字节偏移解析 `if_msghdr2`（绕开 Swift 导入布局差异）。
- **磁盘**：IOKit `IOBlockStorageDriver` 的 Statistics 计数器差分。
- **电源**：SMC PSTR / PCPC / PHPC + AppleSmartBattery + AdapterDetails 三级数据源。
- **进程**：libproc（`proc_listallpids` / `proc_pidinfo`）原生采样。
- **性能**：面板关闭时零 SwiftUI 重绘，仅采集菜单栏勾选项；SMC 元数据 / 风扇数 / 功耗键三级缓存；主温度单次读取共享；Timer tolerance 合并唤醒。

---

## 项目结构

```
Sources/
  main.swift        # 入口（LSUIElement，无 Dock 图标）
  App.swift         # 菜单栏、Popover、定时器、唤醒重连、本地化 L()
  SMC.swift         # AppleSMC ABI、温度/风扇/功耗读取、元数据缓存
  Stats.swift       # 系统采集核心、数据模型、辅助工具安装
  UI.swift          # 玻璃拟态控制台、风扇控制行
  Details.swift     # 详情页
  Prefs.swift       # 设置持久化
  CacheCleaner.swift# 缓存清理调度
Resources/          # Info.plist + 中英文本地化（均已补全）
Tools/              # 图标生成 + 风扇控制辅助工具源码 fanctl.c
Tests/probe/        # 采集冒烟探针
docs/               # 软件介绍与截图
releases/           # 三架构安装包（交付目录）
build.sh            # 一键构建 Universal App
make_release.sh     # 生成三架构 DMG / ZIP
```

---

## 常见问题

**Q：M 系列上为什么点「启用风扇调速」后还是不能调速？**
A：先检查按钮是否显示橙色「更新风扇辅助工具（M 系列必需）」——如果是，说明装的是旧版 Intel-only helper，必须点它升级（输一次管理员密码）。升级后风扇卡出现滑杆。若授权弹窗失败，可点「复制安装命令到终端」手动完成。若升级后写目标仍提示失败，说明该机型固件彻底锁定，App 会诚实提示而非假装成功。

**Q：为什么点右上角关闭后，Finder 还说"应用正在运行"无法替换？**
A：MacMeter 是菜单栏常驻应用（LSUIElement），右上角电源按钮才是退出，点面板外只是关闭面板。如果之前用 `open build/MacMeter.app` 启动过，可能同时存在两个实例。彻底退出：`pkill -f MacMeter`，或菜单栏 → 活动监视器搜索 MacMeter 退出，再替换应用。

**Q：Mac mini / Mac Studio 为什么电池显示「—」？**
A：这类机型没有真实电池，AppleSmartBattery 是空壳服务。电源卡片改为展示 SMC 系统功耗（如 `15.1 W`），芯片功耗来自 `PHPC`。

**Q：磁盘速率有时候是 0 B/s？**
A：磁盘闲置时计数器不增长属正常现象。进行读写（如复制文件）后可看到速率刷新。

**Q：休眠唤醒后数据消失？**
A：App 监听 `NSWorkspace.didWakeNotification`，会自动重连 SMC 并刷新；网络/磁盘计数器也做了防下溢钳制。

---

## 版本历史

- **v2.2.15（最终版）**：菜单栏常态风扇轻量采集（跳过 target/manual 读取）+ 状态栏标题去重重绘，常驻开销进一步下降。
- **v2.2.14**：修复首次安装后风扇卡片不显示（SMC 打开失败自动重试 + 卡片空态）；按钮统一「安装风扇辅助工具」并加安装前提示。
- **v2.2.13**：风扇滑块只表达手动目标——自动模式一律贴最左，恢复自动立即回最左，停转 0 RPM 时不再悬在中间。
- **v2.2.12**：菜单栏芯片项标签由 `M4` 改为通用「芯片」，Intel / Apple Silicon 显示一致。
- **v2.2.11**：内置 164 条 Mac 机型映射，机器码显示改为可读型号；温度/风扇卡去掉右上角箭头。
- **v2.2.10**：修复恢复自动后滑块卡住约 3.5 秒的问题；保护期按路径拆分——调速锁草稿、恢复自动只锁徽章。
- **v2.2.9**：修复 Apple Silicon 调速后滑块闪回最左端；写入保护期在数据层与 UI 层双重钉住状态。
- **v2.2.8**：修复深色模式瓦片文字对比度、温度页重复标题；全量温度扫描降到 2 秒一次，传感器列表改懒加载。
- **v2.2.7**：修复 Apple Silicon 笔记本风扇停转（0 RPM）时风扇卡片与详情页入口消失的问题；增加 FNum 缺失兜底与 0 RPM 提示。
- **v2.2.6**：整合 Intel 版全部 UI 样式改进（GPU/内存压力总览、热区概览、功耗拆分、电池健康、活动监视器入口），保留 M 系列全部底层修复。
- **v2.2.1**：修复 M 系列手动模式不显示、主/子界面滑块不同步；draft 提升为共享状态。
- **v2.2.0**：安装流程全中文、安装区细节优化、采样性能深度优化、三架构发行包。
- **v2.1.5**：M 系列风扇调速（root helper 支持 flt）、芯片功耗 PHPC、总览功率卡、滑块同步。
- **v2.1.4**：Apple Silicon 全面适配（SMC ABI / flt 类型 / 磁盘对象释放 / key 枚举 / Xcode 15 编译兼容）。
- v2.1.3：Universal 发行包、详情页感知采集。
- v2.0.0：温度告警、开机自启、常态低功耗采集。
- v1.x：玻璃拟态面板、风扇调速、缓存清理、中英双语。

---

## 上传到 GitHub

随项目交付的 `MacMeter-GitHub/` 就是**已整理好的上传目录**：源码、文档、截图、三架构安装包全部就位，直接把该目录内容推到仓库即可。详见目录内的 `上传清单.md`。

如需从主项目手动推送：

```bash
cd MacMeter
git init
git add .
git commit -m "v2.2.15: menu bar lightweight fan polling and status item dedraw (final)"
git branch -M main
git remote add origin https://github.com/<你的用户名>/MacMeter.git
git push -u origin main
```

发行包建议通过 Releases 页面上传：

```bash
gh release create v2.2.15 \
  dist/MacMeter-v2.2.15-apple-silicon.dmg \
  dist/MacMeter-v2.2.15-apple-silicon.zip \
  dist/MacMeter-v2.2.15-intel.dmg \
  dist/MacMeter-v2.2.15-intel.zip \
  dist/MacMeter-v2.2.15-universal.dmg \
  dist/MacMeter-v2.2.15-universal.zip \
  --title "MacMeter v2.2.15 — 最终版 · 实测取样性能优化" \
  --notes-file docs/软件介绍.md
```

---

## 贡献与许可

欢迎提交 Issue 与 Pull Request，尤其是新机型的 SMC 键值样本。
当前许可声明见 `Resources/Info.plist`（自由用于个人用途）；如需开源协议，可在仓库根目录添加 LICENSE 后更新此段。
