import StoreKit
import SwiftUI

/// Optional tips (decision 0034): three consumables that unlock nothing.
/// StoreKit 2 only; nothing about a purchase is stored or sent anywhere.
@MainActor @Observable final class TipJar {
    static let shared = TipJar()

    /// Created in App Store Connect with these IDs; prices come from there.
    nonisolated static let productIDs = [
        "io.github.jangmyun.openink.tip.small",
        "io.github.jangmyun.openink.tip.medium",
        "io.github.jangmyun.openink.tip.large",
    ]

    enum LoadState {
        case loading
        /// The tips, cheapest first.
        case loaded([Product])
        /// Offline, or the products aren't live yet: the section hides the buttons.
        case unavailable(reason: String)
    }

    private(set) var state = LoadState.loading
    private var isLoading = false

    enum Outcome { case thanked, quiet, failed }

    /// Loads the products once per launch; again only after a failure.
    func loadIfNeeded() async {
        if case .loaded = state { return }
        await load()
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        state = .loading
        do {
            let products = try await Product.products(for: Self.productIDs)
                .filter { Self.productIDs.contains($0.id) }
                .sorted { $0.price < $1.price }
            state = products.isEmpty ? .unavailable(reason: "no products returned") : .loaded(products)
        } catch {
            state = .unavailable(reason: error.localizedDescription)
        }
    }

    /// Buys a tip. A verified transaction is finished and thanked; a cancelled
    /// or pending (Ask to Buy) purchase says nothing; an error says it failed.
    func buy(_ product: Product) async -> Outcome {
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                return .thanked
            case .success(.unverified(let transaction, _)):
                // StoreKit couldn't verify it: no thank-you. A tip delivers
                // nothing either way, so finish it so it doesn't come back.
                await transaction.finish()
                return .quiet
            case .userCancelled, .pending:
                return .quiet
            @unknown default:
                return .quiet
            }
        } catch {
            return .failed
        }
    }

    // MARK: Transactions outside a purchase

    private static var listeners: [Task<Void, Never>] = []

    /// Called at launch: finishes tips left unfinished (a purchase interrupted
    /// by a crash or a lost connection, Ask to Buy approved later), so none
    /// stays pending. Tips deliver nothing, so finishing is all.
    static func finishTransactions() {
        guard listeners.isEmpty else { return }
        listeners = [
            Task.detached(priority: .background) {
                for await result in StoreKit.Transaction.updates { await finish(result) }
            },
            Task.detached(priority: .background) {
                for await result in StoreKit.Transaction.unfinished { await finish(result) }
            },
        ]
    }

    static var isListening: Bool { !listeners.isEmpty }

    private nonisolated static func finish(_ result: VerificationResult<StoreKit.Transaction>) async {
        let transaction = result.unsafePayloadValue
        guard productIDs.contains(transaction.productID) else { return }
        await transaction.finish()
    }
}

/// The "Support OpenInk" section near the bottom of Settings: one line on
/// what tips are, the three tips with their App Store prices, and a short
/// thank-you. Nothing else in the app mentions tips (0034).
struct TipJarSection: View {
    @State private var jar = TipJar.shared
    @State private var buying: Product.ID?
    @State private var outcome: TipJar.Outcome?

    /// The first row's ID, for scrolling Settings to the section.
    static let scrollID = "tips"

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink)
                Text("OpenInk는 무료 오픈소스 앱입니다. 팁은 개발을 응원하는 데 쓰이며, 팁으로 잠금 해제되는 기능은 없습니다.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
            .id(Self.scrollID)

            switch jar.state {
            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("팁 불러오는 중…")
                        .foregroundStyle(.secondary)
                }
            case .unavailable:
                Label {
                    Text("지금은 팁을 불러올 수 없습니다. 인터넷 연결을 확인한 뒤 다시 시도해 주세요.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(.secondary)
                }
                Button("다시 시도") { Task { await jar.load() } }
            case .loaded(let products):
                ForEach(products) { product in
                    row(product)
                }
            }

            switch outcome {
            case .thanked:
                Label("고맙습니다! 보내 주신 팁은 OpenInk 개발에 큰 힘이 됩니다.", systemImage: "sparkles")
                    .foregroundStyle(.pink)
            case .failed:
                Label("팁을 보내지 못했습니다. 잠시 후 다시 시도해 주세요.", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            case .quiet, nil:
                EmptyView()
            }
        } header: {
            Text("OpenInk 응원하기")
        }
        .task { await jar.loadIfNeeded() }
        #if DEBUG
        .task { await DebugTips.runIfRequested(jar) }
        #endif
    }

    private func row(_ product: Product) -> some View {
        Button {
            buying = product.id
            outcome = nil
            Task {
                outcome = await jar.buy(product)
                buying = nil
            }
        } label: {
            HStack {
                Label {
                    Text(product.displayName)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: Self.symbol(for: product.id))
                }
                Spacer()
                if buying == product.id {
                    ProgressView()
                } else {
                    Text(product.displayPrice)
                        .monospacedDigit()
                        .fontWeight(.semibold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.tint.opacity(0.12)))
                }
            }
        }
        .disabled(buying != nil)
    }

    private static func symbol(for id: Product.ID) -> String {
        switch id {
        case TipJar.productIDs[0]: "cup.and.saucer.fill"
        case TipJar.productIDs[1]: "takeoutbag.and.cup.and.straw.fill"
        default: "gift.fill"
        }
    }
}
