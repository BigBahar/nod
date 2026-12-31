import BackgroundTasks
import SwiftUI

@main
struct NodApp: App {
  @State private var keeper = Keeper()
  @Environment(\.scenePhase) private var phase

  var body: some Scene {
    WindowGroup {
      Home().environment(keeper).tint(.go)
        .task(id: Watch(on: phase == .active, computers: keeper.computers.map(\.pairing))) { if phase == .active { await keeper.watch() } }
        .task(id: phase) { if phase == .active { await keeper.checkForUpdate() } }
        #if DEBUG && targetEnvironment(simulator)
        .task { await tryOut() }
        #endif
        .onChange(of: phase) { if phase == .active { keeper.opened() }; if phase == .background { keeper.left(); Self.plan() } }
    }
    .backgroundTask(.appRefresh("nod.update")) {
      await Self.plan()
      await keeper.checkForUpdate(tell: true)
    }
  }
  #if DEBUG && targetEnvironment(simulator)
  /// test/phone.sh starts the app so, because the simulator's keyboard is no safe way to type.
  private func tryOut() async {
    let e = ProcessInfo.processInfo.environment
    if let s = e["NOD_STARTS"] { keeper.starts = s == "yes" }
    if let code = e["NOD_CODE"] { do { try await keeper.pair(code) } catch { FileHandle.standardError.write(Data("not paired: \(error)\n".utf8)) } }
    if let p = e["NOD_PASSWORD"] { for c in keeper.computers { for n in c.passwords { do { try keeper.save(p, at: c.place(n)) } catch { FileHandle.standardError.write(Data("not saved: \(error)\n".utf8)) } } } }
  }
  #endif
  private struct Watch: Equatable { var on: Bool, computers: [Pairing] }
  /// iOS decides when it runs, at most about twice a day.
  static func plan() {
    guard Keeper.updates != nil else { return }
    let r = BGAppRefreshTaskRequest(identifier: "nod.update")
    r.earliestBeginDate = .now.addingTimeInterval(12 * 3600)
    try? BGTaskScheduler.shared.submit(r)
  }
}
