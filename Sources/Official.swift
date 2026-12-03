import SwiftUI

// For testers, once: Search is on the App Store now. Shown only on a
// TestFlight build, and only once the App Store really has it, so the
// build can go out the day the review passes and say nothing before.

enum Official {
    /// The App Store's page for Search.
    static let appID = "6836551219"
    static let store = URL(string: "itms-apps://apps.apple.com/app/id\(appID)")!

    /// Installed from TestFlight: its receipt is the sandbox one.
    static var onTestFlight: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    private static let seenKey = "officialNoticeSeen"
    /// Launched with `-showOfficialNotice YES`: shown whatever, to look at.
    private static var forced: Bool { UserDefaults.standard.bool(forKey: "showOfficialNotice") }

    static var seen: Bool {
        get { UserDefaults.standard.bool(forKey: seenKey) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey) }
    }

    /// Whether to show the notice now. Asks Apple's public lookup whether
    /// the app is live; sends nothing but the app's own id.
    static func due() async -> Bool {
        if forced { return true }
        guard onTestFlight, !seen else { return false }
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(appID)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let count = reply["resultCount"] as? Int
        else { return false }
        return count > 0
    }
}

/// What a tester sees: the official app is out, a button to it, and leave
/// to stay on TestFlight.
struct OfficialNotice: View {
    var done: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "checkmark.seal")
                .font(.scaled(38, weight: .light))
                .foregroundStyle(Palette.ink)
                .frame(width: 92, height: 92)
                .glass(Circle(), else: Palette.wash)
                .padding(.top, 34)

            Text("Search is on the App Store")
                .font(.scaled(24, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 20)

            VStack(spacing: 12) {
                Text("The official version is out. It's the stable one, with the bugs you reported fixed. Installing it replaces this TestFlight build; your tabs, pins and settings stay.")
                Text("You can also stay on TestFlight: new builds come here first, and they can be a little rougher.")
            }
            .font(.scaled(15))
            .foregroundStyle(Palette.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 30)
            .padding(.top, 12)

            Spacer(minLength: 24)

            Button {
                Feel.tick()
                openURL(Official.store)
                done()
            } label: {
                Text("Get it on the App Store")
                    .font(.scaled(16, weight: .semibold))
                    .foregroundStyle(Palette.ground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Palette.ink, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)

            Button {
                Feel.tick()
                done()
            } label: {
                Text("Stay on TestFlight")
                    .font(.scaled(16, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .glass(Capsule(), interactive: true, else: Palette.wash)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .background(Palette.ground.ignoresSafeArea())
    }
}
