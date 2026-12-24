import UIKit
import WebKit
import UniformTypeIdentifiers

@main
class App: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = Scene.self
        return config
    }
}

class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = Browser()
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class Browser: UIViewController, UITextFieldDelegate, UIDocumentPickerDelegate, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
    private let engine = WKWebExtensionController()
    private let address = UITextField()
    private let bar = UIStackView()
    private var web: WKWebView!
    private var regular = [NSLayoutConstraint]()
    private var expanded = [NSLayoutConstraint]()
    private var immersive = false
    private var installed: [(String, WKWebExtensionContext, URL)] = []
    override var prefersStatusBarHidden: Bool { immersive }
    override var prefersHomeIndicatorAutoHidden: Bool { immersive }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let config = WKWebViewConfiguration()
        config.webExtensionController = engine
        config.allowsInlineMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.contentInsetAdjustmentBehavior = .never
        address.delegate = self
        address.placeholder = "Site ou busca"
        address.keyboardType = .webSearch
        address.autocapitalizationType = .none
        address.autocorrectionType = .no
        address.returnKeyType = .go
        address.borderStyle = .roundedRect
        address.clearButtonMode = .whileEditing
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        func button(_ icon: String, _ label: String, _ action: Selector) {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: icon), for: .normal)
            b.accessibilityLabel = label
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.addTarget(self, action: action, for: .touchUpInside)
            bar.addArrangedSubview(b)
        }
        bar.alignment = .center
        button("chevron.left", "Voltar", #selector(back))
        bar.addArrangedSubview(address)
        button("arrow.clockwise", "Recarregar", #selector(refresh))
        button("puzzlepiece.extension", "Extensões", #selector(extensionsMenu))
        button("arrow.up.left.and.arrow.down.right", "Tela cheia", #selector(full))
        view.addSubview(web)
        view.addSubview(bar)
        web.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            bar.heightAnchor.constraint(equalToConstant: 52)
        ])
        regular = [web.topAnchor.constraint(equalTo: safe.topAnchor),
                   web.bottomAnchor.constraint(equalTo: bar.topAnchor),
                   web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                   web.trailingAnchor.constraint(equalTo: safe.trailingAnchor)]
        expanded = [web.topAnchor.constraint(equalTo: view.topAnchor),
                    web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                    web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    web.trailingAnchor.constraint(equalTo: view.trailingAnchor)]
        NSLayoutConstraint.activate(regular)
        let exit = UITapGestureRecognizer(target: self, action: #selector(showBar))
        exit.numberOfTouchesRequired = 2
        exit.delegate = self
        exit.cancelsTouchesInView = false
        view.addGestureRecognizer(exit)
        web.load(URLRequest(url: URL(string: "https://example.com")!))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    @objc private func back() { web.goBack() }
    @objc private func refresh() { web.reload() }
    @objc private func full() { layout(true) }
    @objc private func showBar() { layout(false) }
    override func accessibilityPerformEscape() -> Bool {
        guard immersive else { return false }
        showBar()
        return true
    }
    private func layout(_ full: Bool) {
        guard immersive != full else { return }
        view.endEditing(true)
        immersive = full
        bar.isHidden = full
        NSLayoutConstraint.deactivate(full ? regular : expanded)
        NSLayoutConstraint.activate(full ? expanded : regular)
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
    }
    func textFieldShouldReturn(_ field: UITextField) -> Bool {
        let text = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        field.resignFirstResponder()
        guard !text.isEmpty else { return true }
        let input = text.contains("://") ? text : "https://" + text
        if !text.contains(" "), let url = URL(string: input),
           let host = url.host, host.contains(".") || host == "localhost",
           ["https","http"].contains(url.scheme?.lowercased() ?? "") {
            web.load(URLRequest(url: url))
        } else {
            var search = URLComponents(string: "https://duckduckgo.com/")!
            search.queryItems = [URLQueryItem(name: "q", value: text)]
            if let url = search.url { web.load(URLRequest(url: url)) }
        }
        return true
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if !address.isEditing { address.text = webView.url?.absoluteString }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }
    private func alert(_ title: String, _ message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        showBar()
        alert("Falha ao abrir o site", error.localizedDescription)
    }
    @objc private func extensionsMenu() {
        let a = UIAlertController(title: "Extensões", message: "Ativas até encerrar a sessão. A página será recarregada ao alterar extensões.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Importar ZIP", style: .default) { _ in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
            picker.delegate = self
            self.present(picker, animated: true)
        })
        for (name, context, file) in installed {
            a.addAction(UIAlertAction(title: "Remover " + name, style: .destructive) { _ in
                do {
                    try self.engine.unload(context)
                    self.installed.removeAll { $0.1 === context }
                    try? FileManager.default.removeItem(at: file)
                    self.web.reload()
                } catch { self.alert("Erro", error.localizedDescription) }
            })
        }
        a.addAction(UIAlertAction(title: "Fechar", style: .cancel))
        present(a, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let source = urls.first else { return }
        controller.dismiss(animated: true) {
            Task { await self.review(source) }
        }
    }
    private func review(_ source: URL) async {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        do {
            try fm.copyItem(at: source, to: file)
            let ext = try await WKWebExtension(resourceBaseURL: file)
            let name = ext.displayName ?? source.lastPathComponent
            let sites = ext.allRequestedMatchPatterns.map { $0.string }.sorted()
            let permissions = ext.requestedPermissions.map { $0.rawValue }.sorted()
            let details = "Pode ler e alterar dados nos sites indicados. Ative apenas código confiável.\n\nSites: " + (sites.isEmpty ? "nenhum" : sites.joined(separator: ", ")) + "\nPermissões: " + (permissions.isEmpty ? "nenhuma" : permissions.joined(separator: ", "))
            let a = UIAlertController(title: name, message: details, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in try? fm.removeItem(at: file) })
            a.addAction(UIAlertAction(title: "Permitir nesta sessão", style: .default) { _ in
                let context = WKWebExtensionContext(for: ext)
                context.grantedPermissionMatchPatterns = Dictionary(uniqueKeysWithValues: ext.allRequestedMatchPatterns.map { ($0, Date.distantFuture) })
                context.grantedPermissions = Dictionary(uniqueKeysWithValues: ext.requestedPermissions.map { ($0, Date.distantFuture) })
                do {
                    try self.engine.load(context)
                    self.installed.append((name, context, file))
                    self.web.reload()
                } catch {
                    try? fm.removeItem(at: file)
                    self.alert("Falha ao ativar", error.localizedDescription)
                }
            })
            present(a, animated: true)
        } catch {
            try? fm.removeItem(at: file)
            alert("Falha ao importar", error.localizedDescription)
        }
    }
}
