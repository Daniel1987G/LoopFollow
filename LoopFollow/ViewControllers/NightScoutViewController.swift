// LoopFollow
// NightScoutViewController.swift

import Combine
import UIKit
import WebKit

// The Nocturne login page is external content. Add only a Safari fallback on
// emma.dg-ns.net; never read credentials or pass the Nightscout API token to Safari.
private enum LoopFollowNocturneSafari {
    static let host = "emma.dg-ns.net"
    static let handler = "loopFollowOpenNocturneSafari"

    static let script = """
    (() => {
        if (window.location.hostname.toLowerCase() !== 'emma.dg-ns.net') return;
        if (window.__loopFollowSafariButtonInstalled) return;
        window.__loopFollowSafariButtonInstalled = true;

        function addSafariButton() {
            if (document.getElementById('loopfollow-nocturne-safari')) return;
            const passkey = document.querySelector('[data-testid="passkey-sign-in"]');
            const form = passkey && passkey.closest('form');
            const username = form && form.nextElementSibling;
            if (!username || username.tagName !== 'BUTTON' ||
                !username.textContent.includes('Sign in with username')) return;

            const button = document.createElement('button');
            button.id = 'loopfollow-nocturne-safari';
            button.type = 'button';
            button.className = username.className;
            button.textContent = 'In Safari öffnen';
            button.addEventListener('click', (event) => {
                event.preventDefault();
                window.webkit.messageHandlers.loopFollowOpenNocturneSafari.postMessage('open');
            });
            username.insertAdjacentElement('afterend', button);
        }

        addSafariButton();
        new MutationObserver(addSafariButton).observe(document.documentElement, {
            childList: true,
            subtree: true
        });
    })();
    """
}

// WKUserContentController retains message handlers. Use a weak proxy to avoid
// keeping the Nightscout view controller alive after its tab is dismissed.
private final class LoopFollowNocturneSafariHandler: NSObject, WKScriptMessageHandler {
    weak var owner: NightscoutViewController?

    init(owner: NightscoutViewController) {
        self.owner = owner
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == LoopFollowNocturneSafari.handler,
              message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host.lowercased() == LoopFollowNocturneSafari.host,
              message.body as? String == "open" else { return }

        owner?.openNocturneInSafari()
    }
}

class NightscoutViewController: UIViewController {
    var webView: WKWebView!
    private var cancellables = Set<AnyCancellable>()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        overrideUserInterfaceStyle = Storage.shared.appearanceMode.value.userInterfaceStyle

        // Create WKWebView programmatically
        let webConfiguration = WKWebViewConfiguration()
        webConfiguration.mediaTypesRequiringUserActionForPlayback = []
        webConfiguration.userContentController.add(
            LoopFollowNocturneSafariHandler(owner: self),
            name: LoopFollowNocturneSafari.handler
        )
        webConfiguration.userContentController.addUserScript(
            WKUserScript(
                source: LoopFollowNocturneSafari.script,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        webView = WKWebView(frame: .zero, configuration: webConfiguration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: safeArea.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor),
        ])

        // Listen for appearance setting changes
        Storage.shared.appearanceMode.$value
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.overrideUserInterfaceStyle = mode.userInterfaceStyle
            }
            .store(in: &cancellables)

        guard let myUrl = NightscoutUtils.constructURL(
            baseURL: Storage.shared.url.value,
            token: Storage.shared.token.value,
            endpoint: "",
            parameters: [:]
        ) else { return }

        let webpagePreferences = WKWebpagePreferences()
        webpagePreferences.allowsContentJavaScript = true
        webView.configuration.defaultWebpagePreferences = webpagePreferences

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.load(URLRequest(url: myUrl))

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(self, action: #selector(reloadWebView(_:)), for: .valueChanged)
        webView.scrollView.addSubview(refreshControl)
    }

    fileprivate func openNocturneInSafari() {
        // Only the configured Nocturne host is opened, without any API token,
        // URL query, fragments or authentication information.
        guard let configured = URLComponents(
            string: Storage.shared.url.value.trimmingCharacters(in: .whitespacesAndNewlines)
        ),
              configured.scheme?.lowercased() == "https",
              configured.host?.lowercased() == LoopFollowNocturneSafari.host,
              let safariURL = URL(string: "https://emma.dg-ns.net/") else { return }

        UIApplication.shared.open(safariURL)
    }

    @objc func reloadWebView(_ sender: UIRefreshControl) {
        clearWebCache()
        webView.reload()
        sender.endRefreshing()
    }

    func clearWebCache() {
        let dataStore = WKWebsiteDataStore.default()
        let cacheTypes = Set([WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache])
        let date = Date(timeIntervalSince1970: 0)
        dataStore.removeData(ofTypes: cacheTypes, modifiedSince: date) {
            print("Web cache cleared.")
        }
    }

    // this handles target=_blank links by opening them in the same view
    func webView(webView: WKWebView!, createWebViewWithConfiguration _: WKWebViewConfiguration!, forNavigationAction navigationAction: WKNavigationAction!, windowFeatures _: WKWindowFeatures!) -> WKWebView! {
        if let frame = navigationAction.targetFrame,
           frame.isMainFrame
        {
            return nil
        }
        // for _blank target or non-mainFrame target
        webView.load(navigationAction.request)
        return nil
    }
}

// MARK: - WKUIDelegate implementation

extension NightscoutViewController: WKNavigationDelegate, WKUIDelegate {
    func webView(_: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame _: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alertCtrl = UIAlertController(title: nil, message: message, preferredStyle: .alert)

        alertCtrl.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(true)
        })

        alertCtrl.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            completionHandler(false)
        })

        present(alertCtrl, animated: true)
    }

    func webView(_: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let _ = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    func webView(_: WKWebView, shouldStartLoadWith request: URLRequest) -> Bool {
        guard let url = request.url else {
            return false
        }

        LogManager.shared.log(category: .nightscout, message: "Web shouldStart: \(LogRedactor.url(url.absoluteString))", isDebug: true)
        return true
    }

    func webView(_ webView: WKWebView, createWebViewWith _: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures _: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }

        return nil
    }

    func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
        let javascript = """
        var meta = document.querySelector('meta[name="viewport"]');
        if (meta) {
            meta.setAttribute('content', 'width=device-width, initial-scale=0.9, maximum-scale=5.0, user-scalable=yes');
        }
        """

        webView.evaluateJavaScript(javascript)
    }
}
