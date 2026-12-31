import AppKit

/// From the question to the end of the command.
enum Flow {
  static func ask(_ job: Job, title: String, agent: String, why: String?, tell: @escaping (String) -> Void) async throws -> (password: String, by: String) {
    let settings = Store.settings, screen = Store.test == nil && CGSessionCopyCurrentDictionary() != nil
    var phone: Pairing?
    do { phone = try Store.iPhone() } catch { tell(error.localizedDescription) }
    guard phone != nil || screen else { throw Fail("No iPhone is paired and nobody is signed in on this Mac's screen, so nobody can be asked.", code: Code.unavailable) }
    let lock = try await Store.turn { tell("Another request is open. This one comes after it.") }
    defer { close(lock) }
    func note(_ r: Past.Result, _ by: String?) { Store.add(Past(command: job.text, why: why, agent: agent, folder: job.folder, result: r, by: by)) }
    for turn in 0..<3 {
      let r = Request(Ask(key: Pairer.password.key, label: Pairer.password.label, title: title, detail: job.text, warning: job.warnings.isEmpty ? nil : job.warnings.joined(separator: "\n"), why: why, folder: job.folder, wrong: turn > 0 ? true : nil), agent: agent)
      let window = screen ? RequestWindow(r) : nil
      defer { window?.delegate = nil; window?.close() }
      switch await r.wait(phone: phone, settings: settings, tell: tell) {
      case .none: note(.noAnswer, nil); throw Fail("Nobody answered in five minutes. Nothing was run.", code: Code.noAnswer)
      case .refused(let by): note(.refused, by); throw Fail("Refused on the \(by). Nothing was run.", code: Code.refused)
      case .password(let p, let by):
        window?.orderOut(nil)
        if try await Sudo.accepts(p) { return (p, by) }
        tell("sudo did not accept the password from the \(by).")
      }
    }
    note(.refused, nil)
    throw Fail("sudo did not accept the password three times, or this account is no administrator. Nothing was run.", code: Code.refused)
  }

  static func run(_ job: Job, agent: String, why: String?, capture: Bool, title: String? = nil, tell: @escaping (String) -> Void) async throws -> (Sudo.Out, Past) {
    let (password, by) = try await ask(job, title: title ?? "\(agent) wants to run a command as administrator", agent: agent, why: why, tell: tell)
    tell("Approved on the \(by).")
    // Written before it runs, because the command may end this Mac's session.
    var past = Past(command: job.text, why: why, agent: agent, folder: job.folder, result: .approved, by: by)
    Store.add(past)
    let out = try await Sudo.run(password, job, capture: capture)
    past.exit = out.code
    Store.add(past)
    return (out, past)
  }
  static func test() async throws -> Past { try await run(Job(["/usr/bin/id", "-u"], folder: "/"), agent: "Nod", why: "A test. It only shows who runs it and changes nothing.", capture: true, title: "Test: administrator rights on this Mac") { _ in }.1 }
}

