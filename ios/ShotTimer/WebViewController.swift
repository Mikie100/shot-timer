import UIKit
import WebKit

/// Loads the bundled page and relays its messages to the native audio engine.
///
/// The page posts `{cmd: ...}` objects to `window.webkit.messageHandlers.timer`:
///   mic {on}            turn the microphone on or off
///   arm {delay, pars, thr, dead, lat, tone, blen, vol}   start a string
///   stop                end the string and cancel pending beeps
///   set {thr, dead, lat}   detection settings changed
///   test {tone, blen, vol} play one beep
///   wake {on}           keep the screen awake
///   copy {text}         put text on the clipboard
/// The engine answers through `window.stNative.shot/level/beep/mic`.
final class WebViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: WKWebView!
    private let engine = ShotEngine()

    override func loadView() {
        let content = WKUserContentController()
        content.add(WeakMessageHandler(self), name: "timer")

        let config = WKWebViewConfiguration()
        config.userContentController = content
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        engine.send = { [weak self] js in
            self?.webView.evaluateJavaScript(js, completionHandler: nil)
        }
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else {
            webView.loadHTMLString("<p style='font:20px system-ui;padding:40px'>web/index.html is missing from the app bundle.</p>", baseURL: nil)
            return
        }
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "mic":
            if (body["on"] as? Bool) ?? true { engine.micOn() } else { engine.micOff() }
        case "arm":
            engine.arm(ShotEngine.Config(body), delay: Self.number(body["delay"]) ?? 2,
                       pars: (body["pars"] as? [NSNumber])?.map { $0.doubleValue } ?? [])
        case "stop":
            engine.stopString()
        case "set":
            engine.update(ShotEngine.Config(body))
        case "test":
            engine.testBeep(ShotEngine.Config(body))
        case "wake":
            UIApplication.shared.isIdleTimerDisabled = (body["on"] as? Bool) ?? false
        case "copy":
            UIPasteboard.general.string = body["text"] as? String
        default:
            break
        }
    }

    /// Keep the bundled pages in the app; open web links (GitHub, etc.) in Safari.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" || scheme == "mailto" {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
}

/// WKUserContentController keeps a strong reference to its handlers; this breaks the cycle.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
