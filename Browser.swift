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
    private let search = UIStackView()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private var observations = [NSKeyValueObservation]()
    private let identity = UIImageView()
    private let refreshButton = UIButton(type: .system)
    private var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("Extensions", isDirectory: true) }
    private func glass(_ content: UIView) -> UIView {
        let effect: UIVisualEffect
        if #available(iOS 26.0, *) {
            effect = UIGlassEffect(style: .regular)
        } else { effect = UIBlurEffect(style: .systemMaterial) }
        let container = UIVisualEffectView(effect: effect)
        container.layer.cornerRadius = 25
        container.clipsToBounds = true
        container.contentView.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.contentView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.contentView.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.contentView.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.contentView.bottomAnchor)
        ])
        return container
    }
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
        address.placeholder = "Buscar ou digitar site"
        address.accessibilityLabel = "Endereço ou busca"
        address.font = .systemFont(ofSize: 16, weight: .medium)
        address.textAlignment = .center
        address.clearButtonMode = .whileEditing
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        address.setContentHuggingPriority(.defaultLow, for: .horizontal)
        func button(_ icon: String, _ label: String, _ action: Selector, _ b: UIButton = UIButton(type: .system)) -> UIButton {
            b.setImage(UIImage(systemName: icon), for: .normal)
            b.tintColor = .label
            b.accessibilityLabel = label
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.addTarget(self, action: action, for: .touchUpInside)
            return b
        }
        bar.spacing = 8
        bar.addArrangedSubview(glass(button("chevron.left", "Voltar", #selector(back))))
        search.addArrangedSubview(button("puzzlepiece.extension", "Extensões", #selector(extensionsMenu)))
        identity.contentMode = .scaleAspectFit
        identity.tintColor = .secondaryLabel
        identity.widthAnchor.constraint(equalToConstant: 14).isActive = true
        search.addArrangedSubview(identity)
        search.addArrangedSubview(address)
        search.addArrangedSubview(button("arrow.clockwise", "Recarregar", #selector(refresh), refreshButton))
        let capsule = glass(search)
        bar.addArrangedSubview(capsule)
        bar.addArrangedSubview(glass(button("arrow.up.left.and.arrow.down.right", "Tela cheia", #selector(full))))
        progress.isUserInteractionEnabled = false
        progress.trackTintColor = .clear
        progress.translatesAutoresizingMaskIntoConstraints = false
        search.addSubview(progress)
        NSLayoutConstraint.activate([
            progress.leadingAnchor.constraint(equalTo: search.leadingAnchor, constant: 16),
            progress.trailingAnchor.constraint(equalTo: search.trailingAnchor, constant: -16),
            progress.bottomAnchor.constraint(equalTo: search.bottomAnchor, constant: -2)
        ])
        observations = [web.observe(\.estimatedProgress, options: [.initial,.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.syncBar() }
        }, web.observe(\.url, options: [.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.syncBar() }
        }, web.observe(\.isLoading, options: [.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.syncBar() }
        }]
        engine.delegate = self
        view.addSubview(web)
        view.addSubview(bar)
        web.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
            bar.heightAnchor.constraint(equalToConstant: 50)
        ])
        regular = [web.topAnchor.constraint(equalTo: safe.topAnchor),
                   web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                   web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                   web.trailingAnchor.constraint(equalTo: safe.trailingAnchor)]
        expanded = [web.topAnchor.constraint(equalTo: view.topAnchor),
                    web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                    web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    web.trailingAnchor.constraint(equalTo: view.trailingAnchor)]
        NSLayoutConstraint.activate(regular)
        let exit = UITapGestureRecognizer(target: self, action: #selector(showBar))
        exit.numberOfTouchesRequired = 3
        exit.delegate = self
        exit.cancelsTouchesInView = false
        view.addGestureRecognizer(exit)
        Task { await start() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let inset = immersive ? 0 : max(0, view.bounds.maxY - bar.frame.minY + 8)
        if web.scrollView.contentInset.bottom != inset {
            web.scrollView.contentInset.bottom = inset
            web.scrollView.verticalScrollIndicatorInsets.bottom = inset
        }
    }
    private func syncBar() {
        progress.isHidden = !web.isLoading
        progress.progress = Float(web.estimatedProgress)
        refreshButton.setImage(UIImage(systemName: web.isLoading ? "xmark" : "arrow.clockwise"), for: .normal)
        refreshButton.accessibilityLabel = web.isLoading ? "Parar" : "Recarregar"
        guard !address.isEditing else { return }
        address.text = web.url?.host ?? web.url?.absoluteString
        identity.image = UIImage(systemName: web.url?.scheme == "https" ? "lock.fill" : "exclamationmark.triangle")
    }
    func textFieldDidBeginEditing(_ field: UITextField) {
        field.text = web.url?.absoluteString
        field.textAlignment = .left
        setEditingBar(true)
        DispatchQueue.main.async { field.selectAll(nil) }
    }
    func textFieldDidEndEditing(_ field: UITextField) {
        field.textAlignment = .center
        setEditingBar(false)
        DispatchQueue.main.async { self.syncBar() }
    }
    private func setEditingBar(_ editing: Bool) {
        for item in [bar.arrangedSubviews[0], bar.arrangedSubviews[2], identity, refreshButton, search.arrangedSubviews[0]] {
            item.isHidden = editing
        }
        search.isLayoutMarginsRelativeArrangement = editing
        search.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 8)
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }
    private func start() async {
        let fm = FileManager.default
        var failures = [String]()
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for url in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where url.pathExtension == "zip" {
                do { try activate(try await WKWebExtension(resourceBaseURL: url), file: url) }
                catch { failures.append(error.localizedDescription) }
            }
        } catch { failures.append(error.localizedDescription) }
        if !failures.isEmpty { alert("Falha ao restaurar extensões", failures.joined(separator: "\n")) }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-VelaTest") {
            await smoke()
            return
        }
        #endif
        if web.url == nil { web.load(URLRequest(url: URL(string: "https://example.com")!)) }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    @objc private func back() { web.goBack() }
    @objc private func refresh() { if web.isLoading { web.stopLoading() } else { web.reload() } }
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
        view.setNeedsLayout()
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
        syncBar()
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
    private func activate(_ ext: WKWebExtension, file: URL) throws {
        let context = WKWebExtensionContext(for: ext)
        context.uniqueIdentifier = file.deletingPathExtension().lastPathComponent
        context.grantedPermissionMatchPatterns = Dictionary(uniqueKeysWithValues: ext.allRequestedMatchPatterns.map { ($0, Date.distantFuture) })
        context.grantedPermissions = Dictionary(uniqueKeysWithValues: ext.requestedPermissions.map { ($0, Date.distantFuture) })
        try engine.load(context)
        installed.append((ext.displayName ?? "Extensão", context, file))
    }
    @objc private func extensionsMenu() {
        let a = UIAlertController(title: "Extensões", message: "Importe um ZIP com manifest.json na raiz. As extensões ficam salvas neste iPhone.", preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Importar ZIP", style: .default) { _ in
            self.present(UIDocumentPickerViewController.makePicker(self), animated: true)
        })
        for (name, context, file) in installed {
            a.addAction(UIAlertAction(title: name, style: .default) { _ in
                let ext = context.webExtension
                let state = self.web.url.map { context.hasInjectedContent(for: $0) } == true ? "Há scripts ou estilos para este site." : "Sem injeção automática neste site."
                let issues = (ext.errors + context.errors).map { $0.localizedDescription }
                let info = UIAlertController(title: name, message: ([state] + issues).joined(separator: "\n"), preferredStyle: .alert)
                if context.action(for: self) != nil {
                    info.addAction(UIAlertAction(title: "Abrir extensão", style: .default) { _ in
                        context.userGesturePerformed(in: self)
                        context.performAction(for: self)
                    })
                }
                info.addAction(UIAlertAction(title: "Remover", style: .destructive) { _ in
                    do {
                        try self.engine.unload(context)
                        self.installed.removeAll { $0.1 === context }
                        self.web.reload()
                        try FileManager.default.removeItem(at: file)
                    } catch { self.alert("Falha ao remover", error.localizedDescription) }
                })
                info.addAction(UIAlertAction(title: "Fechar", style: .cancel))
                self.present(info, animated: true)
            })
        }
        a.addAction(UIAlertAction(title: "Fechar", style: .cancel))
        a.popoverPresentationController?.sourceView = bar
        present(a, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let source = urls.first else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        do {
            try FileManager.default.copyItem(at: source, to: file)
            Task { await review(file) }
        } catch { Task { await self.showWhenReady("Falha ao copiar", error.localizedDescription) } }
    }
    private func showWhenReady(_ title: String, _ message: String) async {
        while presentedViewController != nil { try? await Task.sleep(for: .milliseconds(100)) }
        alert(title, message)
    }
    private func review(_ file: URL) async {
        let fm = FileManager.default
        do {
            let ext = try await WKWebExtension(resourceBaseURL: file)
            let name = ext.displayName ?? "Extensão"
            let sites = ext.allRequestedMatchPatterns.map { $0.string }.sorted()
            let permissions = ext.requestedPermissions.map { $0.rawValue }.sorted()
            let details = "Pode ler e alterar dados nos sites indicados até ser removida. Instale apenas código confiável.\n\nSites: " + (sites.isEmpty ? "nenhum" : sites.joined(separator: ", ")) + "\nPermissões: " + (permissions.isEmpty ? "nenhuma" : permissions.joined(separator: ", "))
            let a = UIAlertController(title: name, message: ([details] + ext.errors.map { $0.localizedDescription }).joined(separator: "\n"), preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in try? fm.removeItem(at: file) })
            a.addAction(UIAlertAction(title: "Instalar", style: .default) { _ in
                Task {
                    do {
                        try await self.install(file)
                        self.web.reload()
                    } catch { await self.showWhenReady("Falha ao ativar", error.localizedDescription) }
                }
            })
            while presentedViewController != nil { try? await Task.sleep(for: .milliseconds(100)) }
            present(a, animated: true)
        } catch {
            try? fm.removeItem(at: file)
            await showWhenReady("Falha ao importar", error.localizedDescription)
        }
    }
    private func install(_ file: URL) async throws {
        let fm = FileManager.default
        let dest = folder.appendingPathComponent(file.lastPathComponent)
        try fm.moveItem(at: file, to: dest)
        do { try activate(try await WKWebExtension(resourceBaseURL: dest), file: dest) }
        catch { try? fm.removeItem(at: dest); throw error }
    }
}

extension UIDocumentPickerViewController {
    static func makePicker(_ delegate: UIDocumentPickerDelegate) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
        picker.delegate = delegate
        return picker
    }
}

extension Browser: WKWebExtensionControllerDelegate, WKWebExtensionWindow, WKWebExtensionTab {
    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor context: WKWebExtensionContext) -> [any WKWebExtensionWindow] { [self] }
    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { self }
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { [self] }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { self }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { web }
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { self }
    func indexInWindow(for context: WKWebExtensionContext) -> Int { 0 }
    func webExtensionController(_ controller: WKWebExtensionController, presentActionPopup action: WKWebExtension.Action, for context: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        guard let popup = action.popupViewController else { completionHandler(CocoaError(.featureUnsupported)); return }
        popup.modalPresentationStyle = .pageSheet
        popup.sheetPresentationController?.detents = [.medium(), .large()]
        popup.sheetPresentationController?.prefersGrabberVisible = true
        present(popup, animated: true) { completionHandler(nil) }
    }
}

#if targetEnvironment(simulator)
extension Browser {
    func smoke() async {
        let doc = URL.documentsDirectory
        func report(_ text: String) { try? text.write(to: doc.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8) }
        do {
            if installed.isEmpty { try await install(doc.appendingPathComponent("check.zip")) }
            web.load(URLRequest(url: URL(string: "http://127.0.0.1:8765/")!))
            for _ in 0..<80 {
                try await Task.sleep(for: .seconds(1))
                let status = web.title ?? "loading"
                let errors = installed.flatMap { $0.1.errors }.map { $0.localizedDescription }.joined()
                try? (status + " " + errors).write(to: doc.appendingPathComponent("stage.txt"), atomically: true, encoding: .utf8)
                if status.contains("VelaOK rgb(1, 2, 3)") { report(status); return }
            }
            report(web.title ?? "no title")
        } catch { report(error.localizedDescription) }
    }
}
#endif
