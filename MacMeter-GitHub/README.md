# MacMeter

![macOS](https://img.shields.io/badge/macOS-12%2B-blue.svg)

![Arch](https://img.shields.io/badge/arch-Apple%20Silicon%20%7C%20Intel%20%7C%20Universal-green.svg)

![Version](https://img.shields.io/badge/version-v2.2.1-orange.svg)

![License](https://img.shields.io/badge/license-Personal%20use-lightgrey.svg)

一个常驻 macOS 菜单栏的系统监控工具：CPU、内存、温度、风扇、网络、磁盘、电源一屏掌握。  
界面为玻璃拟态卡片式设计，支持深浅色自动切换与中英双语。

> **v2.2.1 最终版**：修复 Apple Silicon 手动调速时界面不显示「手动」、主/子界面滑块位置不一致。v2.2.0 已完成全中文安装流程与采样性能优化。提供 **Apple Silicon 专用 / Intel 专用 / Universal 通用** 三种安装包。均在 **Mac mini M4（macOS 15.4）** 实机验证。



---

## 界面预览

| 总览 + 温度 | 风扇 + 网络 |
| ------- | ------- |
| 总览与温度   | 风扇与网络   |

| 磁盘 + 电源 | 浅色模式 |
| ------- | ---- |
| 磁盘与电源   | 浅色模式 |

> 截图由 MacMeter 真实视图与实时采集数据渲染，测试机：Apple M4 / Mac16,10 / macOS 15.4。完整长图见 [`docs/screenshots/panel-dark-full.png`](docs/screenshots/panel-dark-full.png)。

---

## 下载安装包（三选一）

| 安装包                                          | 适用机型              | 说明                                      |
| -------------------------------------------- | ----------------- | --------------------------------------- |
| `MacMeter-v2.2.1-apple-silicon.dmg` / `.zip` | M1 / M2 / M3 / M4 | **arm64 专用**，体积最小，无 Rosetta 依赖，M 系列用户推荐 |
| `MacMeter-v2.2.1-intel.dmg` / `.zip`         | Intel 芯片 Mac      | **x86_64 专用**，不含 arm 代码                 |
| `MacMeter-v2.2.1-universal.dmg` / `.zip`     | 全部 Mac            | 双架构通用，一份文件到处可用                          |

安装：把 `MacMeter.app` 拖入「应用程序」后打开。首次打开若提示"无法验证开发者"：系统设置 → 隐私与安全性 → 仍要打开。  
可在 [Releases](../../releases) 或随项目交付的 `releases/` 目录获取。

---

## 核心功能

| 模块   | 能力                                                                   |
| ---- | -------------------------------------------------------------------- |
| 菜单栏  | CPU / 内存 / 温度 / 风扇 / 网络 / 磁盘 / 电池 / 功率 / 芯片型号，9 项自由勾选                |
| 总览   | CPU 总占用 + 每核心占用 + 迷你趋势线 + 内存用量与压力                                    |
| 温度   | 自动探测 SMC 传感器（CPU / GPU / 内存 / 环境 / 无线等），Intel 与 Apple Silicon 键位均支持  |
| 风扇   | 实时 RPM、min / target / max；老款 Intel Mac 直接调速，Apple Silicon 装一次辅助工具后可调 |
| 网络   | 上下行速率、峰值、按网卡分解、60 秒趋势线（sysctl 路由表手动解析）                               |
| 磁盘   | IOBlockStorageDriver 读写速率实时刷新                                        |
| 电源   | 系统功耗（PSTR）、芯片功耗（PCPC / PHPC）、电池电压电流、适配器参数、60 秒功耗趋势                   |
| 体验   | 玻璃拟态、深浅色跟随、按压缩放动画、详情页右滑转场、滚动位置保留                                     |
| 实用工具 | 温度告警（带回滞）、开机自启、缓存自动清理、内存清理（需辅助工具）                                    |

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

1. **风扇调速在 M 系列上可用了（需一次管理员授权）**
   - Apple Silicon 用户态写 SMC 必被拒，但 **root 可写**。旧 helper 只认 Intel 的 `FS!`/`fpe2`，在 M4 上连状态都读错（显示 0 RPM）。
   - 新 helper 运行时按 keyInfo 类型探测（`flt` / `fpe2` / `ui8`），自动识别 `F0Md`/`F0md` 模式键与 `F0Tg` 目标键，M3/M4 上存在 `Ftst` 时自动执行解锁。
   - 芯片功耗：M 系列没有 `PCPC`，改用 `PHPC`（实测 3.8~10 W）。总览电源卡在无电池机型优先显示系统功耗。风扇滑块与详情页共用同一 monitor 状态，自动模式跟随实际转速。

### v2.2.0 最终版改进

1. **安装流程全中文**：补齐 4 个此前缺失的本地化键，风扇辅助工具的按钮、升级提示、结果反馈、失败重试全部显示中文。
2. **安装区细节优化**：安装中按钮禁用防重复授权；提供"复制安装命令到终端"手动兜底；新旧 helper 用颜色区分状态。
3. **采样性能优化**：SMC 键元数据（type/size）缓存，温度全量扫描的内核调用减半；风扇数量 `FNum` 缓存；芯片功耗命中键缓存，跳过不存在的候选探测；主温度读取去重。实测每 tick 约 18ms（1 秒刷新间隔下约占单核 1.8%）。
4. **三架构发行包**：一次构建产出 Apple Silicon / Intel / Universal 三种 DMG + ZIP。

### v2.2.1 修复

1. **手动模式不显示**：`forced` 标志原先只读 Intel 的 `FS! ` 掩码，而 M 系列根本没有这个键，导致设成手动后仍显示「自动」。新增跨架构统一入口 `SMC.fanIsManual()`——Intel 读 `FS! `位，Apple Silicon 读 `F0Md`/`F0md`（值为 1 即手动）；读取失败时沿用上次值，避免瞬时失败误判。M4 实机验证：手动时 `F0Md=1`、界面显示「手动」，恢复自动后 `F0Md=0`、界面回到「自动」。
2. **主/子界面滑块不同步**：原先两处 `FanControlRow` 各用独立 `@State draft`，视图创建时机与 `onChange` 时序不同会导致位置不一致。草稿值提升为 `SystemMonitor.fanDrafts`（按风扇 id 共享），两处读写同一份数据；手动模式跟随目标转速，自动模式跟随实际转速。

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

- **v2.2.1（当前）**：修复 M 系列手动模式不显示、主/子界面滑块不同步；draft 提升为共享状态。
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
git commit -m "v2.2.1: fix fan manual-mode badge and slider sync on Apple Silicon"
git branch -M main
git remote add origin https://github.com/<你的用户名>/MacMeter.git
git push -u origin main
```

发行包建议通过 Releases 页面上传：

```bash
gh release create v2.2.1 \
  dist/MacMeter-v2.2.1-apple-silicon.dmg \
  dist/MacMeter-v2.2.1-apple-silicon.zip \
  dist/MacMeter-v2.2.1-intel.dmg \
  dist/MacMeter-v2.2.1-intel.zip \
  dist/MacMeter-v2.2.1-universal.dmg \
  dist/MacMeter-v2.2.1-universal.zip \
  --title "MacMeter v2.2.1 — Apple Silicon 最终版" \
  --notes-file docs/软件介绍.md
```

---

## 贡献与许可

欢迎提交 Issue 与 Pull Request，尤其是新机型的 SMC 键值样本。  
当前许可声明见 `Resources/Info.plist`（自由用于个人用途）；如需开源协议，可在仓库根目录添加 LICENSE 后更新此段。
