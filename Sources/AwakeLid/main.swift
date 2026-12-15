// AwakeLid — 原生 macOS 窗口 + 菜单栏工具：熄屏不睡眠 / 合盖不睡眠，并可查看全部电源配置
//   熄屏不睡：IOPMAssertion(PreventUserIdleSystemSleep)，屏幕照常熄灭，系统不睡。
//   合盖不睡：pmset -a disablesleep 1（系统级开关，重启后仍保留，需 root）。
import SwiftUI
import AppKit
import IOKit
import IOKit.pwr_mgt
import IOKit.ps
import ServiceManagement
import UserNotifications

// MARK: - Shell helpers

@discardableResult
func sh(_ path: String, _ args: [String]) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = Pipe()
    do { try p.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// 通过系统管理员授权框执行命令
@discardableResult
func runAsAdmin(_ command: String) -> Bool {
    let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    var err: NSDictionary?
    NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?.executeAndReturnError(&err)
    return err == nil
}

let sudoersPath = "/etc/sudoers.d/awakelid"
let projectURL = URL(string: "https://github.com/aiShuiJiaoDeXioShou/AwakeLid")!
let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"

/// 生成安装免密白名单的 shell 命令：只允许当前用户免密执行 pmset -a disablesleep 0/1
func sudoersInstallCommand(user: String, target: String = sudoersPath) -> String {
    let rule = "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
    return "T=$(/usr/bin/mktemp) && printf '%s\\n' '\(rule)' > \"$T\" && /usr/sbin/visudo -cf \"$T\" >/dev/null"
        + " && /bin/mkdir -p \"$(dirname '\(target)')\""
        + " && /usr/bin/install -m 0440 -o root -g wheel \"$T\" '\(target)'; S=$?; rm -f \"$T\"; exit $S"
}

// MARK: - Data

struct PMAssertion: Identifiable, Sendable {
    let id: String
    let pid: Int32
    let process: String
    let duration: String
    let type: String
    let name: String
    var details: [String]
}

struct NamedCount: Identifiable, Sendable {
    var id: String { name }
    let name: String
    let count: Int
}

struct BatteryInfo: Sendable {
    var percent = 0
    var onAC = false
    var charging = false
    var charged = false
    var minutesRemaining: Int?      // 放电时为剩余可用时间，充电时为充满所需时间；-1 表示计算中
    var cycleCount: Int?
    var designCapacity: Int?
    var maxCapacity: Int?
    var voltage: Double?            // V
    var amperage: Int?              // mA，负数为放电
    var temperature: Double?        // ℃
    var adapterWatts: Int?
}

struct Snapshot: Sendable {
    var date = Date()
    var lidDisabled = false
    var current: [String: String] = [:]
    var sleepPreventedBy = ""
    var displayPreventedBy = ""
    var batteryProfile: [String: String] = [:]
    var acProfile: [String: String] = [:]
    var keys: [String] = []
    var systemWide: [NamedCount] = []
    var assertions: [PMAssertion] = []
    var battery: BatteryInfo?
    var sudoersInstalled = false

    static func capture() -> Snapshot {
        var s = Snapshot()

        // pmset -g：当前生效值 + SleepDisabled
        for line in sh("/usr/bin/pmset", ["-g"]).out.components(separatedBy: "\n") where line.hasPrefix(" ") {
            guard let p = parsePMLine(line) else { continue }
            if p.key == "SleepDisabled" { s.lidDisabled = (p.value == "1"); continue }
            s.current[p.key] = p.value
            if let note = p.note {
                let who = note.replacingOccurrences(of: "display sleep prevented by ", with: "")
                    .replacingOccurrences(of: "sleep prevented by ", with: "")
                if p.key == "sleep" { s.sleepPreventedBy = who }
                if p.key == "displaysleep" { s.displayPreventedBy = who }
            }
        }

        // pmset -g custom：电池 / 电源 两套配置
        var section = ""
        for line in sh("/usr/bin/pmset", ["-g", "custom"]).out.components(separatedBy: "\n") {
            if !line.hasPrefix(" ") { section = line; continue }
            guard let p = parsePMLine(line) else { continue }
            if !s.keys.contains(p.key) { s.keys.append(p.key) }
            if section.hasPrefix("Battery") { s.batteryProfile[p.key] = p.value }
            else if section.hasPrefix("AC") { s.acProfile[p.key] = p.value }
        }
        s.keys.sort { (keyPriority.firstIndex(of: $0) ?? 99, $0) < (keyPriority.firstIndex(of: $1) ?? 99, $1) }

        // pmset -g assertions
        var inSystemWide = false
        for line in sh("/usr/bin/pmset", ["-g", "assertions"]).out.components(separatedBy: "\n") {
            if line.hasPrefix("Assertion status system-wide") { inSystemWide = true; continue }
            if line.hasPrefix("Listed by owning process") { inSystemWide = false; continue }
            if inSystemWide {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                if parts.count == 2, let n = Int(parts[1]) { s.systemWide.append(NamedCount(name: String(parts[0]), count: n)) }
            } else if let a = parseAssertion(line) {
                s.assertions.append(a)
            } else if line.hasPrefix("\t"), !s.assertions.isEmpty {
                s.assertions[s.assertions.count - 1].details.append(line.trimmingCharacters(in: .whitespaces))
            }
        }

        s.battery = readBattery()
        s.sudoersInstalled = FileManager.default.fileExists(atPath: "/etc/sudoers.d/awakelid")
        return s
    }
}

private let keyPriority = ["displaysleep", "sleep", "disksleep", "lowpowermode", "powernap", "standby",
                           "hibernatemode", "tcpkeepalive", "ttyskeepawake", "womp", "networkoversleep",
                           "Sleep On Power Button", "lessbright", "hibernatefile"]

private let pmLineRegex = try! NSRegularExpression(pattern: #"^\s*(.+?)\s+(\S+)(?:\s+\((.*)\))?\s*$"#)
private let assertionRegex = try! NSRegularExpression(
    pattern: #"^\s*pid (\d+)\((.*?)\): \[(0x[0-9a-fA-F]+)\] (\S+) (\S+) named: "(.*)"\s*$"#)

private func parsePMLine(_ line: String) -> (key: String, value: String, note: String?)? {
    let ns = line as NSString
    guard let m = pmLineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
    let note = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : nil
    return (ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)), note)
}

private func parseAssertion(_ line: String) -> PMAssertion? {
    let ns = line as NSString
    guard let m = assertionRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
    func g(_ i: Int) -> String { ns.substring(with: m.range(at: i)) }
    return PMAssertion(id: g(1) + "-" + g(3), pid: Int32(g(1)) ?? 0, process: g(2),
                       duration: g(4), type: g(5), name: g(6), details: [])
}

private func readBattery() -> BatteryInfo? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
    var b: BatteryInfo?
    for ps in list {
        guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
              let cap = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
        else { continue }
        var x = BatteryInfo()
        x.percent = cap * 100 / max
        x.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        x.charging = d[kIOPSIsChargingKey] as? Bool ?? false
        x.charged = d[kIOPSIsChargedKey] as? Bool ?? false
        x.minutesRemaining = (x.charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int
        b = x
        break
    }
    guard var bat = b else { return nil }

    // 详细数据：AppleSmartBattery
    let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    if svc != 0 {
        var props: Unmanaged<CFMutableDictionary>?
        if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
           let top = props?.takeRetainedValue() as? [String: Any] {
            // 容量等数据在新机型上嵌套在 BatteryData 里
            let nested = top["BatteryData"] as? [String: Any] ?? [:]
            func n(_ k: String) -> NSNumber? { (top[k] ?? nested[k]) as? NSNumber }
            bat.cycleCount = n("CycleCount")?.intValue
            bat.designCapacity = n("DesignCapacity")?.intValue
            bat.maxCapacity = (n("NominalChargeCapacity") ?? n("AppleRawMaxCapacity"))?.intValue
            if let v = n("Voltage") { bat.voltage = v.doubleValue / 1000 }
            if let a = n("InstantAmperage") ?? n("Amperage") { bat.amperage = Int(a.int64Value) }
            if let t = n("Temperature") ?? n("VirtualTemperature"), t.intValue > 0 { bat.temperature = t.doubleValue / 100 }
        }
        IOObjectRelease(svc)
    }
    if let a = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
       let w = a[kIOPSPowerAdapterWattsKey] as? Int, w > 0 {
        bat.adapterWatts = w
    }
    return bat
}

// MARK: - 文案

enum ValueKind { case minutes, bool, hibernate, raw }

let settingMeta: [String: (title: String, kind: ValueKind)] = [
    "displaysleep": ("显示器闲置后熄灭", .minutes),
    "sleep": ("系统闲置后睡眠", .minutes),
    "disksleep": ("硬盘闲置后休眠", .minutes),
    "lowpowermode": ("低电量模式", .bool),
    "powernap": ("Power Nap（睡眠中后台更新）", .bool),
    "standby": ("待机（长时间睡眠后转入深度休眠）", .bool),
    "hibernatemode": ("休眠模式", .hibernate),
    "hibernatefile": ("休眠镜像文件", .raw),
    "tcpkeepalive": ("睡眠时保持 TCP 连接", .bool),
    "ttyskeepawake": ("远程终端会话活跃时不睡眠", .bool),
    "womp": ("网络唤醒（Wake on LAN）", .bool),
    "networkoversleep": ("睡眠期间保持网络共享服务", .bool),
    "Sleep On Power Button": ("按电源键进入睡眠", .bool),
    "lessbright": ("使用电池时略微调暗屏幕", .bool),
    "lidwake": ("开盖时唤醒", .bool),
    "acwake": ("接入电源时唤醒", .bool),
    "autorestart": ("断电恢复后自动开机", .bool),
    "proximitywake": ("附近同一账号设备唤醒", .bool),
    "halfdim": ("熄屏前先调暗", .bool),
    "autopoweroff": ("自动关机（深度休眠）", .bool),
    "autopoweroffdelay": ("自动关机延迟（秒）", .raw),
    "standbydelaylow": ("低电量进入待机延迟（秒）", .raw),
    "standbydelayhigh": ("高电量进入待机延迟（秒）", .raw),
    "highstandbythreshold": ("待机高 / 低电量分界（%）", .raw),
    "gpuswitch": ("显卡切换", .raw),
    "disablesleep": ("全局禁止睡眠（合盖不睡眠）", .bool),
]

func describe(_ key: String, _ value: String?) -> String {
    guard let v = value else { return "—" }
    switch settingMeta[key]?.kind ?? .raw {
    case .minutes: return v == "0" ? "永不" : "\(v) 分钟"
    case .bool: return v == "1" ? "开" : (v == "0" ? "关" : v)
    case .hibernate:
        switch v {
        case "0": return "0 · 仅内存"
        case "3": return "3 · 内存 + 磁盘"
        case "25": return "25 · 仅磁盘"
        default: return v
        }
    case .raw: return v
    }
}

let assertionTypeNames: [String: String] = [
    "PreventUserIdleSystemSleep": "阻止闲置睡眠",
    "PreventUserIdleDisplaySleep": "阻止熄屏",
    "PreventSystemSleep": "阻止系统睡眠",
    "PreventSystemSleepSecurityIndicator": "阻止睡眠（安全指示）",
    "InternalPreventDisplaySleep": "系统内部阻止熄屏",
    "InternalPreventSleep": "系统内部阻止睡眠",
    "UserIsActive": "用户活动",
    "BackgroundTask": "后台任务",
    "ApplePushServiceTask": "推送服务任务",
    "SoftwareUpdateTask": "软件更新任务",
    "ExternalMedia": "外接存储",
    "NetworkClientActive": "网络客户端活动",
]

func formatMinutes(_ m: Int) -> String {
    m < 60 ? "\(m) 分钟" : (m % 60 == 0 ? "\(m / 60) 小时" : "\(m / 60) 小时 \(m % 60) 分")
}

// MARK: - Model

@MainActor
final class PowerModel: ObservableObject {
    static let shared = PowerModel()

    @Published private(set) var snap = Snapshot()
    @Published private(set) var idleOn = false
    @Published private(set) var loginEnabled = false
    @Published var lastEvent: String?
    @Published var guardEnabled: Bool { didSet { UserDefaults.standard.set(guardEnabled, forKey: "batteryGuard") } }
    @Published var guardThreshold: Int { didSet { UserDefaults.standard.set(guardThreshold, forKey: "batteryThreshold") } }

    var windowVisible = false
    private var assertionID: IOPMAssertionID = 0
    private var timer: Timer?
    private var ticks = 0
    private var refreshing = false

    init() {
        let ud = UserDefaults.standard
        guardEnabled = ud.object(forKey: "batteryGuard") as? Bool ?? true
        guardThreshold = ud.object(forKey: "batteryThreshold") as? Int ?? 20
        if ud.object(forKey: "idleOn") as? Bool ?? true { setIdle(true) }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // 状态展示
    var symbol: String { snap.lidDisabled ? "laptopcomputer" : (idleOn ? "cup.and.saucer.fill" : "moon.zzz") }
    var statusColor: Color { snap.lidDisabled ? .indigo : (idleOn ? .orange : .gray) }
    var statusTitle: String { snap.lidDisabled ? "合盖不睡眠已开启" : (idleOn ? "熄屏不睡眠已开启" : "正常睡眠") }
    var statusDetail: String {
        if snap.lidDisabled { return "合上盖子、屏幕熄灭后系统都会继续运行" }
        if idleOn { return "屏幕会照常熄灭，系统保持运行；合盖仍会睡眠" }
        return "系统按节能设置正常睡眠"
    }
    var batteryLine: String {
        guard let b = snap.battery else { return "无电池信息" }
        return "电量 \(b.percent)% · \(b.onAC ? "已接电源" : "使用电池")"
    }

    var idleBinding: Binding<Bool> { Binding(get: { self.idleOn }, set: { self.setIdle($0); self.objectWillChange.send() }) }
    var lidBinding: Binding<Bool> { Binding(get: { self.snap.lidDisabled }, set: { self.setLid($0) }) }
    var loginBinding: Binding<Bool> { Binding(get: { self.loginEnabled }, set: { self.setLogin($0) }) }
    var displaySleepBinding: Binding<Int> {
        Binding(get: { Int(self.currentProfile["displaysleep"] ?? "") ?? 0 },
                set: { self.setDisplaySleep($0) })
    }
    var currentProfile: [String: String] { (snap.battery?.onAC ?? true) ? snap.acProfile : snap.batteryProfile }

    // 刷新
    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        Task {
            let s = await Task.detached(priority: .utility) { Snapshot.capture() }.value
            self.snap = s
            self.refreshing = false
            self.loginEnabled = SMAppService.mainApp.status == .enabled
            self.checkGuard()
        }
    }

    private func tick() {
        ticks += 1
        if windowVisible || ticks % 6 == 0 { refresh() }
    }

    // 熄屏不睡眠
    func setIdle(_ on: Bool, persist: Bool = true) {
        if on, !idleOn {
            let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                "AwakeLid: keep system awake" as CFString, &assertionID)
            idleOn = (r == kIOReturnSuccess)
        } else if !on, idleOn {
            IOPMAssertionRelease(assertionID)
            idleOn = false
        }
        if persist { UserDefaults.standard.set(on, forKey: "idleOn") }
        refresh()
    }

    // 合盖不睡眠
    @discardableResult
    func setLid(_ on: Bool, interactive: Bool = true) -> Bool {
        let v = on ? "1" : "0"
        var ok = sh("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", v]).status == 0
        if !ok, interactive { ok = runAsAdmin("/usr/bin/pmset -a disablesleep \(v)") }
        if ok {
            snap.lidDisabled = on
            if on, !idleOn { setIdle(true) }
        }
        refresh()
        return ok
    }

    func setDisplaySleep(_ minutes: Int) {
        if runAsAdmin("/usr/bin/pmset -a displaysleep \(minutes)") {
            lastEvent = "显示器熄灭时间已设为 \(minutes == 0 ? "永不" : "\(minutes) 分钟")"
        }
        refresh()
    }

    func displayOff() { sh("/usr/bin/pmset", ["displaysleepnow"]) }

    func installSudoers() {
        let user = NSUserName()
        guard user.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { return }
        if runAsAdmin(sudoersInstallCommand(user: user)) { lastEvent = "免密授权已配置" }
        refresh()
    }

    func removeSudoers() {
        if runAsAdmin("/bin/rm -f '\(sudoersPath)'") { lastEvent = "免密授权已移除" }
        refresh()
    }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let a = NSAlert()
            a.messageText = "设置登录启动失败"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }

    // 低电量保护
    private func checkGuard() {
        guard guardEnabled, let b = snap.battery, !b.onAC, b.percent <= guardThreshold,
              snap.lidDisabled || idleOn else { return }
        if snap.lidDisabled { setLid(false, interactive: false) }
        if idleOn { setIdle(false, persist: false) }
        let msg = "电量 \(b.percent)%，已自动恢复正常睡眠"
        lastEvent = msg
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let c = UNMutableNotificationContent()
            c.title = "AwakeLid"
            c.body = msg
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    // 退出确认
    func confirmQuit() -> Bool {
        if snap.lidDisabled {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = "“合盖不睡眠”仍处于开启状态"
            a.informativeText = "这是系统级设置，退出 AwakeLid 后仍然生效（重启也会保留）。要一并关闭吗？"
            a.addButton(withTitle: "关闭并退出")
            a.addButton(withTitle: "保持开启并退出")
            a.addButton(withTitle: "取消")
            switch a.runModal() {
            case .alertFirstButtonReturn: setLid(false)
            case .alertSecondButtonReturn: break
            default: return false
            }
        }
        if idleOn { setIdle(false, persist: false) }
        return true
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        PowerModel.shared.confirmQuit() ? .terminateNow : .terminateCancel
    }
}

