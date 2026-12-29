import UIKit
import UserNotifications
import WebKit
import WidgetKit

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
    private let signInHosts: Set<String> = ["p3rl-f2bd4.firebaseapp.com", "accounts.google.com", "accounts.youtube.com"]
    private var popups: [WKWebView: UILabel] = [:]
    private var wantedIcon: String?
    private var iconTries = 0
    private let widgetQueue = DispatchQueue(label: "app.p3rl.widgets")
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
        config.userContentController.add(self, name: "p3wid")
        let missing = WidgetStore.missing()
        if !missing.isEmpty { // the page remembers what it has sent and would not send it again
            let source = "try { const q = JSON.parse(localStorage.p3wid || '{}'); for (const k of '\(missing.joined(separator: " "))'.split(' ')) delete q[k]; localStorage.p3wid = JSON.stringify(q) } catch (e) {}"
            config.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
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

    // Only P3RL and its sign-in pages open in here. Links the player taps to other sites open in Safari, anything else is stopped.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false || isAllowed(action.request.url) {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated, let url = action.request.url, ["http", "https"].contains(url.scheme) {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    private func isAllowed(_ url: URL?) -> Bool {
        guard let url = url, url.absoluteString != "about:blank", url.scheme != "blob" else { return true }
        guard url.scheme == "https", let host = url.host else { return false }
        // Google passes through its country address while signing in, for example accounts.google.co.uk.
        return host == home.host || signInHosts.contains(host)
            || host.range(of: #"^accounts\.google\.((com|co)\.)?[a-z]{2}$"#, options: .regularExpression) != nil
    }

    // Sign-in pop-ups (window.open) open on top of the app, with the address of the page and a Close button, and close themselves when done.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard isAllowed(action.request.url) else { return nil }
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.navigationDelegate = self
        popup.uiDelegate = self
        let panel = UIView(frame: view.bounds)
        panel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        panel.backgroundColor = self.webView.backgroundColor
        let address = UILabel()
        address.textColor = .white
        address.font = .preferredFont(forTextStyle: .subheadline)
        address.textAlignment = .right
        address.lineBreakMode = .byTruncatingHead   // the end of an address says whose site it is
        let close = UIButton(type: .system, primaryAction: UIAction(title: "Close") { [weak self, weak popup] _ in
            if let popup = popup { self?.webViewDidClose(popup) }
        })
        close.tintColor = .white
        close.setContentHuggingPriority(.required, for: .horizontal)
        close.setContentCompressionResistancePriority(.required, for: .horizontal)
        for part in [address, close, popup] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            panel.addSubview(part)
        }
        let safe = panel.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            close.topAnchor.constraint(equalTo: safe.topAnchor),
            close.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            close.heightAnchor.constraint(equalToConstant: 44),
            address.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            address.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: 12),
            address.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            popup.topAnchor.constraint(equalTo: close.bottomAnchor),
            popup.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            popup.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            popup.bottomAnchor.constraint(equalTo: panel.bottomAnchor)
        ])
        view.addSubview(panel)
        popups[popup] = address
        return popup
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        popups[webView]?.text = webView.url?.host
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard popups.removeValue(forKey: webView) != nil else { return }
        webView.superview?.removeFromSuperview()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == home.host else { return }
        switch message.name {
        case "p3hap": vibrate(message)
        case "p3icon": changeIcon(message)
        case "p3wid": saveWidget(message)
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

    // The Home Screen icon follows the theme: 0 is Makoto's, the app's own icon.
    private let icons = [nil, "AppIconKotone", "AppIconAkihiko", "AppIconMitsuru", "AppIconYukari", "AppIconJunpei", "AppIconFuuka", "AppIconKen", "AppIconAigis", "AppIconShinjiro", "AppIconKoromaru"]
    private func changeIcon(_ message: WKScriptMessage) {
        guard let mode = (message.body as? NSNumber)?.intValue, icons.indices.contains(mode) else { return }
        wantedIcon = icons[mode]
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

    // Widgets: P3RL draws their pictures and sends them one by one, each with the time from which it counts.
    #if P3TEST
    private let testLabel = UILabel()
    private func showTest(_ text: String) {
        testLabel.text = text
        testLabel.numberOfLines = 0
        testLabel.font = .systemFont(ofSize: 11)
        testLabel.textColor = .white
        testLabel.backgroundColor = .black
        testLabel.frame = CGRect(x: 8, y: 120, width: view.bounds.width - 16, height: 110)
        view.addSubview(testLabel)
    }
    #endif

    private func saveWidget(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        widgetQueue.async {
            guard let kind = WidgetStore.save(body) else { return }
            #if P3TEST
            let about = WidgetStore.about
            DispatchQueue.main.async { self.showTest(about) }
            #endif
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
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