@main enum Main {
  static let help = """
  nod: run a command as administrator after the user approves it with Face ID on their iPhone, or their password on this Mac

    nod run [--why TEXT] [--agent NAME] [--json] -- COMMAND …   ask, then run it; its output and exit code come back
    nod test                     ask for a harmless command, to see that everything works
    nod pair                     show the code that pairs an iPhone, in the app
    nod unpair                   forget the iPhone
    nod connect AGENT…           teach claude, codex, antigravity, all, or --file PATH (any instruction file)
    nod disconnect AGENT…        take that text out again
    nod instructions             print that text
    nod history [--clear]        the last 200 requests
    nod settings [NAME VALUE]    port, opener, phone-app
    nod update [--check]         install the newest version, or only look for it
    nod status                   version, iPhone, agents, update

  Every command takes --json. Nothing here can approve a request: only a person can.
  Exit codes of nod itself: 64 wrong use, 69 not possible now, 75 nobody answered, 77 refused. Otherwise the command's own;
  a line that starts with "nod:" on stderr says when it is Nod's.

  Examples:
    nod run --why "Install the driver" -- installer -pkg driver.pkg -target /
    nod run --why "Free port 80" -- sh -c 'lsof -ti :80 | xargs kill'
    nod connect claude codex
    nod disconnect codex
    nod settings opener "ssh mybox iphone"
    nod history --json
  """
  /// The lines of the help that speak of one command.
  static func about(_ name: String) -> String {
    let lines = help.split(separator: "\n", omittingEmptySubsequences: false).map(String.init), cut = lines.firstIndex(of: "Examples:")!
    let own = lines[..<cut].filter { $0.hasPrefix("  nod \(name) ") || $0.contains("nod \(name),") }, shown = lines[cut...].filter { $0.contains("nod \(name)") }
    return own.isEmpty ? help : (own + ["", "Example:"] + (shown.isEmpty ? ["  nod \(name)"] : shown) + ["", "--json prints JSON. Exit codes: 64 wrong use, 69 not possible now, 75 nobody answered, 77 refused. All commands: nod help"]).joined(separator: "\n")
  }
  static var json = false
  static func err(_ t: String) { FileHandle.standardError.write(Data("nod: \(t)\n".utf8)) }
  static func say(_ text: String, _ v: Any) {
    if json { print(String(decoding: (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)) } else { print(text) }
  }
  static func plain(_ v: some Encodable) -> Any { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return (try? e.encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull() }

  static func main() {
    signal(SIGPIPE, SIG_IGN)
    let args = Array(CommandLine.arguments.dropFirst()), app = NSApplication.shared
    // macOS itself starts an app with arguments such as -NSDocumentRevisionsDebugMode YES.
    guard let first = args.first, first != "--pair", !first.hasPrefix("-") || first.hasPrefix("--") || first == "-h" else {
      let d = App()
      app.setActivationPolicy(.regular); app.delegate = d
      return withExtendedLifetime(d) { app.run() }
    }
    app.setActivationPolicy(.accessory)
    #if TESTING
    if first == "look" { return Look.draw(args[1]) }
    #endif
    // Ctrl-C and the end of the terminal: the question goes away with this process. A command that already runs belongs to root, which lets nobody else stop it.
    let stops = [SIGINT, SIGTERM, SIGHUP].map { s in signal(s, SIG_IGN); let d = DispatchSource.makeSignalSource(signal: s, queue: .main); d.setEventHandler { Darwin.exit(128 + s) }; d.resume(); return d }
    Task {
      do { let code = try await first == "--json" && args.count > 1 ? command(args[1], args.dropFirst(2) + ["--json"]) : command(first, Array(args.dropFirst())); fflush(stdout); exit(code) } catch {
        if json { FileHandle.standardError.write(((try? JSONSerialization.data(withJSONObject: ["error": error.localizedDescription])) ?? Data()) + Data("\n".utf8)) } else { err(error.localizedDescription) }
        exit((error as? Fail)?.code ?? 1)
      }
    }
    withExtendedLifetime(stops) { app.run() }
  }

  static func command(_ name: String, _ given: [String]) async throws -> Int32 {
    let cut = given.firstIndex(of: "--") ?? given.endIndex
    var own = Array(given[..<cut])
    if ["help", "--help", "-h"].contains(name) || own.contains("--help") || own.contains("-h") { print(own.isEmpty || name.hasPrefix("-") ? help : about(name)); return 0 }
    func flag(_ f: String) -> Bool { guard let i = own.firstIndex(of: f) else { return false }; own.remove(at: i); return true }
    func value(_ f: String) throws -> String? { guard let i = own.firstIndex(of: f) else { return nil }; guard i + 1 < own.count else { throw Fail("\(f) needs a value.", code: Code.usage) }; defer { own.removeSubrange(i...(i + 1)) }; return own[i + 1] }
    func none() throws { if let odd = own.first { throw Fail("Unknown: \(Job.visible(odd)). See nod --help", code: Code.usage) } }
    json = flag("--json")
    let tell: (String) -> Void = { err($0) }

    switch name {
    case "run":
      guard cut < given.endIndex else { throw Fail("Put -- before the command. Example: nod run --why \"See who I am\" -- id -u", code: Code.usage) }
      let why = try value("--why").map { String(Job.visible($0).prefix(500)) }, said = try value("--agent").map { String(Job.visible($0).prefix(40)) }
      try none()
      let look = Task { await Update.checkNowAndThen() }
      defer { look.cancel() }
      let (out, past) = try await Flow.run(Job(Array(given[cut...].dropFirst())), agent: Agent.above() ?? said ?? "A program", why: why, capture: json, tell: tell)
      if json { say("", ["approved": true, "by": past.by ?? "", "exit": Int(out.code), "stdout": String(decoding: out.out, as: UTF8.self), "stderr": String(decoding: out.err, as: UTF8.self)]) }
      return out.code
    case "test":
      try none()
      let p = try await Flow.run(Job(["/usr/bin/id", "-u"], folder: "/"), agent: "Nod", why: "A test. It only shows who runs it and changes nothing.", capture: true, title: "Test: administrator rights on this Mac", tell: tell)
      guard String(decoding: p.0.out, as: UTF8.self) == "0\n" else { throw Fail("The command ran, but not as administrator.") }
      say("It works. Approved on the \(p.1.by ?? "Mac").", ["ok": true, "by": p.1.by ?? ""])
    case "pair":
      try none()
      if Store.test != nil {  // the tests have no camera
        let p = Pairer(), run = Task { await p.run(Store.settings) }
        while p.code == nil, p.problem == nil { try await Task.sleep(for: .milliseconds(50)) }
        if let c = p.code { print(c); fflush(stdout) }
        await run.value
        guard let n = p.paired else { throw Fail(p.problem ?? "Not paired.") }
        say("Paired with \(n).", ["paired": n])
      } else {
        let p = Process()
        (p.executableURL, p.arguments) = (URL(filePath: "/usr/bin/open"), ["-n", Bundle.main.bundlePath, "--args", "--pair"])
        try p.run(); p.waitUntilExit()
        say("The code is in Nod's window. It is a secret, so it is not printed here.", ["opened": p.terminationStatus == 0])
      }
    case "unpair":
      try none(); try Store.forget()
      say("The iPhone is no longer asked. To delete the password there, disconnect this Mac in the app.", ["paired": false])
    case "connect", "disconnect":
      var files: [(String, URL)] = []
      while let f = try value("--file") { files.append((f, URL(filePath: f))) }
      for n in own { if n == "all" { files += Agent.all.map { ($0.name, $0.url) } } else if let a = Agent.all.first(where: { $0.id == n }) { files.append((a.name, a.url)) } else { throw Fail("Unknown agent: \(Job.visible(n)). Known: claude, codex, antigravity, all. For another one: --file PATH", code: Code.usage) } }
      guard !files.isEmpty else { throw Fail("Say which agent: claude, codex, antigravity, all, or --file PATH", code: Code.usage) }
      if name == "connect" { try Tool.install() }
      for (_, f) in files { if name == "connect" { try Agent.connect(f) } else { try Agent.disconnect(f) } }
      say(files.map { "\($0.0): \(name)ed (\($0.1.path))" }.joined(separator: "\n"), ["files": files.map(\.1.path), "connected": name == "connect"])
    case "instructions": try none(); say(Agent.text, ["text": Agent.text])
    case "history":
      if flag("--clear") { try none(); Store.clearHistory(); say("Cleared.", ["cleared": true]); break }
      try none()
      let h = Store.history
      say(h.isEmpty ? "Nothing was asked yet." : h.map { "\($0.at.formatted(date: .abbreviated, time: .shortened))  \($0.words)\n  \($0.command)" }.joined(separator: "\n"), h.map(plain))
    case "settings":
      var s = Store.settings
      if own.count == 2 {
        switch own[0] {
        case "port": guard let p = UInt16(own[1]), p > 1023 else { throw Fail("The port is a number from 1024 to 65535.", code: Code.usage) }; s.port = p; err("Pair the iPhone again, so that it knows the new port.")
        case "opener": s.opener = own[1]
        case "phone-app": s.phoneApp = own[1]
        default: throw Fail("Unknown setting: \(Job.visible(own[0])). Known: port, opener, phone-app", code: Code.usage)
        }
        Store.settings = s
      } else if !own.isEmpty { throw Fail("Give a name and a value: nod settings port 8793", code: Code.usage) }
      say("port       \(s.port)\nopener     \(s.opener.isEmpty ? "(none)" : s.opener)\nphone-app  \(s.phoneApp)", ["port": Int(s.port), "opener": s.opener, "phone-app": s.phoneApp])
    case "update":
      let only = flag("--check"); try none()
      if only { let r = try await Update.check(); say(r.map { "Nod \($0.version) is ready. Install it: nod update" } ?? "Nod \(Update.version) is the newest version.", ["version": Update.version, "update": r?.version ?? NSNull() as Any]) } else {
        let r = try await Update.install()
        say(r.map { "Updated to \($0.version). macOS may ask once whether the new version may use the key of your iPhone: choose Always Allow." } ?? "Nod \(Update.version) is the newest version.", ["updated": r != nil, "version": r?.version ?? Update.version])
      }
    case "status":
      try none()
      let phone = try Store.iPhone(), on = Agent.all.filter { Agent.connected($0.url) }, u = Update.waiting
      say("""
      Nod \(Update.version)\(u.map { ". Version \($0.version) is ready: nod update" } ?? "")
      iPhone: \(phone.map { "paired with \($0.name)" } ?? "none. You approve with your password on this Mac. Pair one: nod pair")
      Agents: \(on.isEmpty ? "none. Teach one: nod connect claude" : on.map(\.name).joined(separator: ", "))
      """, ["version": Update.version, "update": u?.version ?? NSNull(), "iphone": phone?.name ?? NSNull(), "agents": on.map(\.id), "command": Tool.there])
    default: throw Fail("Unknown command: \(Job.visible(name)). See nod --help", code: Code.usage)
    }
    return 0
  }
}
