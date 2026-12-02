// LoopFollow
// NightscoutContentView.swift

import SwiftUI
import UIKit

struct NightscoutContentView: View {
    @ObservedObject private var url = Storage.shared.url
    @ObservedObject private var token = Storage.shared.token

    // Open the configured site in the system browser when an embedded WebView
    // cannot complete a passkey (WebAuthn) sign-in. Never forward the API token
    // or query parameters from the Nightscout URL to the browser.
    private var browserURL: URL? {
        guard let parsed = URL(string: url.value.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(parsed.scheme?.lowercased() ?? ""),
              parsed.host != nil else {
            return nil
        }

        var components = URLComponents(url: parsed, resolvingAgainstBaseURL: false)
        components?.user = nil
        components?.password = nil
        components?.query = nil
        components?.fragment = nil
        return components?.url
    }

    var body: some View {
        if url.value.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "network")
                    .font(.system(size: 60))
                    .foregroundStyle(.secondary)
                Text("Please enter your Nightscout URL in Settings.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        } else {
            VStack(spacing: 0) {
                if let browserURL {
                    HStack {
                        Spacer()
                        Button {
                            UIApplication.shared.open(browserURL)
                        } label: {
                            Label("Im Browser öffnen", systemImage: "safari")
                                .font(.subheadline)
                        }
                        .buttonStyle(.bordered)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                    Divider()
                }

                NightscoutWebView()
                    // NightscoutViewController loads the page once in viewDidLoad,
                    // so recreate it when the URL or token changes.
                    .id(url.value + "|" + token.value)
            }
        }
    }
}

private struct NightscoutWebView: UIViewControllerRepresentable {
    func makeUIViewController(context _: Context) -> NightscoutViewController {
        NightscoutViewController()
    }

    func updateUIViewController(_ uiViewController: NightscoutViewController, context _: Context) {
        uiViewController.overrideUserInterfaceStyle = Storage.shared.appearanceMode.value.userInterfaceStyle
    }
}
