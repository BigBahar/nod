import SwiftUI

struct Home: View {
  @Environment(Keeper.self) private var keeper
  @State private var adding = false
  @State private var opened: Computer?
  @State private var all = false

  var body: some View {
    Group { if keeper.computers.isEmpty { Pair(first: true) } else { list } }
      .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper.ignoresSafeArea()).foregroundStyle(Color.ink)
      .sheet(isPresented: $adding) { Pair(first: false).background(Color.paper.ignoresSafeArea()).foregroundStyle(Color.ink).presentationDragIndicator(.visible) }
      .sheet(item: $opened) { c in About(id: c.id).background(Color.paper.ignoresSafeArea()).foregroundStyle(Color.ink).presentationDragIndicator(.visible) }
      // In front of everything, also of an open sheet.
      .onChange(of: keeper.question?.id) { if keeper.question != nil { (adding, opened) = (false, nil) } }
      .overlay { if let q = keeper.question { Request(q: q).id(q.id).transition(.opacity) } }
  }

  private var list: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        VStack(spacing: 10) {
          Face().frame(width: 104, height: 128)
          Text("Nothing is waiting").font(.title2.bold()).accessibilityAddTraits(.isHeader)
          Text("When an agent needs administrator rights, you see its command here.").font(.subheadline).foregroundStyle(Color.soft).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 20)
        if let u = keeper.update {
          Panel {
            HStack { Text("Nod \(u.version) is ready").fontWeight(.semibold); Spacer(); Button(keeper.installing ? "Installing" : "Update") { keeper.install() }.buttonStyle(Act(kind: .go)).disabled(keeper.installing) }
            Text("Nod closes itself, so iOS can install it.").font(.footnote).foregroundStyle(Color.soft)
          }
        }
        if let p = keeper.problem { Panel { Trouble(text: p) } }
        if keeper.mayRing == false {
          Panel {
            Trouble(text: "Nod can't make this iPhone vibrate while it's locked. Allow notifications and their sound.")
            Button("Open Settings") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(Act())
          }
        }
        HStack { Heading(text: "Computers"); Spacer(); Button { adding = true } label: { Label("Add", systemImage: "plus") }.buttonStyle(Act()).accessibilityLabel("Add a computer") }
        ForEach(keeper.computers) { c in
          Button { opened = c } label: {
            Panel {
              HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) { Text(c.pairing.name).font(.body.weight(.semibold)); state(c) }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft).accessibilityHidden(true)
              }
            }
          }.buttonStyle(Line())
        }
        Panel {
          Toggle(isOn: Bindable(keeper).starts) {
            VStack(alignment: .leading, spacing: 3) {
              Text("Face ID starts by itself").font(.body.weight(.semibold))
              Text(keeper.starts ? "A look at the iPhone approves. Turn it off to read each command first." : "You read the command, then tap Approve.").font(.footnote).foregroundStyle(Color.soft)
            }
          }.toggleStyle(Switch())
        }
        if !keeper.history.isEmpty {
          HStack { Heading(text: "Answered"); Spacer(); Button("Clear") { keeper.clearHistory() }.buttonStyle(Act()) }.padding(.top, 6)
          Panel {
            ForEach(keeper.history.prefix(all ? 50 : 5)) { h in
              HStack(alignment: .top, spacing: 10) {
                Image(systemName: h.approved ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(h.approved ? Color.go : .stop).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                  Text(h.detail).font(.footnote.monospaced()).lineLimit(all ? nil : 2)
                  Text("\(h.approved ? "Approved" : "Refused"), \(h.computer), \(h.at.formatted(.relative(presentation: .named)))").font(.footnote).foregroundStyle(Color.soft)
                }
              }.accessibilityElement(children: .combine)
            }
            if keeper.history.count > 5 { Button(all ? "Show fewer" : "Show all \(keeper.history.count)") { all.toggle() }.buttonStyle(Act()) }
          }
        }
        VStack(spacing: 8) {
          Text("Version \(Keeper.version)\(keeper.checked == false ? ". The place for updates didn't answer." : keeper.checked == true && keeper.update == nil ? ", the newest" : "")").font(.footnote).foregroundStyle(Color.soft)
          if Keeper.updates != nil, keeper.update == nil { Button(keeper.checking ? "Looking" : "Look for an update") { Task { await keeper.checkForUpdate() } }.buttonStyle(Act()).disabled(keeper.checking) }
        }.frame(maxWidth: .infinity).padding(.vertical, 10)
      }.padding(.horizontal, 20).frame(maxWidth: 600).frame(maxWidth: .infinity)
    }
  }
  @ViewBuilder private func state(_ c: Computer) -> some View {
    if keeper.strangers.contains(c.id) { Text("Pair it again").font(.footnote).foregroundStyle(Color.stop) } else {
      let n = c.passwords.filter { keeper.missing.contains(c.place($0)) }.count
      Text(n == 0 ? c.passwords.count == 1 ? "Password saved" : "\(c.passwords.count) passwords saved" : n == 1 ? "Type its password" : "\(n) passwords are missing").font(.footnote).foregroundStyle(n == 0 ? Color.soft : .stop)
    }
  }
}

