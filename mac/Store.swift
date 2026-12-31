import AppKit
import Security

struct Fail: LocalizedError {
  let code: Int32, text: String
  init(_ text: String, code: Int32 = 1) { (self.text, self.code) = (text, code) }
  var errorDescription: String? { text }
}
/// Exit codes of Nod itself, from sysexits.h. Everything else is the command's own.
enum Code { static let usage: Int32 = 64, unavailable: Int32 = 69, noAnswer: Int32 = 75, refused: Int32 = 77 }

struct Settings: Codable {
  var port: UInt16 = 8793
  /// A command that brings the iPhone app to the front, for whoever has one (docs/OPENER.md).
  var opener = ""
  var phoneApp = "com.bigbahar.nod"
  /// The newest release that was seen, and when Nod looked.
  var newest: Release?, looked: Date?
}
struct Release: Codable, Equatable { var version: String, build: Int, sha256: String }

struct Past: Codable, Identifiable {
  enum Result: String, Codable { case approved, refused, noAnswer }
  var id = UUID(), at = Date.now, command: String, why: String? = nil, agent: String, folder: String, result: Result
  /// Where it was answered: "iPhone" or "Mac".
  var by: String?, exit: Int32?
}

enum Store {
  // Only the build for the tests can be pointed elsewhere. In the real one, a program could use that to be handed a password.
  #if TESTING
  static let test: URL? = URL(filePath: ProcessInfo.processInfo.environment["NOD_HOME"]!, directoryHint: .isDirectory)
  static let sudo = ProcessInfo.processInfo.environment["NOD_SUDO"]!
  static let mac = "Demo Mac"
  #else
  static let test: URL? = nil
  static let sudo = "/usr/bin/sudo"
  static let mac = Host.current().localizedName ?? "this Mac"
  #endif
  static let folder = test ?? .applicationSupportDirectory.appending(path: "Nod", directoryHint: .isDirectory)

  private static func load<T: Decodable>(_ file: String) -> T? { (try? Data(contentsOf: folder.appending(path: file))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
  static func write(_ data: Data, _ file: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let at = folder.appending(path: file)
    try data.write(to: at, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: at.path)
  }
  static var settings: Settings { get { load("settings.json") ?? Settings() } set { try? write(JSONEncoder().encode(newValue), "settings.json") } }
  static var history: [Past] { load("history.json") ?? [] }
  static func add(_ p: Past) { try? write(JSONEncoder().encode(Array(([p] + history.filter { $0.id != p.id }).prefix(200))), "history.json") }
  static func clearHistory() { try? FileManager.default.removeItem(at: folder.appending(path: "history.json")) }

  /// One request or pairing at a time on this Mac; the next one waits. The lock ends with the process.
  static func turn(waiting: () -> Void) async throws -> Int32 {
    try write(Data(), "lock.new"); try? FileManager.default.removeItem(at: folder.appending(path: "lock.new"))  // makes the folder
    let f = open(folder.appending(path: "lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600), end = Date.now + 2 * Ask.life
    guard f >= 0 else { throw Fail("Nod cannot write in \(folder.path).", code: Code.unavailable) }
    var told = false
    while flock(f, LOCK_EX | LOCK_NB) != 0 {
      if !told { waiting(); told = true }
      guard Date.now < end else { close(f); throw Fail("Another request stayed open. Nothing was run.", code: Code.noAnswer) }
      try await Task.sleep(for: .milliseconds(300))
    }
    return f
  }

  // MARK: the iPhone's key

  // With this key a program could ask the iPhone in Nod's name. So it is in the Keychain, where macOS gives it to Nod alone and asks before any other program may read it.
  private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Nod", kSecAttrAccount: "iPhone"]
  static func iPhone() throws -> Pairing? {
    if test != nil { return load("iphone.json") }
    var found: CFTypeRef?
    let s = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
    if s == errSecItemNotFound { return nil }
    guard s == errSecSuccess, let d = found as? Data, let p = try? JSONDecoder().decode(Pairing.self, from: d) else { throw Fail("macOS did not give Nod the key of your iPhone (code \(s)). Allow it when macOS asks, or pair the iPhone again.", code: Code.unavailable) }
    return p
  }
  static func keep(_ p: Pairing) throws {
    let d = try JSONEncoder().encode(p)
    if test != nil { return try write(d, "iphone.json") }
    try forget()
    let s = SecItemAdd(item.merging([kSecValueData: d, kSecAttrLabel: "Nod: key of your iPhone"]) { $1 } as CFDictionary, nil)
    guard s == errSecSuccess else { throw Fail("The Keychain did not take the key of your iPhone (code \(s)).") }
  }
  static func forget() throws {
    if test != nil { try? FileManager.default.removeItem(at: folder.appending(path: "iphone.json")); return }
    let s = SecItemDelete(item as CFDictionary)
    guard s == errSecSuccess || s == errSecItemNotFound else { throw Fail("The Keychain did not delete the key of your iPhone (code \(s)).") }
  }
}
