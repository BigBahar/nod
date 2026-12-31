// Stands in for the iPhone app and speaks the same way. phone pair CODE FILE | phone answer FILE PASSWORD | phone refuse FILE | phone twice FILE PASSWORD
import Foundation

@main enum Phone {
  static func call(_ url: URL, _ path: String, _ box: Wire.Box? = nil) async throws -> (Int, Data) {
    var r = URLRequest(url: url.appending(path: path))
    if let box { r.httpMethod = "POST"; r.httpBody = try JSONEncoder().encode(box) }
    let (d, a) = try await URLSession.shared.data(for: r)
    return ((a as! HTTPURLResponse).statusCode, d)
  }
  static func main() async throws {
    let a = CommandLine.arguments
    if a[1] == "pair" {
      var p = Pairing(code: a[2])!
      let own = Wire.newKey(), (s, d) = try await call(p.urls[0], "paired", Wire.seal(JSONEncoder().encode(Wire.Hello(name: "Test iPhone", key: own.base64url)), key: p.key, use: "nod pair"))
      guard s == 200 else { print("status \(s)"); exit(1) }
      print(String(decoding: try Wire.open(JSONDecoder().decode(Wire.Box.self, from: d), key: p.key, use: "nod paired"), as: UTF8.self))
      p.key = own
      try JSONEncoder().encode(p).write(to: URL(filePath: a[3]))
      return
    }
    let p = try JSONDecoder().decode(Pairing.self, from: Data(contentsOf: URL(filePath: a[2])))
    for _ in 0..<200 {
      if let (s, d) = try? await call(p.urls[0], "ask"), s == 200, let box = try? JSONDecoder().decode(Wire.Box.self, from: d), box.box != nil {
        let raw = try Wire.open(box, key: p.key, use: "nod ask"), q = try JSONDecoder().decode(Ask.self, from: raw)
        _ = try await call(p.urls[0], "seen", Wire.seal(Data(q.id.utf8), key: p.key, use: "nod seen"))
        let answer = try Wire.answer(q, password: a[1] == "refuse" ? nil : a[3], key: p.key), (status, told) = try await call(p.urls[0], "answer", answer)
        print(String(decoding: raw, as: UTF8.self)); print(status, String(decoding: told, as: UTF8.self))
        if a[1] == "twice" { print((try? await call(p.urls[0], "answer", answer).0) ?? 0) }
        return
      }
      try await Task.sleep(for: .milliseconds(50))
    }
    print("nothing was asked"); exit(1)
  }
}