/// The head of the icon.
struct Face: View {
  var body: some View {
    Canvas { c, size in
      let r = size.width * 0.42, x = size.width / 2
      func head(_ y: Double, _ a: Double, _ r: Double) { c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.go.opacity(a))) }
      let y = size.height - r - 2
      head(r, 0.2, r * 0.94); head((r + y) / 2, 0.4, r * 0.94); head(y, 1, r)
      for s in [-1.0, 1] { var p = Path(); let at = x + s * r * 0.38; p.move(to: .init(x: at - r * 0.2, y: y + r * 0.22)); p.addQuadCurve(to: .init(x: at + r * 0.2, y: y + r * 0.22), control: .init(x: at, y: y + r * 0.48)); c.stroke(p, with: .color(.onGo), style: .init(lineWidth: r * 0.16, lineCap: .round)) }
    }.accessibilityHidden(true)
  }
}

struct Switch: ToggleStyle {
  @Environment(\.accessibilityReduceMotion) private var still
  func makeBody(configuration: Configuration) -> some View {
    Button { configuration.isOn.toggle() } label: {
      HStack(spacing: 14) {
        configuration.label.frame(maxWidth: .infinity, alignment: .leading)
        Capsule().fill(configuration.isOn ? Color.go : .well).overlay { Capsule().strokeBorder(configuration.isOn ? .clear : Color.soft) }.frame(width: 54, height: 32)
          .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(configuration.isOn ? Color.onGo : .soft).frame(width: 24, height: 24).padding(4) }
          .animation(still ? nil : .snappy(duration: 0.2), value: configuration.isOn)
      }
    }.buttonStyle(Line()).accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
  }
}

// MARK: a request

struct Request: View {
  @Environment(Keeper.self) private var keeper
  let q: Waiting
  @State private var typing = false
  var body: some View {
    let missing = keeper.missing.contains(q.place) || typing || q.ask.wrong == true
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Text(q.computer.pairing.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft)
          Text(q.ask.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
          Command(text: q.ask.detail, height: .infinity)
          if let why = q.ask.why { Fact(name: "The reason it gave", text: why) }
          if let folder = q.ask.folder { Fact(name: "Folder", text: folder) }
          if !q.ask.note.isEmpty { Text(q.ask.note).font(.subheadline).foregroundStyle(Color.soft) }
          if let w = q.ask.warning { Trouble(text: w) }
        }.padding(20).frame(maxWidth: 600).frame(maxWidth: .infinity)
      }.scrollDismissesKeyboard(.interactively)
      VStack(spacing: 10) {
        if q.ask.wrong == true { Trouble(text: "That password wasn't accepted. Type it again.") }
        if let p = keeper.problem { Trouble(text: p) }
        if missing { Entry(label: q.ask.label, place: q.place, button: "Save and approve") { Task { await keeper.approve(q) } }
          if typing, !keeper.missing.contains(q.place), q.ask.wrong != true { Button("Use the saved one") { typing = false }.buttonStyle(Act(wide: true)) }
        } else {
          Button { Task { await keeper.approve(q) } } label: { Label(keeper.busy ? "Waiting for Face ID" : "Approve", systemImage: "faceid") }.buttonStyle(Act(kind: .go, wide: true))
          if keeper.problem != nil { Button("Type the password again") { typing = true }.buttonStyle(Act(wide: true)) }
        }
        Button("Refuse") { Task { await keeper.refuse(q) } }.buttonStyle(Act(kind: .stop, wide: true))
      }.disabled(keeper.busy).padding(20).frame(maxWidth: 600).frame(maxWidth: .infinity).background(Color.card.ignoresSafeArea())
    }.background(Color.paper.ignoresSafeArea()).accessibilityAddTraits(.isModal)
  }
}

