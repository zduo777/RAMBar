import Cocoa

// MARK: - 内存数据（公式对齐活动监视器：已用 = App内存 + 联动内存 + 压缩内存）
func vmMemory() -> (app: Double, wired: Double, compressed: Double, used: Double, total: Double) {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let kr = withUnsafeMutablePointer(to: &stats) { ptr -> kern_return_t in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { iptr in
            host_statistics64(mach_host_self(), HOST_VM_INFO64, iptr, &count)
        }
    }
    var pageSize: vm_size_t = 0
    host_page_size(mach_host_self(), &pageSize)
    let pg = Double(pageSize)
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    guard kr == KERN_SUCCESS else { return (0, 0, 0, 0, total) }
    let app = (Double(stats.internal_page_count) - Double(stats.purgeable_count)) * pg
    let wired = Double(stats.wire_count) * pg
    let compressed = Double(stats.compressor_page_count) * pg
    return (app, wired, compressed, app + wired + compressed, total)
}

func swapUsage() -> (used: Double, total: Double)? {
    var xsw = xsw_usage()
    var size = MemoryLayout<xsw_usage>.stride
    guard sysctlbyname("vm.swapusage", &xsw, &size, nil, 0) == 0 else { return nil }
    return (Double(xsw.xsu_used), Double(xsw.xsu_total))
}

func gb(_ bytes: Double) -> String { String(format: "%.2f GB", bytes / 1_073_741_824) }

// MARK: - 诊断日志（存在 /tmp/rambar-geom.enable 时才写 /tmp/rambar-geom.log）
// 用于排查菜单栏图标被 Thaw/Ice 之类管理工具挪走的情况：记录自身状态项窗口的真实位置。
enum GeomLog {
    static let enablePath = "/tmp/rambar-geom.enable"
    static let logPath = "/tmp/rambar-geom.log"
    static var enabled: Bool { FileManager.default.fileExists(atPath: enablePath) }

    static func append(_ text: String) {
        guard enabled else { return }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = stamp + " " + text + "\n"
        guard let data = line.data(using: .utf8) else { return }
        let url = URL(fileURLWithPath: logPath)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    /// 直接问 WindowServer：本进程是否有处于状态栏层（layer 25）的窗口、它是否真在屏上、
    /// 以及 alpha。被系统/管理器隐藏的状态项会表现为 isOnscreen=false，即使 NSWindow 自认可见。
    static func serverStatusWindows() -> String {
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return "server=n/a"
        }
        var found: [String] = []
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int, owner == Int(pid) else { continue }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            guard layer >= 20 else { continue }
            let on = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? -1
            let bounds = (info[kCGWindowBounds as String] as? [String: Any]).map { b in
                String(format: "%.0f,%.0f,%.0fx%.0f",
                       (b["X"] as? Double) ?? 0, (b["Y"] as? Double) ?? 0,
                       (b["Width"] as? Double) ?? 0, (b["Height"] as? Double) ?? 0)
            } ?? "?"
            found.append(String(format: "layer=%d isOnscreen=%@ alpha=%.2f bounds=%@",
                                layer, on ? "true" : "false", alpha, bounds))
        }
        return found.isEmpty ? "server=noStatusWindow"
                             : "server=[" + found.joined(separator: "; ") + "]"
    }

    static func snapshot(_ item: NSStatusItem) -> String {
        var parts: [String] = ["isVisible=\(item.isVisible)"]
        if let image = item.button?.image {
            parts.append(String(format: "image=%.0fx%.0f template=%@",
                                image.size.width, image.size.height,
                                image.isTemplate ? "true" : "false"))
        } else {
            parts.append("image=nil")
        }
        if let window = item.button?.window {
            let f = window.frame
            parts.append(String(format: "window#=%d frame=%.1f,%.1f,%.1fx%.1f",
                                window.windowNumber, f.origin.x, f.origin.y, f.width, f.height))
            parts.append("windowVisible=\(window.isVisible)")
            parts.append("occluded=\(window.occlusionState.contains(.visible) ? "no" : "yes")")
            parts.append("screen=\(window.screen?.localizedName ?? "nil")")
            parts.append("offScreenRight=\(f.minX >= (window.screen?.frame.maxX ?? .infinity) ? "yes" : "no")")
            parts.append("offScreenLeft=\(f.maxX <= 0 ? "yes" : "no")")
        } else {
            parts.append("window=nil")
        }
        parts.append("button=\(item.button == nil ? "nil" : "ok")")
        let screens = NSScreen.screens.map { s -> String in
            let fr = s.frame, vis = s.visibleFrame
            return String(format: "%@[frame=%.0f,%.0f,%.0fx%.0f visible=%.0f,%.0f,%.0fx%.0f]",
                          s.localizedName, fr.origin.x, fr.origin.y, fr.width, fr.height,
                          vis.origin.x, vis.origin.y, vis.width, vis.height)
        }.joined(separator: " ")
        parts.append("screens=\(screens)")
        parts.append(serverStatusWindows())
        return "RAMBAR-GEOM " + parts.joined(separator: " ")
    }
}

