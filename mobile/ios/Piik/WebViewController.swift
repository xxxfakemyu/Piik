import UIKit
import WebKit

/// Native chrome around the shared Piik Web application.
///
/// The WebView owns the room UI, camera, voice and page permissions; this
/// controller owns navigation, system-level lifecycle and the entry URL.
/// Behavior mirrors the Android `AppWebView` / `WebViewActivity` shell.
final class WebViewController: UIViewController {
    private let runtime: PiikRuntimeProtocol

    private var webView: WKWebView!
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let backButton = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), style: .plain, target: nil, action: nil)
    private let forwardButton = UIBarButtonItem(image: UIImage(systemName: "chevron.right"), style: .plain, target: nil, action: nil)
    private let reloadButton = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), style: .plain, target: nil, action: nil)

    private var progressObservation: NSKeyValueObservation?
    private var backObservation: NSKeyValueObservation?
    private var forwardObservation: NSKeyValueObservation?

    init(runtime: PiikRuntimeProtocol) {
        self.runtime = runtime
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Use the programmatic entry point")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Piik"
        view.backgroundColor = .systemBackground

        configureWebView()
        layout()
        configureToolbar()
        observeWebView()

        do {
            try runtime.start()
            webView.load(URLRequest(url: runtime.entryURL))
        } catch {
            presentFailure(message: error.localizedDescription, retry: { [weak self] in
                self?.reload()
            })
        }
    }

    // MARK: - Setup

    private func configureWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptEnabled = true
        configuration.mediaPlaybackRequiresUserAction = false

        webView = WKWebView(frame: view.bounds, configuration: configuration)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    private func layout() {
        view.addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        progressView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2)
        ])
    }

    private func configureToolbar() {
        backButton.target = self
        backButton.action = #selector(goBack)
        forwardButton.target = self
        forwardButton.action = #selector(goForward)
        reloadButton.target = self
        reloadButton.action = #selector(reload)
        navigationItem.leftBarButtonItems = [backButton, forwardButton]
        navigationItem.rightBarButtonItems = [reloadButton]
    }

    private func observeWebView() {
        progressObservation = webView.observe(\.estimatedProgress, options: .new) { [weak self] view, _ in
            guard let self else { return }
            self.progressView.progress = Float(view.estimatedProgress)
            self.progressView.isHidden = view.estimatedProgress >= 1
        }
        backObservation = webView.observe(\.canGoBack, options: .new) { [weak self] view, _ in
            self?.backButton.isEnabled = view.canGoBack
        }
        forwardObservation = webView.observe(\.canGoForward, options: .new) { [weak self] view, _ in
            self?.forwardButton.isEnabled = view.canGoForward
        }
    }

    // MARK: - Actions

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    @objc private func reload() {
        webView.reload()
    }

    /// Handle `piik://` wake-up URLs. Waking the App never approves a site or
    /// starts a capture session; consent is confirmed in the active page.
    func activate(_ url: URL) {
        guard url.scheme == "piik" else { return }
        // TODO(M4): wire capture-consent wake-up to the runtime pending request.
    }

    private func presentFailure(message: String, retry: (() -> Void)?) {
        let alert = UIAlertController(title: NSLocalizedString("Piik", comment: "Alert title"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "Dismiss"), style: .default))
        if let retry {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Retry", comment: "Retry load"), style: .default, handler: { _ in retry() }))
        }
        present(alert, animated: true)
    }
}

// MARK: - WKNavigationDelegate

extension WebViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        guard let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }

        if scheme == "piik" {
            decisionHandler(.cancel)
            return
        }
        if scheme != "http", scheme != "https" {
            // Mail, tel and other native schemes hand off to the system.
            if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url, options: [:])
            }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        presentFailure(message: error.localizedDescription, retry: { [weak self] in
            self?.reload()
        })
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        presentFailure(message: error.localizedDescription, retry: { [weak self] in
            self?.reload()
        })
    }
}

// MARK: - WKUIDelegate

extension WebViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Popups leave the in-app shell rather than opening a second WebView.
        if let url = navigationAction.request.url, UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:])
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        // The requesting page owns camera/microphone consent; the shell grants
        // the web origin, matching the Android permission-owner boundary.
        decisionHandler(.grant)
    }
}
