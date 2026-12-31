// How the computer and the iPhone talk. Described in docs/PROTOCOL.md.
import CryptoKit
import Foundation

/// One iPhone and one computer that share a key.
nonisolated struct Pairing: Codable, Equatable, Identifiable {
  var id = UUID().uuidString
  /// The other side.
  var name: String
  /// Where the computer listens. The iPhone uses the first one that answers.
  var urls: [URL]
  var key: Data

  /// nod1#http://mac.local:8793,http://100.64.0.1:8793#key
  init?(code: String) {
    let parts = code.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "#")
    guard parts.count == 3, parts[0] == "nod1", let key = Data(base64url: parts[2]), key.count == 32 else { return nil }
    let urls = parts[1].split(separator: ",").compactMap { URL(string: String($0)) }.filter { ["http", "https"].contains($0.scheme) && $0.host() != nil }
    guard !urls.isEmpty else { return nil }
    (name, self.urls, self.key) = (urls[0].host()!, urls, key)
  }
  init(name: String, urls: [URL], key: Data) { (self.name, self.urls, self.key) = (name, urls, key) }
  var code: String { "nod1#\(urls.map(\.absoluteString).joined(separator: ","))#\(key.base64url)" }
}

/// What a person is asked. `key` names the password that is needed.
nonisolated struct Ask: Codable, Equatable, Identifiable {
  static let life = 300.0  // seconds, on both sides
  var id = "", at = 0.0, pub = ""
  var key: String, label: String, title: String, detail: String, note = ""
  var warning: String?, why: String?, folder: String?
  /// The password that came last did not work.
  var wrong: Bool?
  var fresh: Bool { abs(at / 1000 - Date.now.timeIntervalSince1970) < Self.life }
}

nonisolated struct PasswordName: Codable, Equatable, Identifiable {
  var key: String, label: String
  var id: String { key }
}

nonisolated enum Wire {
  struct Box: Codable { var box: String? }
  struct Answer: Codable { var id: String, refused: Bool? = nil, pub: String? = nil, sealed: String? = nil }
  struct Answered: Codable { var ok: Bool, home: Bool }
  struct Hello: Codable { var name: String, key: String }
  struct Welcome: Codable {
    var name: String?
    var passwords: [PasswordName]
  }
  struct Damaged: Error {}

  static func newKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }
  private static func secret(_ key: Data, _ use: String) -> SymmetricKey { HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: key), info: Data(use.utf8), outputByteCount: 32) }
  private static func close(_ s: SymmetricKey, _ data: Data) throws -> String { try AES.GCM.seal(data, using: s).combined!.base64url }
  private static func open(_ s: SymmetricKey, _ box: String?) throws -> Data {
    guard let box, let data = Data(base64url: box) else { throw Damaged() }
    return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: s)
  }
  /// `use` is different for each kind of message, so none can stand in for another.
  static func seal(_ data: Data, key: Data, use: String) throws -> Box { Box(box: try close(secret(key, use), data)) }
  static func open(_ box: Box, key: Data, use: String) throws -> Data { try open(secret(key, use), box.box) }

  /// The password is sealed once more with keys that exist only for this question. Who learns the pairing key later still cannot read it.
  private static func once(_ own: P256.KeyAgreement.PrivateKey, _ other: String, _ key: Data, _ id: String) throws -> SymmetricKey {
    guard let raw = Data(base64Encoded: other) else { throw Damaged() }
    return try own.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: raw)).hkdfDerivedSymmetricKey(using: SHA256.self, salt: key, sharedInfo: Data("nod password \(id)".utf8), outputByteCount: 32)
  }
  static func answer(_ q: Ask, password: String?, key: Data) throws -> Box {
    var a = Answer(id: q.id)
    if let password {
      let own = P256.KeyAgreement.PrivateKey()
      (a.pub, a.sealed) = (own.publicKey.x963Representation.base64EncodedString(), try close(once(own, q.pub, key, q.id), Data(password.utf8)))
    } else { a.refused = true }
    return try seal(JSONEncoder().encode(a), key: key, use: "nod answer")
  }
  /// nil: refused.
  static func password(from box: Box, id: String, own: P256.KeyAgreement.PrivateKey, key: Data) throws -> String? {
    let a = try JSONDecoder().decode(Answer.self, from: open(box, key: key, use: "nod answer"))
    guard a.id == id else { throw Damaged() }
    if a.refused == true { return nil }
    guard let pub = a.pub, case let text = String(decoding: try open(once(own, pub, key, id), a.sealed), as: UTF8.self), !text.isEmpty, !text.contains(where: { $0.isNewline || $0 == "\0" }) else { throw Damaged() }
    return text
  }
}

nonisolated extension Data {
  init?(base64url s: String) {
    let t = s.replacing("-", with: "+").replacing("_", with: "/")
    self.init(base64Encoded: t + String(repeating: "=", count: (4 - t.count % 4) % 4))
  }
  var base64url: String { base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }
}
