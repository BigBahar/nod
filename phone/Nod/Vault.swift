// Passwords in this iPhone's Keychain. They are in no backup, and iOS gives one out only after Face ID.
import Foundation
import LocalAuthentication
import Security

nonisolated enum VaultError: LocalizedError {
  case missing, closed(OSStatus), noFaceID(String), keychain(OSStatus)
  var errorDescription: String? {
    switch self {
    case .missing: "This password isn't on the iPhone. Type it once."
    case .closed(let code): "The iPhone didn't open this password (code \(code)). Try Face ID again. If you set up Face ID again since you saved it, type it once more."
    case .noFaceID(let why): why
    case .keychain(let code): "The iPhone's Keychain didn't accept this (code \(code)). A passcode has to be set on the iPhone."
    }
  }
}

nonisolated enum Vault {
  private static func item(_ name: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "nod", kSecAttrAccount: name] }
  private static func store(_ name: String, _ data: Data, _ protection: [CFString: Any]) throws {
    SecItemDelete(item(name) as CFDictionary)
    let status = SecItemAdd(item(name).merging(protection) { $1 }.merging([kSecValueData: data]) { $1 } as CFDictionary, nil)
    guard status == errSecSuccess else { throw VaultError.keychain(status) }
  }

  /// Only the faces known now can open it. Someone who adds a face to this iPhone gets nothing.
  static func save(_ password: String, as key: String) throws {
    guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else { throw VaultError.keychain(errSecParam) }
    try store("password:\(key)", Data(password.utf8), [kSecAttrAccessControl: access])
  }
  /// Only a clear "not found" counts as missing. Around an unlock, iOS can give other answers about a password that is there.
  static func has(_ key: String) -> Bool {
    let quiet = LAContext()
    quiet.interactionNotAllowed = true
    return SecItemCopyMatching(item("password:\(key)").merging([kSecUseAuthenticationContext: quiet]) { $1 } as CFDictionary, nil) != errSecItemNotFound
  }
  /// Face ID, then the password. nil: cancelled.
  @concurrent static func password(_ key: String, reason: String) async throws -> String? {
    let face = LAContext()
    face.localizedFallbackTitle = ""  // no way around Face ID with the iPhone's code
    do { try await face.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) } catch let e as LAError {
      switch e.code {
      case .userCancel, .appCancel, .systemCancel: return nil
      case .biometryNotEnrolled: throw VaultError.noFaceID("Set up Face ID in Settings first.")
      case .biometryNotAvailable: throw VaultError.noFaceID("Face ID is off for Nod. Turn it on in Settings > Face ID & Passcode.")
      case .biometryLockout: throw VaultError.noFaceID("Face ID is locked after too many tries. Lock the iPhone and unlock it with your code.")
      case .authenticationFailed: throw VaultError.noFaceID("Face ID didn't recognise you. Try again.")
      default: throw VaultError.noFaceID("Face ID didn't start. Try again.")
      }
    }
    var found: CFTypeRef?
    let status = SecItemCopyMatching(item("password:\(key)").merging([kSecReturnData: true, kSecUseAuthenticationContext: face]) { $1 } as CFDictionary, &found)
    if status == errSecItemNotFound { throw VaultError.missing }
    guard status == errSecSuccess, let data = found as? Data else { throw VaultError.closed(status) }
    return String(decoding: data, as: UTF8.self)
  }
  static func delete(_ key: String) { SecItemDelete(item("password:\(key)") as CFDictionary) }

  /// Without Face ID, but in no backup either: the keys of the computers, and the history, because commands can hold private things.
  static func read<T: Decodable>(_ name: String) -> T? {
    var found: CFTypeRef?
    guard SecItemCopyMatching(item(name).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let d = found as? Data else { return nil }
    return try? JSONDecoder().decode(T.self, from: d)
  }
  static func write(_ name: String, _ value: some Encodable) throws { try store(name, JSONEncoder().encode(value), [kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) }
  static func clear() { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "nod"] as CFDictionary) }
}
