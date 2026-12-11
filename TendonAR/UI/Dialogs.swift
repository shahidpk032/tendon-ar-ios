import UIKit

/// AlertDialog equivalents (title, message, list items, buttons) on top of UIAlertController.
enum Dialogs {
    static func top(_ base: UIViewController? = nil) -> UIViewController? {
        let root = base ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?.rootViewController
        if let p = root?.presentedViewController, !p.isBeingDismissed { return top(p) }
        if let n = root as? UINavigationController { return top(n.visibleViewController) ?? n }
        return root
    }

    struct Action {
        let title: String
        var style: UIAlertAction.Style = .default
        var handler: (() -> Void)? = nil
    }

    /// Presents after a short delay when another dialog is still closing (Android plan.post { }).
    static func present(_ vc: UIViewController, delay: Double = 0) {
        let go = {
            guard let t = top() else { return }
            if let pop = vc.popoverPresentationController {
                pop.sourceView = t.view
                pop.sourceRect = CGRect(x: t.view.bounds.midX, y: t.view.bounds.midY, width: 1, height: 1)
                pop.permittedArrowDirections = []
            }
            t.present(vc, animated: true)
        }
        if delay > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: go) }
        else if top() is UIAlertController { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: go) }
        else { go() }
    }

    static func alert(_ title: String, _ message: String?, _ actions: [Action] = [Action(title: "OK")], delay: Double = 0) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for x in actions { a.addAction(UIAlertAction(title: x.title, style: x.style) { _ in x.handler?() }) }
        present(a, delay: delay)
    }

    /// setItems(): one button per item plus extra buttons.
    static func list(_ title: String, _ message: String? = nil, items: [String], extra: [Action] = [Action(title: "Cancel", style: .cancel)],
                     delay: Double = 0, onPick: @escaping (Int) -> Void) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for (i, it) in items.enumerated() { a.addAction(UIAlertAction(title: it, style: .default) { _ in onPick(i) }) }
        for x in extra { a.addAction(UIAlertAction(title: x.title, style: x.style) { _ in x.handler?() }) }
        present(a, delay: delay)
    }

    static func share(_ url: URL) {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        present(vc, delay: 0.1)
    }
}