#if !SNAPSHOT
@main
#endif
struct AwakeLidApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = PowerModel.shared

    var body: some Scene {
        Window("AwakeLid", id: "main") {
            MainView()
                .environmentObject(model)
                .frame(minWidth: 780, minHeight: 500)
        }
        .defaultSize(width: 920, height: 620)
        .commands { CommandGroup(replacing: .newItem) {} }

        MenuBarExtra {
            MenuContent().environmentObject(model)
        } label: {
            Image(systemName: model.symbol)
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject var m: PowerModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(m.statusTitle)
        Divider()
        Toggle("熄屏不睡眠", isOn: m.idleBinding)
        Toggle("合盖不睡眠", isOn: m.lidBinding)
        Button("立即熄屏") { m.displayOff() }.keyboardShortcut("d")
        Divider()
        Text(m.batteryLine)
        Button("打开 AwakeLid…") {
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }.keyboardShortcut(",")
        Divider()
        Button("退出 AwakeLid") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

// MARK: - Main window

enum Page: String, CaseIterable, Identifiable {
    case overview, power, assertions, battery
    var id: Self { self }
    var title: String {
        switch self {
        case .overview: "概览"
        case .power: "电源设置"
        case .assertions: "防睡眠进程"
        case .battery: "电池"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "laptopcomputer"
        case .power: "bolt.fill"
        case .assertions: "list.bullet.rectangle.fill"
        case .battery: "battery.75percent"
        }
    }
    var color: Color {
        switch self {
        case .overview: .indigo
        case .power: .orange
        case .assertions: .blue
        case .battery: .green
        }
    }
}

struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(color.gradient))
    }
}

