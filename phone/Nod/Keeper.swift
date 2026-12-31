import AudioToolbox
import SwiftUI
import UserNotifications

struct Computer: Codable, Identifiable, Equatable {
  var pairing: Pairing, passwords: [PasswordName]
  var id: String { pairing.id }
  func place(_ name: PasswordName) -> String { "\(id):\(name.key)" }
}
struct Answered: Codable, Identifiable {
  var id: String, title: String, detail: String, computer: String, at: Date, approved: Bool
}
struct Release: Codable, Equatable { var version: String, build: Int }
struct Waiting: Equatable, Identifiable {
  var ask: Ask, computer: Computer, url: URL
  var id: String { ask.id }
  var name: PasswordName { .init(key: ask.key, label: ask.label) }
  var place: String { computer.place(name) }
}

/// The computers, their passwords, what they ask, and the app's own updates.
@Observable final class Keeper {
  private(set) var computers: [Computer] = Vault.read("computers") ?? []
  private(set) var history: [Answered] = Vault.read("history") ?? []
  private(set) var question: Waiting?
  /// Computers whose key no longer fits.
  private(set) var strangers: Set<String> = []
  private(set) var missing: Set<String> = []
  private(set) var busy = false
  private(set) var update: Release?
  private(set) var checking = false
  private(set) var installing = false
  private(set) var checked: Bool?
  /// Whether iOS lets Nod vibrate while the iPhone is locked. nil: not known yet.
  private(set) var mayRing: Bool?
  var problem: String?
  var starts = UserDefaults.standard.object(forKey: "starts") as? Bool ?? true { didSet { UserDefaults.standard.set(starts, forKey: "starts") } }

  private var open: [String: Waiting] = [:]
  private var done: Set<String> = []
  private var called: String?  // the iPhone vibrated for this one, or it was seen
  private var faced: String?  // Face ID started by itself for this one, once
  private var askedToRing = false

  static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
  private static let build = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
  static let updates = URL(string: Bundle.main.infoDictionary?["NodUpdates"] as? String ?? "").flatMap { $0.scheme == "https" ? $0 : nil }

  init() {
    // iOS keeps the Keychain when an app is deleted. A new installation starts without old passwords.
    // Before the first unlock after a restart nothing can be read, which looks the same, so then nothing is deleted.
    if !UserDefaults.standard.bool(forKey: "installed"), UIApplication.shared.isProtectedDataAvailable { Vault.clear(); (computers, history) = ([], []); UserDefaults.standard.set(true, forKey: "installed") }
    look()
    Task { while true { if UIApplication.shared.applicationState == .background { await ring() }; try? await Task.sleep(for: .seconds(1)) } }
  }
  private func look() { missing = Set(computers.flatMap { c in c.passwords.map(c.place) }.filter { !Vault.has($0) }) }

  // MARK: while the app is open

  func watch() async {
    if computers.isEmpty { computers = Vault.read("computers") ?? [] }  // started before the first unlock
    look()
    hush()
    await withTaskGroup { all in for c in computers { all.addTask { await self.follow(c) } } }
  }
  private func follow(_ c: Computer) async {
    while !Task.isCancelled {
      do {
        let found = try await Talk.question(c.pairing)
        strangers.remove(c.id)
        take(found.map { Waiting(ask: $0.0, computer: c, url: $0.1) }, from: c.id)
      } catch { strangers.insert(c.id); take(nil, from: c.id) }
      try? await Task.sleep(for: .seconds(1))
    }
  }
  private func take(_ w: Waiting?, from id: String) {
    guard !Task.isCancelled else { return }
    open[id] = w.flatMap { done.contains($0.id) ? nil : $0 }
    let next = open.values.min { $0.ask.at < $1.ask.at }
    // While Face ID is up, or a password is being typed, the question in front stays in front.
    if next?.id != question?.id, question == nil || !open.values.contains(where: { $0.id == question?.id }) {
      problem = nil
      question = next
      if let next {
        if called != next.id { AudioServicesPlayAlertSound(kSystemSoundID_Vibrate) }
        called = next.id
        know(next.name, of: next.computer.id)
        Task { await Talk.tell("seen", next.ask, next.computer.pairing, next.url) }
      } else { hush() }
    }
    guard let q = question else { if !busy { askToRing() }; return }
    look()  // right after an unlock the first look can be too early
    // After a wrong password the saved one would only be wrong again.
    if starts, faced != q.id, !busy, q.ask.wrong != true, !missing.contains(q.place) { faced = q.id; Task { await approve(q) } }
  }
  /// The app was left. On the way back to an open request, Face ID starts again.
  func left() { faced = nil }

