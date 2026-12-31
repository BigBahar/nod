// Draws the windows with made-up requests, light and dark. Only in the build for the tests.
import SwiftUI

enum Look {
  static func draw(_ folder: String) {
    let job = try! Job(["/usr/sbin/installer", "-pkg", "/tmp/driver.pkg", "-target", "/"], folder: "/tmp")
    let ask = Request(Ask(key: "mac", label: "Password for this Mac", title: "Claude wants to run a command as administrator", detail: job.text, warning: "Other programs on this Mac can change this file before it runs: /private/tmp/driver.pkg", why: "Install the audio driver you asked for", folder: "~/Projects/demo"), agent: "Claude")
    let m = Model()
    m.phone = Pairing(name: "Demo iPhone", urls: [], key: Data())
    m.tool = true
    m.agents = ["claude": true, "codex": true]
    m.past = [
      Past(at: .now - 240, command: "/usr/sbin/installer -pkg driver.pkg -target /", agent: "Claude", folder: "/", result: .approved, by: "iPhone", exit: 0),
      Past(at: .now - 7200, command: "/bin/sh -c 'lsof -ti :80 | xargs kill'", agent: "Codex", folder: "/", result: .refused, by: "iPhone"),
      Past(at: .now - 90_000, command: "/usr/sbin/softwareupdate --install --all", agent: "Jeff", folder: "/", result: .noAnswer),
    ]
    for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      save(RequestView(request: ask), look, 520, nil, "\(folder)/request-\(name).png")
      save(MainView(model: m), look, 520, 760, "\(folder)/main-\(name).png")
    }
  }
  static func save(_ v: some View, _ look: NSAppearance.Name, _ w: Double, _ h: Double?, _ file: String) {
    let host = NSHostingView(rootView: v), window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: w, height: h ?? 400), styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: look)
    window.contentView = host
    host.frame = NSRect(x: 0, y: 0, width: w, height: h ?? host.fittingSize.height)
    window.setContentSize(host.frame.size)
    window.orderFrontRegardless()
    RunLoop.main.run(until: .now + 0.6)
    let r = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: r)
    try! r.representation(using: .png, properties: [:])!.write(to: URL(filePath: file))
    window.orderOut(nil)
  }
}
