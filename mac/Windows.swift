import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: the request

struct RequestView: View {
  let request: Request
  @State private var password = ""
  @FocusState private var typing: Bool
  var body: some View {
    let q = request.ask
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top, spacing: 12) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44).accessibilityHidden(true)
        Text(q.title).font(.system(size: 18, weight: .bold)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).frame(minHeight: 44).accessibilityAddTraits(.isHeader)
      }
      Command(text: q.detail)
      if let why = q.why { Fact(name: "The reason \(request.agent) gave", text: why) }
      if let folder = q.folder { Fact(name: "Folder", text: folder) }
      if let w = q.warning { Trouble(text: w) }
      if q.wrong == true { Trouble(text: "That password wasn't accepted. Try again.") }
      phone
      HStack(spacing: 10) {
        SecureField("Your Mac password", text: $password, prompt: Text("Your Mac password").foregroundStyle(Color.soft)).textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Color.ink).focused($typing).onSubmit(approve)
          .padding(.horizontal, 12).frame(minHeight: 34).background(Color.well, in: .rect(cornerRadius: 10, style: .continuous))
          .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(typing ? Color.go : .rim, lineWidth: typing ? 2 : 1).allowsHitTesting(false) }
        Button("Approve", action: approve).buttonStyle(Act(kind: .go)).disabled(password.isEmpty)
        Button("Refuse") { request.settle(.refused(by: "Mac")) }.buttonStyle(Act(kind: .stop)).keyboardShortcut(.cancelAction)
      }
    }.padding(20).frame(width: 520).background(Color.paper)
  }
  private func approve() { guard !password.isEmpty else { return }; request.settle(.password(password, by: "Mac")); password = "" }
  @ViewBuilder private var phone: some View {
    switch request.phone {
    case .absent: EmptyView()
    case .asking: note("Your iPhone is asked too. If Nod doesn't open there by itself, open it.")
    case .rang: note("Your iPhone is locked and vibrates.")
    case .shown: note("Your iPhone shows this now.")
    case .trouble(let t): Trouble(text: t)
    }
  }
  private func note(_ t: String) -> some View { Label(t, systemImage: "iphone").font(.system(size: 12.5)).foregroundStyle(Color.soft) }
}

