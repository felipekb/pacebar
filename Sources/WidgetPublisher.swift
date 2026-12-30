import Foundation
import WidgetKit

extension UsageStore {
    var widgetSnapshot: WidgetSnapshot {
        func balance(_ provider: Provider) -> WidgetBalance? {
            guard let value = reading(provider) else { return nil }
            return WidgetBalance(value, lastKnown: states[provider]?.problem != nil)
        }
        let setup = setupProviders
        return WidgetSnapshot(codex: balance(.codex), claude: balance(.claude), setup: setup.isEmpty ? nil : setup)
    }

    func publishWidgets(
        cache: WidgetCache? = nil,
        reload: (String) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0) }
    ) {
        do {
            // A locally signed app can have active WidgetKit timelines. Always finish
            // the write before asking the extension to reload, regardless of signing.
            let destination = try cache ?? WidgetCache.local()
            try destination.write(widgetSnapshot)
            reload(WidgetSnapshot.kind)
        } catch {
            message = "Couldn’t save the latest usage for desktop widgets."
        }
    }
}