  func approve(_ q: Waiting) async {
    guard !busy else { return }
    (busy, problem) = (true, nil)
    defer { busy = false }
    do {
      guard let password = try await Vault.password(q.place, reason: "\(q.ask.title). \(q.computer.pairing.name) gets the password once.") else { return }
      // The app may leave right after the answer, so iOS has to ask before that.
      if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined { await mayItRing() }
      guard question == nil || question?.id == q.id, computers.contains(where: { $0.id == q.computer.id }), q.ask.fresh else { problem = "The request changed. Nothing was sent."; return }
      let home = try await Talk.answer(q.ask, password: password, q.computer.pairing, q.url)
      finish(q, approved: true)
      if home { leave() }
    } catch { look(); problem = error.localizedDescription }
  }
  func refuse(_ q: Waiting) async {
    guard !busy else { return }
    (busy, problem) = (true, nil)
    defer { busy = false }
    do { let home = try await Talk.answer(q.ask, password: nil, q.computer.pairing, q.url); finish(q, approved: false); if home { leave() } } catch { problem = error.localizedDescription }
  }
  private func finish(_ q: Waiting, approved: Bool) {
    done.insert(q.id)
    open[q.computer.id] = nil
    question = nil
    hush()
    history = Array(([Answered(id: q.id, title: q.ask.title, detail: q.ask.detail, computer: q.computer.pairing.name, at: .now, approved: approved)] + history).prefix(50))
    try? Vault.write("history", history)
  }
  func clearHistory() { history = []; Vault.delete("history"); try? Vault.write("history", history) }
  /// To the Home Screen, as with a swipe up. iOS has no public call for it; without this one the app just stays open.
  private func leave() {
    let home = NSSelectorFromString("suspend")
    if UIApplication.shared.responds(to: home) { UIApplication.shared.perform(home) }
  }

  // MARK: computers and passwords

  func pair(_ code: String) async throws {
    let (p, names) = try await Talk.pair(code, name: UIDevice.current.name)
    // The same computer again, by one of its addresses: its old key is of no use, but its passwords are still right. The name alone does not count, because two computers can share it.
    if let old = computers.firstIndex(where: { !Set($0.pairing.urls.compactMap { $0.host() }).isDisjoint(with: p.urls.compactMap { $0.host() }) && $0.passwords.map(\.key) == names.map(\.key) }) {
      var kept = p
      kept.id = computers[old].id
      try keep(computers.map { $0.id == kept.id ? Computer(pairing: kept, passwords: names) : $0 })
      strangers.remove(kept.id)
    } else { try keep(computers + [Computer(pairing: p, passwords: names)]) }
  }
  private func keep(_ all: [Computer]) throws { try Vault.write("computers", all); computers = all; look() }
  private func know(_ name: PasswordName, of id: String) {
    guard let i = computers.firstIndex(where: { $0.id == id }), !computers[i].passwords.contains(where: { $0.key == name.key }) else { return }
    var all = computers
    all[i].passwords.append(name)
    try? keep(all)
  }
  func save(_ password: String, at place: String) throws { try Vault.save(password, as: place); look() }
  func delete(_ place: String) { Vault.delete(place); look() }
  func disconnect(_ c: Computer) {
    do {
      try keep(computers.filter { $0.id != c.id })
      for p in c.passwords { Vault.delete(c.place(p)) }
      open[c.id] = nil
      if question?.computer.id == c.id { question = nil }
    } catch { problem = error.localizedDescription }
  }

  // MARK: while the iPhone is locked

  private static let calls = ["ask.0", "ask.1", "ask.2"]
  private func hush() { let c = UNUserNotificationCenter.current(); c.removePendingNotificationRequests(withIdentifiers: Self.calls); c.removeDeliveredNotifications(withIdentifiers: Self.calls) }

