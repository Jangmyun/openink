#if DEBUG
import StoreKit
import SwiftUI

/// `-debugUI tips`: Settings opens scrolled to "Support OpenInk" (for a
/// screenshot). Waits for the products to load and logs `tips PASS/FAIL`
/// with what StoreKit returned. Never buys anything. With no products live
/// for the running bundle ID (and no StoreKit configuration, which only Xcode
/// runs use) StoreKit returns none: the section must then hide the buttons
/// and show its note, and the log says so.
enum DebugTips {
    @MainActor static func runIfRequested(_ jar: TipJar) async {
        guard DebugLaunch.ui == "tips" else { return }
        let clock = ContinuousClock()
        let start = clock.now
        while case .loading = jar.state, clock.now - start < .seconds(20) {
            try? await Task.sleep(for: .milliseconds(200))
        }
        var failures: [String] = []
        let products: String
        switch jar.state {
        case .loading:
            failures.append("still loading after 20 s")
            products = "products: unknown"
        case .unavailable(let reason):
            products = "products loaded: 0 of \(TipJar.productIDs.count) (\(reason)); buttons hidden, unavailable note shown"
        case .loaded(let list):
            let ids = list.map(\.id)
            if Set(ids) != Set(TipJar.productIDs) { failures.append("got \(ids), want \(TipJar.productIDs)") }
            if list.map(\.price) != list.map(\.price).sorted() { failures.append("not cheapest first") }
            if list.contains(where: { $0.type != .consumable }) { failures.append("not all consumable") }
            if list.contains(where: { $0.displayPrice.isEmpty || $0.displayName.isEmpty }) { failures.append("empty name or price") }
            products = "products loaded: \(list.count) of \(TipJar.productIDs.count): "
                + list.map { "\($0.id) \"\($0.displayName)\" \($0.displayPrice)" }.joined(separator: ", ")
        }
        if !TipJar.isListening { failures.append("Transaction.updates listener not started") }
        let elapsed = clock.now - start
        print("[OpenInk] tips \(failures.isEmpty ? "PASS" : "FAIL"): \(products); listener on: \(TipJar.isListening); settled in \(elapsed.formatted(.units(allowed: [.seconds, .milliseconds])))"
              + (failures.isEmpty ? "" : "; failures: \(failures.joined(separator: "; "))"))
        let strings = [
            String(localized: "OpenInk 응원하기"),
            String(localized: "OpenInk는 무료 오픈소스 앱입니다. 팁은 개발을 응원하는 데 쓰이며, 팁으로 잠금 해제되는 기능은 없습니다."),
            String(localized: "팁 불러오는 중…"),
            String(localized: "지금은 팁을 불러올 수 없습니다. 인터넷 연결을 확인한 뒤 다시 시도해 주세요."),
            String(localized: "다시 시도"),
            String(localized: "고맙습니다! 보내 주신 팁은 OpenInk 개발에 큰 힘이 됩니다."),
            String(localized: "팁을 보내지 못했습니다. 잠시 후 다시 시도해 주세요."),
        ]
        print("[OpenInk] tips strings: \(strings.joined(separator: " | "))")
    }
}
#endif
