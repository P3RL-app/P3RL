import UIKit
import UserNotifications
import WebKit

// P3RL for iPhone: a full-screen web view of the P3RL web app, so it always runs the newest version.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = WebViewController()
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let home = URL(string: "https://p3rl-app.github.io/P3RL/")!
    private var webView: WKWebView!
    private var popups: [WKWebView] = []
    private var wantedIcon: String?
    private var iconTries = 0
    private let tick = UISelectionFeedbackGenerator()
    private let taps = [UIImpactFeedbackGenerator(style: .light), UIImpactFeedbackGenerator(style: .medium), UIImpactFeedbackGenerator(style: .heavy)]

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.userContentController.add(self, name: "p3rem")
        config.userContentController.add(self, name: "p3hap")
        config.userContentController.add(self, name: "p3icon")
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.035, green: 0.075, blue: 0.18, alpha: 1)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        webView.load(URLRequest(url: home))
        NotificationCenter.default.addObserver(self, selector: #selector(applyIcon), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    // Links the player taps to other sites open in Safari; the app's own pages and sign-in pages stay here.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, webView === self.webView, let url = action.request.url,
           let host = url.host, host != home.host, !isSignIn(host) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    private func isSignIn(_ host: String) -> Bool {
        host.hasSuffix("firebaseapp.com") || host.hasSuffix("google.com") || host.hasSuffix("googleapis.com")
    }

    // Sign-in pop-ups (window.open) open on top of the app and close themselves when done.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let popup = WKWebView(frame: view.bounds, configuration: configuration)
        popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        popup.navigationDelegate = self
        popup.uiDelegate = self
        view.addSubview(popup)
        popups.append(popup)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard webView !== self.webView else { return }
        webView.removeFromSuperview()
        popups.removeAll { $0 === webView }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == home.host else { return }
        switch message.name {
        case "p3hap": vibrate(message)
        case "p3icon": changeIcon(message)
        default: remind(message)
        }
    }

    // Vibration: 0 is a tiny tick, 1 a light tap, 2 a medium one, 3 a heavy one.
    private func vibrate(_ message: WKScriptMessage) {
        guard let level = (message.body as? NSNumber)?.intValue, (0...3).contains(level) else { return }
        if level == 0 {
            tick.selectionChanged()
            tick.prepare()
        } else {
            taps[level - 1].impactOccurred()
            taps[level - 1].prepare()
        }
    }

    // The Home Screen icon follows the app: 1 is the pink Kotone icon, anything else the blue one.
    private func changeIcon(_ message: WKScriptMessage) {
        guard let mode = (message.body as? NSNumber)?.intValue else { return }
        wantedIcon = mode == 1 ? "AppIconKotone" : nil
        iconTries = 5
        applyIcon()
    }

    // iOS often refuses the first try ("Resource temporarily unavailable") and always while the app is not in front, so try again.
    @objc private func applyIcon() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(applyIcon), object: nil)
        let app = UIApplication.shared
        guard iconTries > 0, app.supportsAlternateIcons, app.applicationState == .active, app.alternateIconName != wantedIcon else { return }
        iconTries -= 1
        app.setAlternateIconName(wantedIcon) { [weak self] error in
            guard error != nil else { return }
            DispatchQueue.main.async { self?.perform(#selector(WebViewController.applyIcon), with: nil, afterDelay: 1.5) }
        }
    }

    // Calendar and shift reminders: P3RL sends the next two weeks, iOS shows them even while the app is closed.
    private func remind(_ message: WKScriptMessage) {
        guard message.name == "p3rem",
              let list = (message.body as? [String: Any])?["list"] as? [[String: Any]] else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard !list.isEmpty else { return }
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            guard allowed else { return }
            for item in list.prefix(60) {
                guard let id = item["id"] as? String, let at = (item["at"] as? NSNumber)?.doubleValue,
                      let title = item["title"] as? String, let body = item["body"] as? String else { continue }
                let wait = at / 1000 - Date().timeIntervalSince1970
                guard wait > 1 else { continue }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            }
        }
    }

    // If iOS stops the page in the background, load it again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}
