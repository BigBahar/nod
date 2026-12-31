// The look that both apps share. Green means yes: what was approved, and the main button of a screen.
import SwiftUI

#if os(iOS)
nonisolated let touch = true
#else
nonisolated let touch = false
#endif

nonisolated extension Color {
  private static func both(_ light: UInt32, _ dark: UInt32) -> Color {
    func part(_ v: UInt32, _ by: UInt32) -> Double { Double(v >> by & 255) / 255 }
    #if os(iOS)
    return Color(uiColor: UIColor { let v = $0.userInterfaceStyle == .dark ? dark : light; return UIColor(red: part(v, 16), green: part(v, 8), blue: part(v, 0), alpha: 1) })
    #else
    return Color(nsColor: NSColor(name: nil) { let v = $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light; return NSColor(srgbRed: part(v, 16), green: part(v, 8), blue: part(v, 0), alpha: 1) })
    #endif
  }
  static let paper = both(0xF3F4F1, 0x101311), card = both(0xFFFFFF, 0x1B201D), well = both(0xE9ECE8, 0x0A0C0B), rim = both(0xD5DAD4, 0x323A35), edge = both(0x7F8983, 0x6F7B74) // edge: around what can be pressed, at least 3:1
  static let ink = both(0x121613, 0xEEF2EE), soft = both(0x55605A, 0xA6B1AA)
  static let go = both(0x0E7A3F, 0x4ADE80), onGo = both(0xFFFFFF, 0x07200F), stop = both(0xB3261E, 0xFF9A8F)
}

nonisolated extension Font {
  /// On the iPhone it follows the text size from the Settings. The Mac has no such setting, so there it is a size.
  static func words(_ style: TextStyle, mac: CGFloat, weight: Weight = .regular, design: Design = .default) -> Font { touch ? .system(style, design: design, weight: weight) : .system(size: mac, weight: weight, design: design) }
}

/// A button that shows for long enough to be seen that it is pressed. In a light tap on a trackpad the press and its end come together, and SwiftUI then never says `isPressed`, so what the button does counts too.
struct Pressed<Face: View>: View {
  let configuration: PrimitiveButtonStyleConfiguration
  @ViewBuilder let face: (ButtonStyleConfiguration.Label, Bool) -> Face
  @State private var taps = 0
  var body: some View { Button(role: configuration.role) { taps += 1; configuration.trigger() } label: { configuration.label }.buttonStyle(Style(taps: taps, face: face)).focusEffectDisabled() }
  private struct Style: ButtonStyle {
    let taps: Int, face: (ButtonStyleConfiguration.Label, Bool) -> Face
    func makeBody(configuration: Configuration) -> some View { Held(label: configuration.label, moment: .init(now: configuration.isPressed, taps: taps), face: face) }
  }
  private struct Moment: Equatable { var now: Bool, taps: Int }
  private struct Held: View {
    let label: ButtonStyleConfiguration.Label, moment: Moment, face: (ButtonStyleConfiguration.Label, Bool) -> Face
    @State private var shown = false
    @Environment(\.isFocused) private var focused
    var body: some View {
      face(label, moment.now || shown)
        .overlay { if focused { RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color.ink, lineWidth: 2).padding(-3).allowsHitTesting(false) } }
        .onChange(of: moment) { shown = true }
        .task(id: moment) { guard !moment.now else { return }; try? await Task.sleep(for: .milliseconds(170)); if !Task.isCancelled { shown = false } }
        .sensoryFeedback(trigger: shown) { _, on in on ? .impact(weight: .light, intensity: 0.7) : nil }
    }
  }
}

struct Act: PrimitiveButtonStyle {
  enum Kind { case go, plain, stop }
  var kind = Kind.plain, wide = false
  func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, kind: kind, wide: wide) }
  private struct Face: View {
    let configuration: Configuration, kind: Kind, wide: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var over = false
    var body: some View {
      let shape = RoundedRectangle(cornerRadius: wide && touch ? 18 : touch ? 14 : 10, style: .continuous), strong = kind == .go && enabled
      Pressed(configuration: configuration) { label, pressed in
        label.font(.words(wide ? .body : .subheadline, mac: 13, weight: .semibold)).multilineTextAlignment(.center)
          .padding(.horizontal, touch ? 16 : 13).padding(.vertical, 6).frame(maxWidth: wide ? .infinity : nil, minHeight: touch ? wide ? 54 : 44 : 34)
          .foregroundStyle(strong ? Color.onGo : !enabled ? .soft : kind == .stop ? .stop : .ink)
          .background(strong ? Color.go : .card, in: shape).overlay { shape.strokeBorder(strong ? .clear : Color.edge) }
          .overlay { shape.fill(Color.ink.opacity(pressed ? 0.16 : over && enabled ? 0.07 : 0)).allowsHitTesting(false) }
          .opacity(enabled ? 1 : 0.6).scaleEffect(pressed && !still ? 0.96 : 1).animation(still ? nil : .snappy(duration: 0.12), value: pressed).contentShape(shape).onHover { over = $0 }
      }
    }
  }
}

/// A whole line that can be pressed.
struct Line: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Pressed(configuration: configuration) { $0.contentShape(.rect).background(Color.ink.opacity($1 ? 0.1 : 0), in: .rect(cornerRadius: 14, style: .continuous)) } }
}

struct Panel<Content: View>: View {
  @ViewBuilder let content: Content
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    VStack(alignment: .leading, spacing: 12) { content }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: shape).overlay { shape.strokeBorder(Color.rim) }
  }
}

struct Heading: View {
  let text: String
  var body: some View { Text(text).font(.words(.subheadline, mac: 13, weight: .semibold)).foregroundStyle(Color.soft).accessibilityAddTraits(.isHeader) }
}

struct Trouble: View {
  let text: String
  var body: some View { Label(text, systemImage: "exclamationmark.triangle.fill").font(.words(.subheadline, mac: 12.5)).foregroundStyle(Color.stop).fixedSize(horizontal: false, vertical: true) }
}

/// What will run, in full. It scrolls and is never cut.
struct Command: View {
  let text: String
  var height = 240.0
  var body: some View {
    ScrollView { Text(text).font(.words(.subheadline, mac: 13, design: .monospaced)).foregroundStyle(Color.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
      .frame(maxHeight: height).fixedSize(horizontal: false, vertical: true).background(Color.well, in: .rect(cornerRadius: 14, style: .continuous)).accessibilityLabel("Command: \(text)")
  }
}

/// A small fact: its name, and under it what it says.
struct Fact: View {
  let name: String, text: String
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(name).font(.words(.footnote, mac: 11.5)).foregroundStyle(Color.soft)
      Text(text).font(.words(.subheadline, mac: 13)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
    }.accessibilityElement(children: .combine)
  }
}