/// A field for one password, and what follows when it is saved.
struct Entry: View {
  @Environment(Keeper.self) private var keeper
  let label: String, place: String, button: String
  let then: () -> Void
  @State private var text = ""
  @State private var problem: String?
  @FocusState private var typing: Bool
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    VStack(alignment: .leading, spacing: 10) {
      Text(label).font(.subheadline.weight(.semibold))
      SecureField(label, text: $text, prompt: Text("Password").foregroundStyle(Color.soft)).textContentType(.password).focused($typing).submitLabel(.done).onSubmit(save)
        .padding(.horizontal, 16).frame(minHeight: 54).background(Color.well, in: shape).overlay { shape.strokeBorder(typing ? Color.go : .rim, lineWidth: typing ? 2 : 1).allowsHitTesting(false) }
      Text("It stays in this iPhone's Keychain. Only Face ID opens it.").font(.footnote).foregroundStyle(Color.soft)
      if let problem { Trouble(text: problem) }
      Button(button, action: save).buttonStyle(Act(kind: .go, wide: true)).disabled(text.isEmpty)
    }
  }
  private func save() {
    guard !text.isEmpty else { return }
    do { try keeper.save(text, at: place); (text, typing, problem) = ("", false, nil); then() } catch { problem = error.localizedDescription }
  }
}

// MARK: one computer

struct About: View {
  @Environment(Keeper.self) private var keeper
  @Environment(\.dismiss) private var dismiss
  let id: String
  @State private var editing: String?
  @State private var sure = false
  var body: some View {
    if let c = keeper.computers.first(where: { $0.id == id }) {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack { Text(c.pairing.name).font(.title2.bold()).accessibilityAddTraits(.isHeader); Spacer(); Button("Done") { dismiss() }.buttonStyle(Act()) }
          if keeper.strangers.contains(id) { Panel { Trouble(text: "This computer has another key now. Pair it again: your passwords stay.") } }
          ForEach(c.passwords) { p in
            let place = c.place(p), missing = keeper.missing.contains(place)
            Panel {
              if missing || editing == place {
                Entry(label: p.label, place: place, button: "Save") { editing = nil }
                if !missing { Button("Cancel") { editing = nil }.buttonStyle(Act(wide: true)) }
              } else {
                VStack(alignment: .leading, spacing: 3) { Text(p.label).font(.body.weight(.semibold)); Text("Saved on this iPhone").font(.footnote).foregroundStyle(Color.soft) }
                HStack { Button("Change") { editing = place }.buttonStyle(Act()); Button("Delete") { keeper.delete(place) }.buttonStyle(Act(kind: .stop)) }.accessibilityElement(children: .contain).accessibilityLabel(p.label)
              }
            }
          }
          if sure {
            Panel {
              Text("Disconnect \(c.pairing.name)?").font(.body.weight(.semibold))
              Text("Its passwords are deleted from this iPhone. Unpair the iPhone on the computer too, so that it stops asking here.").font(.subheadline).foregroundStyle(Color.soft)
              HStack { Button("Disconnect") { keeper.disconnect(c); dismiss() }.buttonStyle(Act(kind: .stop)); Button("Keep") { sure = false }.buttonStyle(Act()) }
            }
          } else { Button("Disconnect this computer") { sure = true }.buttonStyle(Act(kind: .stop, wide: true)) }
        }.padding(20).padding(.top, 8)
      }.scrollDismissesKeyboard(.interactively)
    }
  }
}