struct MainView: View {
    @EnvironmentObject var m: PowerModel
    @State private var page: Page? = .overview

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { p in
                NavigationLink(value: p) {
                    Label { Text(p.title) } icon: { SettingsIcon(symbol: p.symbol, color: p.color) }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            Group {
                switch page ?? .overview {
                case .overview: OverviewView()
                case .power: PowerSettingsView()
                case .assertions: AssertionsView()
                case .battery: BatteryView()
                }
            }
            .navigationTitle((page ?? .overview).title)
            .navigationSubtitle("更新于 " + m.snap.date.formatted(date: .omitted, time: .standard))
            .toolbar {
                ToolbarItem {
                    Button { m.refresh() } label: { Label("刷新", systemImage: "arrow.clockwise") }
                        .help("立即刷新")
                }
            }
        }
        .onAppear {
            m.windowVisible = true
            NSApp.setActivationPolicy(.regular)
            m.refresh()
        }
        .onDisappear {
            m.windowVisible = false
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

// MARK: 概览

struct OverviewView: View {
    @EnvironmentObject var m: PowerModel

    private var displayOptions: [Int] {
        var opts = [1, 2, 5, 10, 15, 30, 60, 0]
        let cur = Int(m.currentProfile["displaysleep"] ?? "") ?? 0
        if !opts.contains(cur) { opts.insert(cur, at: 0) }
        return opts
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    SettingsIcon(symbol: m.symbol, color: m.statusColor, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.statusTitle).font(.title3.weight(.semibold))
                        Text(m.statusDetail).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let b = m.snap.battery {
                        Label("\(b.percent)%", systemImage: b.onAC ? "powerplug.fill" : "battery.75percent")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("睡眠控制") {
                Toggle(isOn: m.idleBinding) {
                    Text("熄屏不睡眠")
                    Text("屏幕按设定时间照常熄灭，系统保持运行（阻止闲置睡眠）")
                }
                Toggle(isOn: m.lidBinding) {
                    Text("合盖不睡眠")
                    Text("系统级设置 pmset disablesleep，退出本程序或重启后仍然生效")
                }
                Picker(selection: m.displaySleepBinding) {
                    ForEach(displayOptions, id: \.self) { v in
                        Text(v == 0 ? "永不" : formatMinutes(v)).tag(v)
                    }
                } label: {
                    Text("显示器闲置后熄灭")
                    Text("同时应用于电池和电源适配器，修改时需要管理员授权")
                }
                LabeledContent {
                    Button("立即熄屏") { m.displayOff() }
                } label: {
                    Text("显示器")
                    Text("快捷键 ⌘D（菜单栏菜单中）")
                }
            }

            Section {
                Toggle("低电量时自动恢复正常睡眠", isOn: $m.guardEnabled)
                Picker("电量阈值", selection: $m.guardThreshold) {
                    ForEach([10, 15, 20, 30, 40, 50], id: \.self) { Text("\($0)%").tag($0) }
                }
                .disabled(!m.guardEnabled)
            } header: {
                Text("电池保护")
            } footer: {
                if let e = m.lastEvent { Text(e).foregroundStyle(.secondary) }
            }

            Section("通用") {
                Toggle("登录时启动", isOn: m.loginBinding)
                LabeledContent {
                    HStack(spacing: 10) {
                        if m.snap.sudoersInstalled {
                            Label("已配置", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                            Button("移除") { m.removeSudoers() }
                        } else {
                            Label("未配置", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Button("配置…") { m.installSudoers() }
                        }
                    }
                } label: {
                    Text("免密授权")
                    Text("/etc/sudoers.d/awakelid，仅允许当前用户免密执行 pmset -a disablesleep 0/1；未配置时每次切换合盖都会要求管理员密码，低电量保护也无法自动关闭合盖不睡眠")
                }
                LabeledContent {
                    Text(m.snap.sleepPreventedBy.isEmpty ? "无" : m.snap.sleepPreventedBy)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                } label: {
                    Text("当前阻止睡眠的进程")
                }
            }

            Section("关于") {
                LabeledContent("版本", value: appVersion)
                LabeledContent("项目主页") {
                    Link("GitHub", destination: projectURL)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: 电源设置

struct SettingRow: Identifiable {
    let key: String
    let battery: String?
    let ac: String?
    var id: String { key }
    var title: String { settingMeta[key]?.title ?? key }
    var differs: Bool { battery != nil && ac != nil && battery != ac }
}

struct PowerSettingsView: View {
    @EnvironmentObject var m: PowerModel

    private var rows: [SettingRow] {
        let dis = m.snap.lidDisabled ? "1" : "0"
        return [SettingRow(key: "disablesleep", battery: dis, ac: dis)] +
            m.snap.keys.map { SettingRow(key: $0, battery: m.snap.batteryProfile[$0], ac: m.snap.acProfile[$0]) }
    }

    var body: some View {
        let onAC = m.snap.battery?.onAC ?? true
        VStack(spacing: 0) {
            Table(rows) {
                TableColumn("设置") { r in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.title)
                        Text(r.key).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .width(min: 220, ideal: 300)
                TableColumn(onAC ? "使用电池时" : "使用电池时（当前）") { r in
                    value(r.key, r.battery, active: !onAC, differs: r.differs)
                }
                .width(min: 110, ideal: 150)
                TableColumn(onAC ? "接电源时（当前）" : "接电源时") { r in
                    value(r.key, r.ac, active: onAC, differs: r.differs)
                }
                .width(min: 110, ideal: 150)
            }
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text("只读视图。命令行修改：sudo pmset -b|-c|-a <设置> <值>（-b 电池，-c 电源，-a 全部）")
                    .textSelection(.enabled)
                Spacer()
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func value(_ key: String, _ v: String?, active: Bool, differs: Bool) -> some View {
        Text(describe(key, v))
            .fontWeight(active ? .semibold : .regular)
            .foregroundStyle(active ? .primary : .secondary)
            .overlay(alignment: .trailing) {
                if differs && active {
                    Circle().fill(.orange).frame(width: 6, height: 6).offset(x: 10)
                        .help("电池与电源的设置不同")
                }
            }
    }
}

// MARK: 防睡眠进程

struct AssertionsView: View {
    @EnvironmentObject var m: PowerModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(m.snap.systemWide.filter { $0.count > 0 }) { c in
                        HStack(spacing: 4) {
                            Text(assertionTypeNames[c.name] ?? c.name)
                            Text("\(c.count)").fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.callout)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                        .help(c.name)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            Divider()
            Table(m.snap.assertions) {
                TableColumn("进程") { a in
                    HStack(spacing: 6) {
                        processIcon(a.pid)
                        Text(a.process).fontWeight(a.process == "AwakeLid" ? .semibold : .regular)
                    }
                }
                .width(min: 120, ideal: 140)
                TableColumn("PID") { a in Text(String(a.pid)).monospacedDigit().foregroundStyle(.secondary) }
                    .width(min: 44, ideal: 52, max: 70)
                TableColumn("类型") { a in Text(assertionTypeNames[a.type] ?? a.type).help(a.type) }
                    .width(min: 100, ideal: 120)
                TableColumn("持续") { a in Text(a.duration).monospacedDigit() }
                    .width(min: 66, ideal: 72, max: 90)
                TableColumn("说明") { a in
                    Text(a.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(([a.name] + a.details).joined(separator: "\n"))
                }
            }
        }
    }

    @ViewBuilder
    private func processIcon(_ pid: Int32) -> some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon).resizable().frame(width: 16, height: 16)
        } else {
            Image(systemName: "gearshape.fill").foregroundStyle(.secondary).frame(width: 16, height: 16)
        }
    }
}

// MARK: 电池

struct BatteryView: View {
    @EnvironmentObject var m: PowerModel

    var body: some View {
        if let b = m.snap.battery {
            Form {
                Section {
                    HStack(spacing: 18) {
                        Gauge(value: Double(b.percent), in: 0...100) {
                            Image(systemName: "bolt.fill")
                        } currentValueLabel: {
                            Text("\(b.percent)")
                        }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(b.percent <= 20 ? .red : (b.percent <= 40 ? .orange : .green))
                        .scaleEffect(1.25)
                        .frame(width: 70, height: 70)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(stateText(b)).font(.title3.weight(.semibold))
                            Text(remainingText(b)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                Section("健康") {
                    if let d = b.designCapacity, let mx = b.maxCapacity, d > 0 {
                        LabeledContent("最大容量", value: "\(mx * 100 / d)%")
                        LabeledContent("满充容量 / 设计容量", value: "\(mx) / \(d) mAh")
                    }
                    if let c = b.cycleCount { LabeledContent("循环次数", value: "\(c)") }
                    if let t = b.temperature { LabeledContent("温度", value: String(format: "%.1f ℃", t)) }
                }
                Section("实时") {
                    if let v = b.voltage { LabeledContent("电压", value: String(format: "%.2f V", v)) }
                    if let a = b.amperage { LabeledContent("电流", value: "\(a) mA") }
                    if let v = b.voltage, let a = b.amperage, a != 0 {
                        LabeledContent(a < 0 ? "放电功率" : "充电功率",
                                       value: String(format: "%.1f W", abs(v * Double(a) / 1000)))
                    }
                    LabeledContent("电源适配器", value: b.adapterWatts.map { "\($0) W" } ?? (b.onAC ? "已连接" : "未连接"))
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("没有电池", systemImage: "powerplug", description: Text("这台 Mac 没有检测到内置电池"))
        }
    }

    private func stateText(_ b: BatteryInfo) -> String {
        if b.charged { return "已充满" }
        if b.charging { return "正在充电" }
        return b.onAC ? "已接电源，未充电" : "使用电池"
    }

    private func remainingText(_ b: BatteryInfo) -> String {
        guard let m = b.minutesRemaining else { return b.onAC ? "电源适配器供电" : "—" }
        if m < 0 { return "正在估算剩余时间…" }
        if m == 0 { return b.onAC ? "电源适配器供电" : "—" }
        return b.charging ? "约 \(formatMinutes(m)) 后充满" : "剩余约 \(formatMinutes(m))"
    }
}