// MARK: - 状态栏图标
enum BarIcon {
    static let width: CGFloat = 34
    static let height: CGFloat = 22

    // 两行排版参数
    static let pctSize: CGFloat = 11.5
    static let memSize: CGFloat = 9.2
    static let memTracking: CGFloat = 0.6
    static let topMargin: CGFloat = 3.0
    static let bottomMargin: CGFloat = 2.2

    static var pctFont: NSFont { .monospacedDigitSystemFont(ofSize: pctSize, weight: .bold) }
    static var memFont: NSFont { .systemFont(ofSize: memSize, weight: .semibold) }

    /// 一行文字 + 它的真实墨迹范围（CoreText 字形边界，不含行距）。
    /// 直接拿 CTLine 在图标上下文里画，避免位图缩放把笔画糊浅。
    struct TextLine {
        let line: CTLine
        let ink: CGRect
    }

    static func makeLine(_ s: String, font: NSFont, color: NSColor,
                         kern: CGFloat = 0) -> TextLine {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if kern != 0 { attrs[.kern] = kern }
        let attr = NSAttributedString(string: s, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attr)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return TextLine(line: line, ink: ink)
    }

    /// 常态是模板图（只吃 alpha，颜色跟随菜单栏明暗）；≥85% 换成红色非模板图。
    /// 文字在绘制回调里用 CoreText 现画，菜单栏每帧按真实分辨率栅格化，粗细保持稳定。
    static func make(pctText: String, alert: Bool) -> NSImage {
        let size = NSSize(width: width, height: height)

        let pctColor: NSColor = alert ? .systemRed : .white
        let memColor: NSColor = alert
            ? NSColor.secondaryLabelColor        // 动态色，绘制时按当前外观解析
            : NSColor.white.withAlphaComponent(0.78)
        let pct = makeLine(pctText, font: pctFont, color: pctColor)
        let mem = makeLine("MEM", font: memFont, color: memColor, kern: memTracking)

        let img = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            func draw(_ l: TextLine, inkBottom: CGFloat) {
                let x = size.width / 2 - l.ink.midX
                let y = inkBottom - l.ink.minY
                ctx.saveGState()
                ctx.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(l.line, ctx)
                ctx.restoreGState()
            }

            draw(pct, inkBottom: size.height - topMargin - pct.ink.height)
            draw(mem, inkBottom: bottomMargin)
            return true
        }
        img.isTemplate = !alert
        return img
    }
}

// MARK: - App
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var timer: Timer?
    var lastPctText = "0%"
    var lastAlert = false
    var headItem: NSMenuItem!
    var valueItems: [NSMenuItem] = []
    var swapItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: BarIcon.width)
        // 固定的 autosave 名：不给名字时 AppKit 用位置型默认名（Item-0），
        // 菜单栏管理工具（Ice / Thaw）会把它当成“每次都新出现”的项而塞进隐藏区。
        statusItem.autosaveName = "RAMBar"
        statusItem.behavior = .removalAllowed
        buildMenu()
        refresh()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // 菜单只建一次，之后只改标题，避免每 5 秒重建 NSMenu 抬高 footprint
    func buildMenu() {
        let menu = NSMenu()
        headItem = NSMenuItem(title: "内存已用", action: nil, keyEquivalent: "")
        headItem.isEnabled = false
        menu.addItem(headItem)
        for label in ["已用总计", "App 内存", "联动内存", "压缩内存", "物理内存"] {
            let i = NSMenuItem(title: label, action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
            valueItems.append(i)
        }
        swapItem = NSMenuItem(title: "交换区", action: nil, keyEquivalent: "")
        swapItem.isEnabled = false
        menu.addItem(swapItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 RAMBar",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusItem.menu = menu
    }

    func renderIcon() {
        statusItem.button?.image = BarIcon.make(pctText: lastPctText, alert: lastAlert)
    }

    func refresh() {
        let m = vmMemory()
        let pct = m.total > 0 ? m.used / m.total * 100 : 0
        let pctText = String(format: "%.0f%%", pct)
        let alert = pct >= 85

        if pctText != lastPctText || alert != lastAlert {
            lastPctText = pctText
            lastAlert = alert
            renderIcon()
        }

        statusItem.button?.toolTip = String(
            format: "已用 %@ / %@  (%.0f%%)", gb(m.used), gb(m.total), pct)

        headItem.title = String(format: "内存已用 %.0f%%", pct)
        let values = [gb(m.used), gb(m.app), gb(m.wired), gb(m.compressed), gb(m.total)]
        let labels = ["已用总计", "App 内存", "联动内存", "压缩内存", "物理内存"]
        for (i, item) in valueItems.enumerated() where i < values.count {
            item.title = "\(labels[i])：\(values[i])"
        }
        if let s = swapUsage() {
            swapItem.title = "交换区：\(gb(s.used)) / \(gb(s.total))"
        } else {
            swapItem.title = "交换区：不可用"
        }

        GeomLog.append(GeomLog.snapshot(statusItem))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
