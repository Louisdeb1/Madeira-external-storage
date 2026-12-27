// Documents/ui.txt, one step for each line and half second: what a finger would do in the lights panel.
import UIKit

/// The front controller, in Madeira's window or in the add-on's own.
@MainActor func windows() -> [UIWindow] {
    let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
    return (scene?.windows ?? []).filter { !$0.isHidden }.sorted { $0.windowLevel < $1.windowLevel }
}
@MainActor func shownNow() -> UIViewController? {
    for window in windows().reversed() {
        guard var shown = window.rootViewController?.presentedViewController else { continue }
        while let next = shown.presentedViewController { shown = next }
        return shown
    }
    return nil
}
@MainActor func views<T: UIView>(_ type: T.Type, in root: UIView?) -> [T] {
    guard let root else { return [] }
    var found: [T] = []
    if let match = root as? T { found.append(match) }
    for child in root.subviews { found += views(type, in: child) }
    return found
}

@MainActor func runScript() {
    let file = documents.appendingPathComponent("ui.txt")
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
    var steps = text.split(separator: "\n").map(String.init)
    guard !steps.isEmpty else { return }
    let step = steps.removeFirst(), part = step.split(separator: "|").map(String.init)
    let page = (shownNow() as? UINavigationController)?.topViewController
    let table = views(UITableView.self, in: page?.view).first
    func done(_ ok: Bool) { note((ok ? "ui ok " : "ui MISSING ") + part.prefix(2).joined(separator: "|")) }

    switch part[0] {
    case "bulb":
        let bulb = windows().flatMap { views(UIButton.self, in: $0) }.first { $0.accessibilityIdentifier == "mx.bulb" }
        note("bulb in a \(Int(bulb?.window?.frame.width ?? 0)) pt window, key=\(bulb?.window?.isKeyWindow ?? true)")
        bulb?.sendActions(for: .primaryActionTriggered)
        done(bulb != nil)
    case "open":   // as Raccourcis coming back; simctl would be asked "Open in Madeira?"
        UIApplication.shared.open(URL(string: part[1])!)
        done(true)
    case "cell":
        let cell = table?.visibleCells.first { $0.textLabel?.text == part[1] }
        if let table, let cell, let at = table.indexPath(for: cell) { table.delegate?.tableView?(table, didSelectRowAt: at) }
        done(cell != nil)
    case "type":
        let field = views(UITextField.self, in: page?.view).first { $0.accessibilityIdentifier == part[1] }
        field?.text = part[2]
        done(field != nil)
    case "bar":
        let item = part[1] == "left" ? page?.navigationItem.leftBarButtonItem : page?.navigationItem.rightBarButtonItem
        if let target = item?.target, let action = item?.action { _ = target.perform(action) }
        done(item != nil)
    case "back":
        done(page?.navigationController?.popViewController(animated: false) != nil)
    case "switch":
        let control = views(UISwitch.self, in: page?.view).first { $0.accessibilityLabel == part[1] }
        control?.setOn(part[2] == "on", animated: false)
        control?.sendActions(for: .valueChanged)
        done(control?.isEnabled == true)
    case "slide":
        let control = views(UISlider.self, in: page?.view).first { $0.accessibilityIdentifier == part[1] }
        control?.value = Float(part[2]) ?? 0
        control?.sendActions(for: .valueChanged)
        done(control != nil)
    case "colour":
        let well = views(UIColorWell.self, in: page?.view).first
        well?.selectedColor = .blue
        well?.sendActions(for: .valueChanged)
        done(well != nil)
    case "texts":
        let cells = table?.visibleCells.map { ($0.textLabel?.text ?? "") + "=" + ($0.detailTextLabel?.text ?? "") }
        note("texts " + (cells?.joined(separator: ", ") ?? "none"))
    default:
        break   // a pause
    }
    // Last, so that the script is seen as over only when it is.
    try? steps.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
}
