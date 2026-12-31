import AVFoundation
import SwiftUI
import VisionKit

struct Pair: View {
  @Environment(Keeper.self) private var keeper
  @Environment(\.dismiss) private var dismiss
  let first: Bool
  @State private var scanning = false
  @State private var code = ""
  @State private var problem: String?
  @State private var busy = false
  @FocusState private var typing: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if first {
          Face().frame(width: 84, height: 104)
          Text("Your agents ask, you nod").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
          Text("Claude, Codex and others on your Mac can run a command as administrator once you approve it here with Face ID. They never see your password.").foregroundStyle(Color.soft)
        } else {
          HStack { Text("Add a computer").font(.title2.bold()).accessibilityAddTraits(.isHeader); Spacer(); Button("Cancel") { dismiss() }.buttonStyle(Act()) }
        }
        Text("On the Mac, open Nod and choose Pair your iPhone. Then scan the code it shows.")
        if let problem { Trouble(text: problem) }
        if DataScannerViewController.isSupported { Button { problem = nil; scanning = true } label: { Label("Scan the code", systemImage: "qrcode.viewfinder") }.buttonStyle(Act(kind: .go, wide: true)) }
        Text("Or paste the code").font(.subheadline.weight(.semibold)).padding(.top, 6)
        TextField("Code", text: $code, prompt: Text("nod1#…").foregroundStyle(Color.soft)).font(.callout.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled().focused($typing).submitLabel(.go).onSubmit { connect(code) }
          .padding(.horizontal, 16).frame(minHeight: 54).background(Color.well, in: shape).overlay { shape.strokeBorder(typing ? Color.go : .rim, lineWidth: typing ? 2 : 1).allowsHitTesting(false) }
        Button(busy ? "Connecting" : "Connect") { connect(code) }.buttonStyle(Act(wide: true)).disabled(code.isEmpty)
      }.padding(20).padding(.top, 8).frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively).disabled(busy)
    .fullScreenCover(isPresented: $scanning) {
      Scanner { found in scanning = false; connect(found) } failed: { scanning = false; problem = "The camera isn't available. Allow it in Settings > Apps > Nod, or paste the code." }
        .ignoresSafeArea().overlay(alignment: .bottom) { Button("Cancel") { scanning = false }.buttonStyle(Act(wide: true)).padding(20) }
    }
  }
  private func connect(_ text: String) {
    guard !busy, !text.isEmpty else { return }
    (busy, problem) = (true, nil)
    Task {
      do { try await keeper.pair(text); code = ""; if !first { dismiss() } } catch { problem = error.localizedDescription }
      busy = false
    }
  }
}

struct Scanner: UIViewControllerRepresentable {
  let found: (String) -> Void
  let failed: () -> Void
  func makeCoordinator() -> Coordinator { Coordinator(found) }
  func makeUIViewController(context: Context) -> DataScannerViewController {
    let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
    c.delegate = context.coordinator
    Task { do { guard await AVCaptureDevice.requestAccess(for: .video) else { return failed() }; try c.startScanning() } catch { failed() } }
    return c
  }
  func updateUIViewController(_ c: DataScannerViewController, context: Context) {}
  static func dismantleUIViewController(_ c: DataScannerViewController, coordinator: Coordinator) { c.stopScanning() }
  final class Coordinator: DataScannerViewControllerDelegate {
    private var found: ((String) -> Void)?
    init(_ found: @escaping (String) -> Void) { self.found = found }
    func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
      for case .barcode(let b) in items { if let text = b.payloadStringValue, text.hasPrefix("nod1#") { found?(text); found = nil } }
    }
  }
}
