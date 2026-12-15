// 离屏渲染各个页面为 PNG，用于 README 截图（不需要屏幕录制权限）。
// 用法：Scripts/screenshots.sh [输出目录]
import SwiftUI
import AppKit

@main struct Snap {
    @MainActor static func main() {
        let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots"
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let m = PowerModel.shared
        let pages: [(String, AnyView)] = [
            ("overview", AnyView(OverviewView())),
            ("power", AnyView(PowerSettingsView())),
            ("battery", AnyView(BatteryView())),
        ]
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        for appearance in ["light", "dark"] {
            for (name, v) in pages {
                let win = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 720, height: 600),
                                   styleMask: [.titled], backing: .buffered, defer: false)
                win.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
                let host = NSHostingView(rootView: v.environmentObject(m).frame(width: 720, height: 600))
                win.contentView = host
                win.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(1))
                let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: rep)
                let url = URL(fileURLWithPath: "\(outDir)/\(name)-\(appearance).png")
                try! rep.representation(using: .png, properties: [:])!.write(to: url)
                print("wrote \(url.path)")
                win.close()
            }
        }
        exit(0)
    }
}
