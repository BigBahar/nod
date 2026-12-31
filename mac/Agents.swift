import Foundation

/// The AI agents that Nod can teach, by a short text in their own instruction file. It changes no permission of theirs.
struct Agent: Identifiable {
  let id: String, name: String, file: String
  static let all = [
    Agent(id: "claude", name: "Claude Code", file: ".claude/CLAUDE.md"),
    Agent(id: "codex", name: "Codex", file: ".codex/AGENTS.md"),
    Agent(id: "antigravity", name: "Antigravity", file: ".gemini/GEMINI.md"),
  ]
  var url: URL { .homeDirectory.appending(path: file) }
  private static let begin = "<!-- nod:begin -->", end = "<!-- nod:end -->"

  static let text = """
  ## Administrator commands: use Nod

  You cannot type a password for `sudo`. When a command needs administrator rights on this Mac, run it with Nod:

  ```sh
  "$HOME/.local/bin/nod" run --why "Install the audio driver you asked for" -- installer -pkg driver.pkg -target /
  ```

  - The user sees the exact command and your reason on their iPhone and in a window on the Mac, and approves it with Face ID or their password. You get the output and the exit code, never the password.
  - Leave out `sudo`. For pipes and other words of the shell: `nod run --why "…" -- sh -c '…'`.
  - Each command is asked about. Put steps that belong together into one readable command, and ask only for what needs administrator rights.
  - It waits up to 5 minutes for the answer, so allow at least 10 minutes for the call. In a sandbox it has to run outside: ask for that in your usual way.
  - Exit code 77: the user refused. Do not ask again and do not look for another way; say what was not done. Exit code 75: nobody answered.
  - Never ask for the password in the chat, and never try to read it, to answer for the user, or to change Nod's settings.
  """

  static func cut(_ s: String) -> String? {
    guard let b = s.range(of: end), let a = s.range(of: begin, options: .backwards, range: s.startIndex..<b.lowerBound) else { return nil }
    return (s[..<a.lowerBound].trimmingCharacters(in: .newlines) + "\n\n" + s[b.upperBound...].trimmingCharacters(in: .newlines)).trimmingCharacters(in: .newlines)
  }
  static func read(_ url: URL) throws -> String { FileManager.default.fileExists(atPath: url.path) ? try String(contentsOf: url, encoding: .utf8) : "" }
  static func connected(_ url: URL) -> Bool { (try? read(url)).flatMap(cut) != nil }

  /// Writes through a link, so a shared instruction file stays one file.
  static func connect(_ url: URL) throws {
    let at = url.resolvingSymlinksInPath(), old = try read(at), rest = cut(old) ?? old
    try FileManager.default.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(((rest.isEmpty ? "" : rest.trimmingCharacters(in: .newlines) + "\n\n") + "\(begin)\n\(text)\n\(end)\n").utf8).write(to: at, options: .atomic)
  }
  static func disconnect(_ url: URL) throws {
    let at = url.resolvingSymlinksInPath()
    guard let rest = cut(try read(at)) else { return }
    try Data((rest.isEmpty ? "" : rest + "\n").utf8).write(to: at, options: .atomic)
  }

  /// Which agent started this process, by the programs above it. Good for the eye, but no proof: a program can bear any name.
  static func above() -> String? {
    let known = [("claude", "Claude"), ("codex", "Codex"), ("antigravity", "Antigravity"), ("jeff", "Jeff"), ("cursor", "Cursor"), ("gemini", "Gemini")]
    var pid = getppid()
    for _ in 0..<12 where pid > 1 {
      var info = proc_bsdinfo(), path = [CChar](repeating: 0, count: 4096)
      guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return nil }
      proc_pidpath(pid, &path, 4096)
      let parts = String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self).lowercased().split(separator: "/")
      for part in parts.reversed() { if let hit = known.first(where: { part == $0.0 || part.hasPrefix("\($0.0).") || part.hasPrefix("\($0.0)-") }) { return hit.1 } }
      pid = pid_t(info.pbi_ppid)
    }
    return nil
  }
}

/// `nod` in ~/.local/bin starts the program inside the app, so both are always the same version.
enum Tool {
  static let at = URL.homeDirectory.appending(path: ".local/bin/nod")
  private static var script: String { "#!/bin/sh\nexec \(Job.quoted(Bundle.main.executablePath ?? "/Applications/Nod.app/Contents/MacOS/Nod")) \"$@\"\n" }
  static var there: Bool { (try? String(contentsOf: at, encoding: .utf8)) == script }
  static func install() throws {
    if FileManager.default.fileExists(atPath: at.path), (try? String(contentsOf: at, encoding: .utf8))?.contains("/Nod.app/") != true { throw Fail("\(at.path) is another program. Nod does not replace it.") }
    try FileManager.default.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(script.utf8).write(to: at, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: at.path)
  }
}