/// The window comes to the front without taking the keyboard, so nothing typed into another app lands in it.
final class RequestWindow: NSPanel, NSWindowDelegate {
  private let request: Request
  override var canBecomeKey: Bool { true }
  init(_ r: Request) {
    request = r
    super.init(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
    (title, titlebarAppearsTransparent, level, isReleasedWhenClosed, hidesOnDeactivate) = ("Nod", true, .floating, false, false)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    contentView = NSHostingView(rootView: RequestView(request: r))
    delegate = self
    center()
    orderFrontRegardless()
    NSSound(named: "Glass")?.play()
  }
  func windowWillClose(_ n: Notification) { request.settle(.refused(by: "Mac")) }
}

// MARK: the app

@Observable final class Model {
  var phone: Pairing?
  var problem: String?
  var past: [Past] = []
  var agents: [String: Bool] = [:]
  var tool = false
  var update: Release?
  var busy = false
  var said: String?
  let pairer = Pairer()
  var pairing: Task<Void, Never>?
  init() { read() }
  func read() {
    do { phone = try Store.iPhone() } catch { problem = error.localizedDescription }
    look()
  }
  /// Everything but the Keychain, which may make macOS ask.
  func look() {
    past = Store.history
    agents = Dictionary(uniqueKeysWithValues: Agent.all.map { ($0.id, Agent.connected($0.url)) })
    (tool, update) = (Tool.there, Update.waiting)
  }
  func attempt(_ work: () throws -> Void) { problem = nil; do { try work() } catch { problem = error.localizedDescription }; look() }
  func pair() { pairing?.cancel(); problem = nil; pairing = Task { await pairer.run(Store.settings); read(); pairing = nil } }
  func test() { busy = true; said = nil; problem = nil; Task { do { let p = try await Flow.test(); said = p.by.map { "It works: approved on the \($0)." } } catch { problem = error.localizedDescription }; busy = false; look() } }
  func install() {
    busy = true; problem = nil
    Task {
      do {
        guard try await Update.install() != nil else { busy = false; look(); return }
        let p = Process()  // the new one starts when this one has ended
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 $1 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        try p.run(); NSApp.terminate(nil)
      } catch { problem = error.localizedDescription; busy = false }
    }
  }
}

struct MainView: View {
  @State var model: Model
  @State private var all = false
  @State private var leaving = false
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        if let u = model.update { Panel { HStack { Text("Nod \(u.version) is ready").fontWeight(.semibold); Spacer(); Button(model.busy ? "Updating" : "Update") { model.install() }.buttonStyle(Act(kind: .go)).disabled(model.busy) } } }
        if let p = model.problem { Panel { Trouble(text: p) } }
        Heading(text: "iPhone")
        Panel { phone }
        Heading(text: "Agents").padding(.top, 6)
        Panel { agents }
        HStack { Heading(text: "Last requests"); Spacer(); if !model.past.isEmpty { Button("Clear") { Store.clearHistory(); model.look() }.buttonStyle(Act()) } }.padding(.top, 6)
        Panel { past }
        Text("Version \(Update.version)").font(.system(size: 12)).foregroundStyle(Color.soft).frame(maxWidth: .infinity).padding(.top, 4)
      }.padding(20)
    }.frame(minWidth: 460, idealWidth: 520, minHeight: 480, idealHeight: 700).background(Color.paper).foregroundStyle(Color.ink).font(.system(size: 13.5))
      .task { while Store.test == nil, !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); model.look() } }
      .task { guard Store.test == nil else { return }; await Update.checkNowAndThen(); model.look() }
  }

  @ViewBuilder private var phone: some View {
    if let code = model.pairer.code {
      Text("Open Nod on your iPhone, tap Scan the code, and point it here.").fixedSize(horizontal: false, vertical: true)
      if let picture = Self.qr(code) { Image(nsImage: picture).interpolation(.none).resizable().scaledToFit().frame(width: 220, height: 220).padding(14).background(.white, in: .rect(cornerRadius: 16, style: .continuous)).frame(maxWidth: .infinity).accessibilityLabel("Code for your iPhone") }
      Text("This code is a secret. It stops working once your iPhone has read it.").font(.system(size: 12)).foregroundStyle(Color.soft)
      Button("Cancel") { model.pairing?.cancel() }.buttonStyle(Act())
    } else if let p = model.phone {
      HStack {
        VStack(alignment: .leading, spacing: 2) { Text(p.name).fontWeight(.semibold); Text(model.said ?? "Paired. Requests go there and to this Mac.").font(.system(size: 12.5)).foregroundStyle(Color.soft) }
        Spacer()
        Button(model.busy ? "Asking" : "Try it") { model.test() }.buttonStyle(Act()).disabled(model.busy)
        if leaving {
          Button("Disconnect now") { leaving = false; model.attempt { try Store.forget() }; model.read() }.buttonStyle(Act(kind: .stop))
          Button("Keep") { leaving = false }.buttonStyle(Act())
        } else { Button("Disconnect") { leaving = true }.buttonStyle(Act(kind: .stop)) }
      }
    } else {
      Text("Approve with Face ID. Without an iPhone, you type your password on this Mac.").foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
      if let t = model.pairer.problem { Trouble(text: t) }
      Button("Pair your iPhone") { model.pair() }.buttonStyle(Act(kind: .go)).disabled(model.pairing != nil)
    }
  }
  @ViewBuilder private var agents: some View {
    if !model.tool {
      HStack { Text("Agents need the command nod.").foregroundStyle(Color.soft); Spacer(); Button("Install it") { model.attempt { try Tool.install() } }.buttonStyle(Act(kind: .go)) }
    }
    ForEach(Agent.all) { a in
      let on = model.agents[a.id] == true
      HStack {
        VStack(alignment: .leading, spacing: 2) { Text(a.name).fontWeight(.semibold); Text(on ? "Knows how to ask" : "Doesn't know Nod yet").font(.system(size: 12.5)).foregroundStyle(Color.soft) }
        Spacer()
        Button(on ? "Remove" : "Connect") { model.attempt { if on { try Agent.disconnect(a.url) } else { try Tool.install(); try Agent.connect(a.url) } } }.buttonStyle(Act()).accessibilityLabel("\(on ? "Remove" : "Connect") \(a.name)")
      }
    }
    Text("Connecting adds a short text to the agent's own instruction file.").font(.system(size: 12)).foregroundStyle(Color.soft)
  }
  @ViewBuilder private var past: some View {
    if model.past.isEmpty { Text("Nothing was asked yet.").foregroundStyle(Color.soft) }
    ForEach(model.past.prefix(all ? 200 : 5)) { p in
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: p.result == .approved ? "checkmark.circle.fill" : p.result == .refused ? "xmark.circle.fill" : "clock.fill").foregroundStyle(p.result == .approved ? Color.go : p.result == .refused ? .stop : .soft).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(p.command).font(.system(size: 12.5, design: .monospaced)).lineLimit(all ? nil : 2).textSelection(.enabled)
          Text("\(p.words), \(p.at.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(Color.soft)
        }
      }.accessibilityElement(children: .combine)
    }
    if model.past.count > 5 { Button(all ? "Show fewer" : "Show all \(model.past.count)") { all.toggle() }.buttonStyle(Act()) }
  }
  static func qr(_ text: String) -> NSImage? {
    let f = CIFilter.qrCodeGenerator()
    (f.message, f.correctionLevel) = (Data(text.utf8), "M")
    guard let i = f.outputImage, let c = CIContext().createCGImage(i, from: i.extent) else { return nil }
    return NSImage(cgImage: c, size: NSSize(width: c.width, height: c.height))
  }
}

extension Past {
  var words: String {
    switch result {
    case .approved: "\(agent), approved on the \(by ?? "Mac")" + (exit.map { $0 == 0 ? "" : ", ended with code \($0)" } ?? "")
    case .refused: "\(agent), refused on the \(by ?? "Mac")"
    case .noAnswer: "\(agent), nobody answered"
    }
  }
}

final class App: NSObject, NSApplicationDelegate {
  var window: NSWindow?
  func applicationDidFinishLaunching(_ n: Notification) {
    let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu(), edit = NSMenuItem(), more = NSMenu(title: "Edit")
    sub.addItem(withTitle: "Quit Nod", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    for (t, s, k) in [("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy), "c"), ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a")] { more.addItem(withTitle: t, action: s, keyEquivalent: k) }
    (item.submenu, edit.submenu) = (sub, more)
    menu.addItem(item); menu.addItem(edit); NSApp.mainMenu = menu
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let model = Model()
    w.title = "Nod"; w.contentView = NSHostingView(rootView: MainView(model: model)); w.isReleasedWhenClosed = false; w.center(); w.makeKeyAndOrderFront(nil)
    window = w
    NSApp.activate()
    if CommandLine.arguments.contains("--pair") { model.pair() }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}