  /// A computer with an opener cannot open the app on a locked iPhone, but starts it in the background for a moment. It looks for the question then, and a notification makes the iPhone vibrate.
  private func ring() async {
    guard !computers.isEmpty else { return }
    var time = UIBackgroundTaskIdentifier.invalid
    let end = { UIApplication.shared.endBackgroundTask(time); time = .invalid }
    time = UIApplication.shared.beginBackgroundTask { end() }
    defer { if time != .invalid { end() } }
    for _ in 0..<4 {  // the network may need a moment after the start
      let all = computers
      let found = await withTaskGroup(of: Waiting?.self) { group in
        for c in all { group.addTask { (try? await Talk.question(c.pairing)).flatMap { $0 }.map { Waiting(ask: $0.0, computer: c, url: $0.1) } } }
        var one: Waiting?
        for await w in group { one = one ?? w }
        return one
      }
      guard UIApplication.shared.applicationState == .background else { return }
      guard let q = found else { if called != nil { hush() }; try? await Task.sleep(for: .seconds(1)); continue }
      guard called != q.id, !done.contains(q.id) else { return }
      called = q.id
      hush()
      let center = UNUserNotificationCenter.current(), may = await center.notificationSettings()
      let note = UNMutableNotificationContent()
      note.title = "\(q.computer.pairing.name) needs your approval"
      note.body = missing.contains(q.place) ? "Unlock your iPhone and open Nod. This password isn't saved here yet." : "Unlock your iPhone to see the command."
      note.sound = .default
      // Three times, because one vibration in a pocket is easy to miss. iOS sends the later ones also when the app sleeps again.
      for (id, wait) in zip(Self.calls, [0, 20, 60]) { try? await center.add(UNNotificationRequest(identifier: id, content: note, trigger: wait == 0 ? nil : UNTimeIntervalNotificationTrigger(timeInterval: Double(wait), repeats: false))) }
      if may.authorizationStatus == .authorized, may.soundSetting == .enabled { await Talk.tell("rang", q.ask, q.computer.pairing, q.url) }
      return
    }
  }
  /// iOS asks once; after that this only reads what was chosen.
  private func askToRing() { guard !askedToRing else { return }; askedToRing = true; Task { await mayItRing() } }
  private func mayItRing() async {
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    let may = await UNUserNotificationCenter.current().notificationSettings()
    mayRing = may.authorizationStatus == .authorized && may.soundSetting == .enabled
  }
  func opened() { askedToRing = false }

  // MARK: updates

  func checkForUpdate(tell: Bool = false) async {
    guard let place = Self.updates, !checking else { return }
    checking = true
    defer { checking = false }
    guard let (data, _) = try? await Talk.session.data(from: place.appending(path: "version.json")), let found = try? JSONDecoder().decode(Release.self, from: data) else { checked = false; return }
    checked = true
    update = found.build > Self.build ? found : nil
    guard tell, let update, UserDefaults.standard.integer(forKey: "told") < update.build else { return }
    UserDefaults.standard.set(update.build, forKey: "told")
    let note = UNMutableNotificationContent()
    (note.title, note.body) = ("An update for Nod is ready", "Open Nod to install it.")
    try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "update", content: note, trigger: nil))
  }
  /// iOS asks "Install?" and then waits until this app is off the screen. So the app closes itself once that question is answered.
  /// iOS does not tell what the answer was: after "Cancel" it closes too.
  func install() {
    guard let place = Self.updates, let link = URL(string: "itms-services://?action=download-manifest&url=\(place.appending(path: "manifest.plist").absoluteString)"), !installing else { return }
    installing = true
    problem = nil
    Task {
      defer { installing = false }
      guard await UIApplication.shared.open(link) else { problem = "iOS didn't start the update. Try again."; return }
      var asked = false
      for n in 0..<600 where asked || n < 200 {  // 40 seconds for the question to come, two minutes to answer it
        try? await Task.sleep(for: .milliseconds(200))
        switch UIApplication.shared.applicationState {
        case .background: return
        case .inactive: asked = true  // the question stands in front
        default: if asked { leave(); try? await Task.sleep(for: .seconds(1)); exit(0) }
        }
      }
    }
  }
}
