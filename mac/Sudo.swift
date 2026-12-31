import Foundation
import Synchronization

/// A command exactly as it will run. What is shown and what runs come from this one value.
struct Job {
  let argv: [String], folder: String
  /// Programs are looked for here and nowhere else, so nobody can put another one in front.
  static let path = "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin:/opt/homebrew/sbin"

  init(_ words: [String], folder: String = FileManager.default.currentDirectoryPath) throws {
    guard let first = words.first, !first.isEmpty else { throw Fail("Give a command after --. Example: nod run --why \"See who I am\" -- id -u", code: Code.usage) }
    let files = FileManager.default
    let found = first.contains("/") ? URL(filePath: first, relativeTo: URL(filePath: folder, directoryHint: .isDirectory)).standardizedFileURL.path
      : Self.path.split(separator: ":").map { "\($0)/\(first)" }.first { files.isExecutableFile(atPath: $0) }
    guard let found, files.isExecutableFile(atPath: found) else { throw Fail("There is no program \(Self.visible(first)). For words of the shell, use: nod run -- sh -c '…'", code: Code.usage) }
    if ["sudo", "su", "doas"].contains((found as NSString).lastPathComponent) { throw Fail("Leave out \(first): Nod already runs the command as administrator.", code: Code.usage) }
    argv = [found] + words.dropFirst()
    self.folder = folder
    guard text.utf8.count <= 12_000 else { throw Fail("This command is too long to be judged by a person. Put it in a file and run that.", code: Code.usage) }
  }

  var text: String { argv.map(Self.quoted).joined(separator: " ") }
  static func quoted(_ s: String) -> String {
    let plain = !s.isEmpty && s.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || "0123456789_-./:=@%+,".unicodeScalars.contains($0)) }
    return plain ? s : "'" + visible(s).replacing("'", with: "'\\''") + "'"
  }
  /// What cannot be seen, or changes the direction of the text, is shown as its number.
  static func visible(_ s: String) -> String {
    var out = String.UnicodeScalarView()
    for u in s.unicodeScalars {
      let hidden: Bool = switch u.properties.generalCategory { case .control, .format, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: true; case .spaceSeparator: u != " "; default: [0x115F, 0x1160, 0x3164, 0xFFA0, 0x2800].contains(u.value) }
      if hidden || u.properties.isDefaultIgnorableCodePoint, u != "\n", u != "\t" { out.append(contentsOf: "<U+\(String(u.value, radix: 16, uppercase: true))>".unicodeScalars) } else { out.append(u) }
    }
    return String(out)
  }

  /// What a person should know before the answer.
  var warnings: [String] {
    var all: [String] = []
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
    if lines > 8 || text.count > 600 { all.append("This is long (\(lines) lines). Read it to the end.") }
    let loose = argv.compactMap { word -> String? in
      let at = URL(filePath: word, relativeTo: URL(filePath: folder, directoryHint: .isDirectory)).standardizedFileURL.resolvingSymlinksInPath().path
      var s = stat()
      guard word.count < 1024, stat(at, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid != 0 || s.st_mode & 0o022 != 0 else { return nil }
      return Self.visible(at)
    }
    if !loose.isEmpty { all.append("Other programs on this Mac can change \(loose.count == 1 ? "this file" : "these files") before it runs: \(loose.joined(separator: ", "))") }
    return all
  }
}

/// Reads one output of a command, on a thread of its own.
nonisolated final class Gather: Sendable {
  private let state = Mutex((data: Data(), over: false))
  var data: Data { state.withLock { $0.data } }
  var over: Bool { state.withLock { $0.over } }
  func read(_ f: FileHandle) {
    Thread.detachNewThread { [self] in
      // Takes what is there at once; FileHandle would wait for a full block.
      var part = [UInt8](repeating: 0, count: 65_536)
      while true {
        let n = Darwin.read(f.fileDescriptor, &part, part.count)
        if n < 0, errno == EINTR { continue }
        guard n > 0 else { break }
        state.withLock { $0.data.append(contentsOf: part[..<n]) }
      }
      state.withLock { $0.over = true }
    }
  }
}

enum Sudo {
  struct Out { var code: Int32, out = Data(), err = Data() }

  /// True: sudo takes this password. -k: an earlier sudo does not count.
  static func accepts(_ password: String) async throws -> Bool { try await start(password, ["/usr/bin/true"], folder: "/", capture: true).code == 0 }
  static func run(_ password: String, _ job: Job, capture: Bool) async throws -> Out { try await start(password, job.argv, folder: job.folder, capture: capture) }

  private static func start(_ password: String, _ argv: [String], folder: String, capture: Bool) async throws -> Out {
    let p = Process(), input = Pipe(), out = Pipe(), err = Pipe()
    p.executableURL = URL(filePath: Store.sudo)
    // The shell only takes the rest of the input away. If sudo asks for no password, the command can so never read it.
    p.arguments = ["-k", "-S", "-p", "", "--", "/bin/sh", "-c", "exec \"$@\" </dev/null", "nod"] + argv
    p.currentDirectoryURL = URL(filePath: folder, directoryHint: .isDirectory)
    let own = ProcessInfo.processInfo.environment
    p.environment = ["PATH": Job.path].merging(["HOME", "USER", "LOGNAME", "LANG", "TERM"].compactMap { k in own[k].map { (k, $0) } }) { $1 }
    p.standardInput = input
    if capture { p.standardOutput = out; p.standardError = err }
    let ended = AsyncStream<Int32> { s in p.terminationHandler = { s.yield($0.terminationReason == .uncaughtSignal ? 128 + $0.terminationStatus : $0.terminationStatus); s.finish() } }
    do { try p.run() } catch { throw Fail("sudo did not start: \(error.localizedDescription)", code: Code.unavailable) }
    try? input.fileHandleForWriting.write(contentsOf: Data("\(password)\n".utf8))
    try? input.fileHandleForWriting.close()
    let a = Gather(), b = Gather()
    if capture { a.read(out.fileHandleForReading); b.read(err.fileHandleForReading) }
    var result = Out(code: 1)
    for await code in ended { result.code = code }
    // What the command left running in the background can hold the output open. Two seconds for the rest, then this goes on.
    for _ in 0..<100 where capture && !(a.over && b.over) { try? await Task.sleep(for: .milliseconds(20)) }
    (result.out, result.err) = (a.data, b.data)
    return result
  }
}
