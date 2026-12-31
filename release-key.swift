// The key that signs releases. swift release-key.swift FILE         makes it if it is not there, prints the public half
//                             swift release-key.swift FILE WHAT    prints the signature of the file WHAT, in base64
import CryptoKit
import Foundation
let args = CommandLine.arguments, file = URL(filePath: args[1])
if !FileManager.default.fileExists(atPath: file.path) {
  guard FileManager.default.createFile(atPath: file.path, contents: Curve25519.Signing.PrivateKey().rawRepresentation, attributes: [.posixPermissions: 0o600]) else { fatalError("cannot write \(file.path)") }
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: file))
print(args.count > 2 ? try key.signature(for: Data(contentsOf: URL(filePath: args[2]))).base64EncodedString() : key.publicKey.rawRepresentation.base64EncodedString())
