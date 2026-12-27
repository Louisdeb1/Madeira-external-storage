// A stand-in for Madeira in the simulator (the real app only runs on a device): same executable name, library file,
// link scheme and SwiftUI scene. It taps "Lancer" by itself and writes what it saw to Documents/result.txt.
import SwiftUI
import UIKit

struct LibraryEntry: Codable {   // the fields LibraryEntry of Madeira 0.3.19 cannot decode without, and launchMode
    var id: UUID, title: String, relativePath: String, bits: Int, arguments: String, resolution: String
    var fpsMode: Int, reducedX87: Bool, liveLogs: Bool, performance: Bool, touchControls: Bool, launchMode: String?
}
struct Library: Codable { var version: Int; var entries: [LibraryEntry] }

let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
func note(_ s: String) {
    let file = documents.appendingPathComponent("result.txt")
    let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    try? (old + s + "\n").write(to: file, atomically: true, encoding: .utf8)
}

@main struct Host: App {
    init() {
        if let test = try? String(contentsOf: documents.appendingPathComponent("tuya-test.txt"), encoding: .utf8) { UserDefaults.standard.set(test, forKey: "madeira-exe.tuya-test") }
        do {
            let library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: documents.appendingPathComponent("madeira-library.json")))
            note("library " + library.entries.map { "\($0.title)|\($0.relativePath)|\($0.bits)|\($0.resolution)" }.joined(separator: " ; "))
        } catch { note("library error \(error)") }
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                openWaitingFile()
                runScript()
                let shown = shownNow()
                guard let alert = shown as? UIAlertController, alert.viewIfLoaded?.window != nil,
                      !alert.isBeingDismissed, !seen.contains(ObjectIdentifier(alert)) else { return }
                seen.insert(ObjectIdentifier(alert)); kept.append(alert)
                note("alert \(alert.title ?? "") | \((alert.message ?? "").replacingOccurrences(of: "\n", with: " / "))")
                guard let go = alert.preferredAction else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {   // time for a screenshot
                    typealias Handler = @convention(block) (UIAlertAction) -> Void
                    let handler = unsafeBitCast(go.value(forKey: "handler") as AnyObject, to: Handler.self)
                    alert.dismiss(animated: false) { handler(go) }
                }
            }
        }
    }
    var body: some Scene {
        WindowGroup { Text("Madeira (test)").onOpenURL { note("url \($0.scheme ?? "") \($0.isFileURL ? $0.lastPathComponent : $0.absoluteString)") } }
    }
}
@MainActor var seen = Set<ObjectIdentifier>()
@MainActor var kept: [UIAlertController] = []

/// simulator.sh leaves a path in open.txt when simctl cannot open a file in this app: handed to the scene delegate as iOS would.
@MainActor func openWaitingFile() {
    let request = documents.appendingPathComponent("open.txt")
    guard let path = try? String(contentsOf: request, encoding: .utf8), let scene = UIApplication.shared.connectedScenes.first, let delegate = scene.delegate as? NSObject,
          let context = (UIOpenURLContext.self as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue().perform(NSSelectorFromString("init"))?.takeUnretainedValue() as? NSObject else { return }
    try? FileManager.default.removeItem(at: request)
    var count: UInt32 = 0
    let ivars = class_copyIvarList(UIOpenURLContext.self, &count)
    for i in 0..<Int(count) { if let v = ivars?[i], let n = ivar_getName(v), String(cString: n).lowercased().hasSuffix("url") { object_setIvar(context, v, NSURL(fileURLWithPath: path)) } }
    note("handed over \(path.split(separator: "/").last ?? "")")
    delegate.perform(NSSelectorFromString("scene:openURLContexts:"), with: scene, with: NSSet(object: context))
}
