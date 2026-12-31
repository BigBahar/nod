import Foundation
import Network
import SystemConfiguration

/// A small HTTP server for the iPhone. It is open only while a request or a pairing waits. Everything in it is sealed with the pairing key, so it needs no TLS.
final class Door {
  typealias Handler = (Wire.Box) throws -> any Encodable
  private let listener: NWListener, handlers: [String: Handler]
  private var lines: [ObjectIdentifier: NWConnection] = [:]
  private static let most = 20_000

  init(port: UInt16, _ handlers: [String: Handler]) throws {
    let p = NWParameters.tcp
    p.allowLocalEndpointReuse = true
    listener = try NWListener(using: p, on: NWEndpoint.Port(rawValue: port)!)
    self.handlers = handlers
  }
  func open() async throws {
    listener.newConnectionHandler = { c in MainActor.assumeIsolated { self.take(c) } }
    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
      var waiting: CheckedContinuation<Void, Error>? = done
      listener.stateUpdateHandler = { state in
        MainActor.assumeIsolated {
          switch state {
          case .ready: waiting?.resume(); waiting = nil
          case .failed(let e), .waiting(let e): waiting?.resume(throwing: e); waiting = nil
          case .cancelled: waiting?.resume(throwing: CancellationError()); waiting = nil
          default: break
          }
        }
      }
      listener.start(queue: .main)
    }
  }
  /// The last answer still goes out.
  func close() {
    listener.newConnectionHandler = nil
    listener.cancel()
    Task { try? await Task.sleep(for: .milliseconds(400)); for l in lines.values { l.cancel() }; lines = [:] }
  }

  /// The home network, Tailscale, or this Mac. Nobody from the internet.
  static func near(_ e: NWEndpoint) -> Bool {
    guard case .hostPort(let host, _) = e else { return false }
    func four(_ b: [UInt8]) -> Bool { b[0] == 127 || b[0] == 10 || (b[0] == 172 && b[1] & 0xF0 == 16) || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254) || (b[0] == 100 && b[1] & 0xC0 == 64) }
    switch host {
    case .ipv4(let a): return four([UInt8](a.rawValue))
    case .ipv6(let a):
      let b = [UInt8](a.rawValue)
      if a.isIPv4Mapped { return four(Array(b[12...])) }
      return a.isLoopback || (b[0] == 0xFE && b[1] & 0xC0 == 0x80) || b[0] & 0xFE == 0xFC || own(b)
    default: return false
    }
  }
  /// At home, IPv6 addresses are public ones. One with the same first half as this Mac is on the same network.
  private static func own(_ b: [UInt8]) -> Bool { Net.addresses().contains { $0.count == 16 && $0[0] & 0xE0 == 0x20 && $0.prefix(8) == b.prefix(8) } }

  private func take(_ c: NWConnection) {
    guard lines.count < 32, Self.near(c.endpoint) else { return c.cancel() }
    let id = ObjectIdentifier(c)
    lines[id] = c
    c.stateUpdateHandler = { s in MainActor.assumeIsolated { switch s { case .cancelled, .failed: self.lines[id] = nil; default: break } } }
    c.start(queue: .main)
    Task { try? await Task.sleep(for: .seconds(10)); c.cancel() }
    read(c, Data())
  }
  private func read(_ c: NWConnection, _ before: Data) {
    c.receive(minimumIncompleteLength: 1, maximumLength: Self.most) { data, _, ended, error in
      MainActor.assumeIsolated {
        let all = before + (data ?? Data())
        guard error == nil, all.count <= Self.most else { return c.cancel() }
        guard let request = Self.parse(all) else { return ended ? c.cancel() : self.read(c, all) }
        self.reply(c, request)
      }
    }
  }
  /// nil: more has to come.
  private static func parse(_ d: Data) -> (what: String, body: Data)? {
    guard let gap = d.range(of: Data("\r\n\r\n".utf8)) else { return nil }
    let head = String(decoding: d[..<gap.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"), first = head[0].split(separator: " ")
    let length = head.dropFirst().first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
    let body = d[gap.upperBound...]
    guard length >= 0, body.count >= length else { return nil }
    return (first.count > 1 ? "\(first[0]) \(first[1])" : "", Data(body.prefix(length)))
  }
  private func reply(_ c: NWConnection, _ r: (what: String, body: Data)) {
    var status = "404 Not Found", body = Data("{}".utf8)
    if let handler = handlers[r.what] {
      // A handler that throws did not get a genuine message.
      do { body = try JSONEncoder().encode(handler(r.body.isEmpty ? .init() : JSONDecoder().decode(Wire.Box.self, from: r.body))); status = "200 OK" } catch { status = "400 Bad Request" }
    }
    let head = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: \(body.count)\r\n\r\n"
    c.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
  }
}

enum Net {
  static func addresses() -> [[UInt8]] {
    var list: UnsafeMutablePointer<ifaddrs>?, found: [[UInt8]] = []
    guard getifaddrs(&list) == 0 else { return [] }
    defer { freeifaddrs(list) }
    var next = list
    while let i = next {
      if let a = i.pointee.ifa_addr {
        if a.pointee.sa_family == AF_INET { a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { p in found.append(withUnsafeBytes(of: p.pointee.sin_addr) { Array($0) }) } }
        if a.pointee.sa_family == AF_INET6 { a.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { p in found.append(withUnsafeBytes(of: p.pointee.sin6_addr) { Array($0) }) } }
      }
      next = i.pointee.ifa_next
    }
    return found
  }
  /// The name of this Mac on the home network, and its Tailscale address if it has one.
  static func urls(port: UInt16) -> [URL] {
    if Store.test != nil { return [URL(string: "http://127.0.0.1:\(port)")!] }
    let host = SCDynamicStoreCopyLocalHostName(nil).map { "\($0).local" }
    let tail = addresses().first { $0.count == 4 && $0[0] == 100 && $0[1] & 0xC0 == 64 }.map { $0.map(String.init).joined(separator: ".") }
    return [host, tail].compactMap { $0 }.compactMap { URL(string: "http://\($0):\(port)") }
  }
}
