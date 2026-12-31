import CryptoKit
import Foundation

/// New versions come from the releases on GitHub. Each is signed with a key whose other half is in Info.plist, so a changed download is not installed.
enum Update {
  private static let info: [String: Any] = Bundle.main.infoDictionary ?? [:]
  static let version = info["CFBundleShortVersionString"] as? String ?? "?", build = Int(info["CFBundleVersion"] as? String ?? "") ?? 0
  private static let base = URL(string: info["NodReleases"] as? String ?? ""), signer = Data(base64Encoded: info["NodSigner"] as? String ?? "")
  static var waiting: Release? { Store.settings.newest.flatMap { $0.build > build ? $0 : nil } }

  private static func get(_ file: String) async throws -> Data {
    guard let base else { throw Fail("This Nod was built without a place for updates.") }
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 15
    guard let (d, r) = try? await URLSession(configuration: c).data(from: base.appending(path: file)) else { throw Fail("GitHub does not answer. Try again later.", code: Code.unavailable) }
    guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw Fail("GitHub has no release of Nod there yet.", code: Code.unavailable) }
    return d
  }
  static func signed(_ data: Data, _ signature: Data) -> Bool {
    guard let signer, let key = try? Curve25519.Signing.PublicKey(rawRepresentation: signer) else { return false }
    return key.isValidSignature(signature, for: data)
  }
  @discardableResult static func check() async throws -> Release? {
    let d = try await get("version.json"), s = try await get("version.json.sig")
    guard signed(d, s) else { throw Fail("The release on GitHub does not have the right signature. Nothing was changed.") }
    let r = try JSONDecoder().decode(Release.self, from: d)
    var set = Store.settings
    (set.newest, set.looked) = (r, .now)
    Store.settings = set
    return r.build > build ? r : nil
  }
  /// Once a day, by itself.
  static func checkNowAndThen() async { if Store.test == nil, (Store.settings.looked ?? .distantPast) < .now - 86_400 { _ = try? await check() } }

  /// Puts the new version in the place of this one. What runs now goes on as it is.
  static func install() async throws -> Release? {
    guard let r = try await check() else { return nil }
    let zip = try await get("Nod.zip")
    guard SHA256.hash(data: zip).map({ String(format: "%02x", $0) }).joined() == r.sha256 else { throw Fail("The download is damaged. Nothing was changed. Try again.") }
    let own = Bundle.main.bundleURL, files = FileManager.default
    guard own.pathExtension == "app" else { throw Fail("Nod does not run from an app here.") }
    let place = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: own, create: true), file = place.appending(path: "Nod.zip")
    defer { try? files.removeItem(at: place) }
    try zip.write(to: file)
    let p = Process()
    (p.executableURL, p.arguments) = (URL(filePath: "/usr/bin/ditto"), ["-xk", file.path, place.path])
    try p.run(); p.waitUntilExit()
    let new = place.appending(path: "Nod.app"), about = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
    guard p.terminationStatus == 0, about?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, about?["CFBundleVersion"] as? String == "\(r.build)" else { throw Fail("The download is not the version it says. Nothing was changed.") }
    _ = try files.replaceItemAt(own, withItemAt: new)
    return r
  }
}
