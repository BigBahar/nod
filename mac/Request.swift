import CryptoKit
import Foundation
import Observation

/// One question, on the iPhone and in a window on this Mac at the same time. The first answer counts.
@Observable final class Request {
  enum Answer { case password(String, by: String), refused(by: String), none }
  enum Phone { case absent, asking, rang, shown, trouble(String) }
  let ask: Ask, agent: String
  private(set) var phone = Phone.absent
  private(set) var answer: Answer?
  @ObservationIgnored private var done: CheckedContinuation<Answer, Never>?

  init(_ ask: Ask, agent: String) { (self.ask, self.agent) = (ask, agent) }

  func settle(_ a: Answer) {
    guard answer == nil else { return }
    answer = a
    done?.resume(returning: a)
    done = nil
  }

  /// `tell`: how it goes on the iPhone.
  func wait(phone p: Pairing?, settings: Settings, tell: @escaping (String) -> Void) async -> Answer {
    var q = ask
    let own = P256.KeyAgreement.PrivateKey()
    (q.id, q.at, q.pub) = (Wire.newKey().prefix(8).base64url, Date.now.timeIntervalSince1970 * 1000, own.publicKey.x963Representation.base64EncodedString())
    var door: Door?, opener: Opener?
    if let p {
      phone = .asking
      let o = Opener(settings), id = q.id, box = try? Wire.seal(JSONEncoder().encode(q), key: p.key, use: "nod ask")
      func same(_ b: Wire.Box, _ use: String) throws { guard try Wire.open(b, key: p.key, use: use) == Data(id.utf8) else { throw Wire.Damaged() } }
      do {
        let d = try Door(port: settings.port, [
          "GET /ask": { _ in self.answer == nil ? box ?? .init() : .init() },
          "POST /seen": { b in
            try same(b, "nod seen")
            o.shown = true
            if case .shown = self.phone {} else { self.phone = .shown; tell("\(p.name) shows it now.") }
            return Wire.Answered(ok: true, home: false)
          },
          // The iPhone is locked. The app runs in the background and made it vibrate.
          "POST /rang": { b in
            try same(b, "nod rang")
            o.rang = true
            if case .asking = self.phone { self.phone = .rang; tell("\(p.name) is locked and vibrates.") }
            return Wire.Answered(ok: true, home: false)
          },
          "POST /answer": { b in
            guard self.answer == nil else { throw Wire.Damaged() }
            let password = try Wire.password(from: b, id: id, own: own, key: p.key)
            let home = o.end(answered: true)
            self.settle(password.map { .password($0, by: "iPhone") } ?? .refused(by: "iPhone"))
            return Wire.Answered(ok: true, home: home)
          },
        ])
        try await d.open()
        (door, opener) = (d, o)
        o.start()
      } catch { phone = .trouble("Your iPhone can't be asked: port \(settings.port) is not free."); tell("The iPhone cannot be asked: port \(settings.port) is not free.") }
    }
    let late = Task { try await Task.sleep(for: .seconds(Ask.life)); settle(.none) }
    let a = await withCheckedContinuation { (c: CheckedContinuation<Answer, Never>) in if let answer { c.resume(returning: answer) } else { done = c } }
    late.cancel()
    _ = opener?.end(answered: false)
    door?.close()
    return a
  }
}

/// Brings the iPhone app to the front with the command from the settings, if there is one. docs/OPENER.md says how they talk.
final class Opener {
  var rang = false, shown = false
  private let settings: Settings
  private var tool: Process?, input: FileHandle?, over = false, moved = false, before: String?, rest = Data()
  init(_ s: Settings) { settings = s }

  func start() {
    guard !settings.opener.isEmpty, !over, !shown else { return }
    let p = Process(), into = Pipe(), from = Pipe()
    p.executableURL = URL(filePath: "/bin/sh")
    p.arguments = ["-c", "exec \(settings.opener) \"$@\"", "sh", "apps", "open", settings.phoneApp, "--hold", "--json"]
    (p.standardInput, p.standardOutput, p.standardError) = (into, from, FileHandle.nullDevice)
    from.fileHandleForReading.readabilityHandler = { f in
      let d = f.availableData
      if d.isEmpty { f.readabilityHandler = nil } else { Task { @MainActor in self.hear(d) } }
    }
    p.terminationHandler = { _ in Task { @MainActor in try? await Task.sleep(for: .seconds(2)); self.start() } }
    guard (try? p.run()) != nil else { return }
    (tool, input, rest) = (p, into.fileHandleForWriting, Data())
  }
  private func hear(_ d: Data) {
    rest += d
    while let end = rest.firstIndex(of: 10) {
      let line = rest[rest.startIndex..<end]
      rest = Data(rest[(end + 1)...])
      guard let said = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
      // The app was there already but did not get to run.
      if said["woken"] as? Bool == true { Task { try? await Task.sleep(for: .seconds(6)); if !rang, !shown, !over { say("wake") } } }
      if let app = said["opened"], !(app is NSNull), app as? Bool != false, said["already"] as? Bool != true { moved = true; before = before ?? said["from"] as? String }
    }
  }
  private func say(_ text: String) { try? input?.write(contentsOf: Data("\(text)\n".utf8)) }

  /// True: no app was in front before, so Nod itself makes way for the Home Screen.
  func end(answered: Bool) -> Bool {
    guard !over else { return false }
    over = true
    if answered, let before, before.wholeMatch(of: /[\w.-]+/) != nil { say("back \(before)") }
    try? input?.close()
    return moved && before == nil
  }
}

/// Waits until an iPhone has read the code.
@Observable final class Pairer {
  private(set) var code: String?
  private(set) var paired: String?
  private(set) var problem: String?
  @ObservationIgnored private var door: Door?

  /// What the iPhone keeps for this Mac.
  static let password = PasswordName(key: "mac", label: "Password for \(Store.mac)")

  func run(_ settings: Settings) async {
    (code, paired, problem) = (nil, nil, nil)
    var first = Pairing(name: "", urls: Net.urls(port: settings.port), key: Wire.newKey())
    guard !first.urls.isEmpty else { problem = "This Mac is on no network."; return }
    do {
      let lock = try await Store.turn {}
      defer { Darwin.close(lock) }
      try Task.checkCancellation()
      let d = try Door(port: settings.port, ["POST /paired": { box in
        let hello = try JSONDecoder().decode(Wire.Hello.self, from: Wire.open(box, key: first.key, use: "nod pair"))
        // The key for everything later comes from the iPhone, so the code that was on the screen opens nothing afterwards.
        guard let key = Data(base64url: hello.key), key.count == 32, self.paired == nil else { throw Wire.Damaged() }
        let seen = first.key, name = String(Job.visible(hello.name).prefix(60))
        (first.key, first.name) = (key, name.isEmpty ? "iPhone" : name)
        do { try Store.keep(first) } catch { first.key = seen; self.problem = error.localizedDescription; throw error }
        self.paired = first.name
        return try Wire.seal(JSONEncoder().encode(Wire.Welcome(name: Store.mac, passwords: [Self.password])), key: seen, use: "nod paired")
      }])
      try await d.open()
      defer { d.close(); code = nil }
      code = first.code
      let end = Date.now + 600
      while paired == nil, problem == nil { try await Task.sleep(for: .milliseconds(200)); if Date.now > end { problem = "No iPhone answered in ten minutes."; return } }
    } catch is CancellationError {} catch { problem = error is Fail ? error.localizedDescription : "Port \(settings.port) is not free on this Mac." }
  }
}
