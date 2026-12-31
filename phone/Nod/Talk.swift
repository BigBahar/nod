// The iPhone's half of docs/PROTOCOL.md.
import Foundation

nonisolated enum TalkError: LocalizedError {
  case unreachable, over, wrongCode, notACode, stranger
  var errorDescription: String? {
    switch self {
    case .unreachable: "The computer can't be reached. Be on the same Wi-Fi, or turn on Tailscale on both. In Settings > Apps > Nod, Local Network has to be on."
    case .over: "This request isn't open any more."
    case .wrongCode: "The computer didn't accept this code. Show a new one and scan that."
    case .notACode: "This isn't a code from Nod. It starts with nod1#."
    case .stranger: "Pair this computer again."
    }
  }
}

nonisolated enum Talk {
  static let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 5
    c.waitsForConnectivity = false
    return URLSession(configuration: c)
  }()

  private static func send(_ box: Wire.Box, to url: URL, _ path: String) async throws -> Data {
    var r = URLRequest(url: url.appending(path: path))
    r.httpMethod = "POST"
    r.httpBody = try JSONEncoder().encode(box)
    guard let (data, answer) = try? await session.data(for: r) else { throw TalkError.unreachable }
    guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw TalkError.over }
    return data
  }

  /// All addresses at once: at home one answers, on the road another. nil: nothing is asked. Between requests nobody listens there, so an address that doesn't answer is normal.
  @concurrent static func question(_ p: Pairing) async throws -> (Ask, URL)? {
    try await withThrowingTaskGroup(of: (Ask, URL)?.self) { all in
      for url in p.urls {
        all.addTask {
          guard let (data, answer) = try? await session.data(from: url.appending(path: "ask")), (answer as? HTTPURLResponse)?.statusCode == 200, let box = try? JSONDecoder().decode(Wire.Box.self, from: data), box.box != nil else { return nil }
          guard let raw = try? Wire.open(box, key: p.key, use: "nod ask") else { throw TalkError.stranger }
          return (try? JSONDecoder().decode(Ask.self, from: raw)).flatMap { $0.fresh ? ($0, url) : nil }
        }
      }
      var strange = false
      while let next = await all.nextResult() {
        switch next {
        case .success(let found?): all.cancelAll(); return found
        case .success: break
        case .failure: strange = true
        }
      }
      if strange { throw TalkError.stranger }
      return nil
    }
  }

  static func tell(_ what: String, _ q: Ask, _ p: Pairing, _ url: URL) async { if let box = try? Wire.seal(Data(q.id.utf8), key: p.key, use: "nod \(what)") { _ = try? await send(box, to: url, what) } }

  /// True: the computer opened Nod and no other app was in front, so Nod makes way for the Home Screen.
  static func answer(_ q: Ask, password: String?, _ p: Pairing, _ url: URL) async throws -> Bool {
    let told = try await send(Wire.answer(q, password: password, key: p.key), to: url, "answer")
    return (try? JSONDecoder().decode(Wire.Answered.self, from: told))?.home == true
  }

  /// The key for everything later is made here, so the code that was on a screen opens nothing afterwards.
  static func pair(_ code: String, name: String) async throws -> (Pairing, [PasswordName]) {
    guard var p = Pairing(code: code) else { throw TalkError.notACode }
    let key = Wire.newKey(), hello = try Wire.seal(JSONEncoder().encode(Wire.Hello(name: name, key: key.base64url)), key: p.key, use: "nod pair")
    var last = TalkError.unreachable
    for url in p.urls {
      do {
        let told = try JSONDecoder().decode(Wire.Welcome.self, from: Wire.open(JSONDecoder().decode(Wire.Box.self, from: await send(hello, to: url, "paired")), key: p.key, use: "nod paired"))
        (p.key, p.name) = (key, told.name ?? p.name)
        return (p, told.passwords)
      } catch TalkError.unreachable {} catch { last = .wrongCode }
    }
    throw last
  }
}
