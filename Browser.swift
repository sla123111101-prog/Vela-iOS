import ImageIO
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
        if let url = options.urlContexts.first?.url { (window.rootViewController as? Browser)?.receiveShortcut(url) }
    }
    func scene(_ scene:UIScene,openURLContexts contexts:Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { (window?.rootViewController as? Browser)?.receiveShortcut(url) }
    }
}

final class Browser: UIViewController, UITextFieldDelegate, UIDocumentPickerDelegate, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
    var pages = [Page]()
    private let model = LibraryModel()
    private let stage = UIView()
    private var panel: UIViewController?
    private var prepared = false
    private var notificationItem: LinkItem?
    private var delayedLink:URL?
    private var menuView:UIControl?
    private var menuBox:UIView?
    private let engine = WKWebExtensionController()
    private let address = UITextField()
    private let storeButton = UIButton(type:.system)
    private var downloading = false
    private let bar = UIStackView()
    private let search = UIStackView()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private var observations = [NSKeyValueObservation]()
    private var grid: UIViewController?
    private var targetRect: CGRect?
    private let backdrop = UIView()
    private var barSides = [NSLayoutConstraint]()
    private let refreshButton = UIButton(type: .system)
    private var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("Extensions", isDirectory: true) }
    private func glass(_ content: UIView) -> UIView {
        let effect: UIVisualEffect
        if #available(iOS 26.0, *) {
            effect = UIGlassEffect(style: .regular)
        } else { effect = UIBlurEffect(style: .systemMaterial) }
        let container = UIVisualEffectView(effect: effect)
        let shell = GlassShell()
        shell.clipsToBounds = true
        shell.layer.cornerRadius = 24
        shell.layer.cornerCurve = .continuous
        container.isUserInteractionEnabled = false
        container.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        container.frame = shell.bounds
        shell.addSubview(container)
        shell.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo:shell.leadingAnchor),
            content.trailingAnchor.constraint(equalTo:shell.trailingAnchor),
            content.topAnchor.constraint(equalTo:shell.topAnchor),
            content.bottomAnchor.constraint(equalTo:shell.bottomAnchor)
        ])
        return shell
    }
    private let tapAddress = UIButton(type:.custom)
    @objc private func focusAddress() {
        tapAddress.isHidden = true
        address.becomeFirstResponder()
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
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode:.default)
        web = make(LinkItem(home)).view
        UNUserNotificationCenter.current().delegate = self
        NotificationCenter.default.addObserver(self,selector:#selector(persist),name:UIApplication.willResignActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(persist),name:UIScene.didEnterBackgroundNotification,object:nil)
        address.addTarget(self,action:#selector(typing),for:.editingChanged)
        address.delegate = self
        address.placeholder = "Site ou busca"
        address.keyboardType = .webSearch
        address.textContentType = .URL
        address.autocapitalizationType = .none
        address.autocorrectionType = .no
        address.returnKeyType = .go
        address.placeholder = "Buscar ou digitar site"
        address.accessibilityLabel = "Endereço ou busca"
        address.font = .systemFont(ofSize: 17, weight: .semibold)
        address.textAlignment = .center
        address.clearButtonMode = .whileEditing
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        address.setContentHuggingPriority(.defaultLow, for: .horizontal)
        func button(_ icon: String, _ label: String, _ action: Selector, _ b: UIButton = UIButton(type: .system)) -> UIButton {
            b.setImage(UIImage(systemName: icon), for: .normal)
            b.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize:icon == "square.on.square" ? 22 : 19,weight:.semibold),forImageIn:.normal)
            b.tintColor = .label
            b.accessibilityLabel = label
            let width = b.widthAnchor.constraint(equalToConstant: 48); width.priority = .init(999); width.isActive = true
            b.addTarget(self, action: action, for: .touchUpInside)
            return b
        }
        bar.spacing = 8
        bar.addArrangedSubview(glass(button("chevron.left", "Voltar", #selector(back))))
        let tools = UIButton(type:.system)
        let renderer = UIGraphicsImageRenderer(size:CGSize(width:20,height:18))
        let glyph = renderer.image { ctx in
            let g = ctx.cgContext
            g.setStrokeColor(UIColor.black.cgColor)
            g.setLineWidth(2.35)
            g.setLineCap(.round)
            for (i,end) in [17.5,17.5,12.0].enumerated() {
                let y = 3.5 + Double(i)*5.5
                g.move(to:CGPoint(x:2,y:y))
                g.addLine(to:CGPoint(x:end,y:y))
            }
            g.strokePath()
        }
        tools.setImage(glyph.withRenderingMode(.alwaysTemplate),for:.normal)
        tools.tintColor = .label
        tools.accessibilityLabel = "Menu da página"
        let toolWidth = tools.widthAnchor.constraint(equalToConstant:48)
        toolWidth.priority = .init(999)
        toolWidth.isActive = true
        tools.addTarget(self,action:#selector(displayMenu),for:.touchUpInside)
        search.addArrangedSubview(tools)
        search.addArrangedSubview(address)
        search.addArrangedSubview(button("arrow.clockwise", "Recarregar", #selector(refresh), refreshButton))
        tapAddress.accessibilityLabel = "Endereço ou busca"
        tapAddress.addTarget(self,action:#selector(focusAddress),for:.touchUpInside)
        search.addSubview(tapAddress)
        tapAddress.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tapAddress.leadingAnchor.constraint(equalTo:address.leadingAnchor),
            tapAddress.trailingAnchor.constraint(equalTo:address.trailingAnchor),
            tapAddress.topAnchor.constraint(equalTo:search.topAnchor),
            tapAddress.bottomAnchor.constraint(equalTo:search.bottomAnchor)
        ])
        let capsule = glass(search)
        tabPan.delegate = self
        tabPan.maximumNumberOfTouches = 1
        capsule.addGestureRecognizer(tabPan)
        bar.addArrangedSubview(capsule)
        bar.addArrangedSubview(glass(button("square.on.square", "Abas", #selector(overview))))
        progress.isUserInteractionEnabled = false
        progress.trackTintColor = .clear
        progress.translatesAutoresizingMaskIntoConstraints = false
        search.addSubview(progress)
        NSLayoutConstraint.activate([
            progress.leadingAnchor.constraint(equalTo: search.leadingAnchor, constant: 16),
            progress.trailingAnchor.constraint(equalTo: search.trailingAnchor, constant: -16),
            progress.bottomAnchor.constraint(equalTo: search.bottomAnchor, constant: -2)
        ])
        observe()
        engine.delegate = self
        view.addSubview(stage)
        stage.addSubview(web)
        web.frame = stage.bounds
        backdrop.backgroundColor = libraryBackground
        backdrop.alpha = 0
        backdrop.isUserInteractionEnabled = false
        backdrop.frame = view.bounds
        backdrop.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        view.addSubview(backdrop)
        view.addSubview(bar)
        var config = UIButton.Configuration.filled()
        config.title = "Instalar no Vela"
        config.image = UIImage(systemName:"arrow.down.circle")
        config.imagePadding = 7
        config.cornerStyle = .capsule
        storeButton.configuration = config
        storeButton.alpha = 0
        storeButton.translatesAutoresizingMaskIntoConstraints = false
        storeButton.addTarget(self,action:#selector(installFromStore),for:.touchUpInside)
        view.addSubview(storeButton)
        NSLayoutConstraint.activate([
            storeButton.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            storeButton.bottomAnchor.constraint(equalTo:bar.topAnchor,constant:-10),
            storeButton.heightAnchor.constraint(greaterThanOrEqualToConstant:44)
        ])
        stage.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        barSides = [bar.leadingAnchor.constraint(equalTo:safe.leadingAnchor,constant:28),bar.trailingAnchor.constraint(equalTo:safe.trailingAnchor,constant:-28)]
        NSLayoutConstraint.activate(barSides + [
            bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
            bar.heightAnchor.constraint(equalToConstant: 48)
        ])
        regular = [stage.topAnchor.constraint(equalTo: safe.topAnchor),
                   stage.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                   stage.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                   stage.trailingAnchor.constraint(equalTo: safe.trailingAnchor)]
        expanded = [stage.topAnchor.constraint(equalTo: view.topAnchor),
                    stage.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                    stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    stage.trailingAnchor.constraint(equalTo: view.trailingAnchor)]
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
        let keyboard = max(0,view.bounds.maxY - view.keyboardLayoutGuide.layoutFrame.minY)
        let inset = immersive ? 0 : (address.isEditing ? view.safeAreaInsets.bottom : max(view.safeAreaInsets.bottom,keyboard)) + 64
        if abs(web.scrollView.contentInset.bottom - inset) > 0.5 {
            web.scrollView.contentInset.bottom = inset
            web.scrollView.verticalScrollIndicatorInsets.bottom = inset
        }
    }
    private func syncBar() {
        syncStore()
        progress.isHidden = !web.isLoading
        progress.progress = Float(web.estimatedProgress)
        refreshButton.setImage(UIImage(systemName: web.isLoading ? "xmark" : "arrow.clockwise"), for: .normal)
        refreshButton.accessibilityLabel = web.isLoading ? "Parar" : "Recarregar"
        guard !address.isEditing else { return }
        let host = web.url?.host ?? current.item.domain
        let display = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        tapAddress.accessibilityValue = host
        address.text = web.url?.scheme == "http" ? "⚠ " + display : display
    }
    func textFieldDidBeginEditing(_ field: UITextField) {
        field.text = web.url?.absoluteString
        field.textAlignment = .left
        tapAddress.isHidden = true
        setEditingBar(true)
        syncStore()
        library()
        DispatchQueue.main.async { field.selectAll(nil) }
    }
    func textFieldDidEndEditing(_ field: UITextField) {
        field.textAlignment = .center
        tapAddress.isHidden = false
        setEditingBar(false)
        hideLibrary()
        DispatchQueue.main.async { self.syncBar() }
    }
    private func setEditingBar(_ editing: Bool) {
        for item in [bar.arrangedSubviews[0], bar.arrangedSubviews[2], refreshButton, search.arrangedSubviews[0]] {
            item.isHidden = editing
        }
        search.isLayoutMarginsRelativeArrangement = editing
        search.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 8)
        barSides[0].constant = editing ? 12 : 28
        barSides[1].constant = editing ? -12 : -28
        UIView.animate(withDuration:0.32,delay:0,options:[.beginFromCurrentState,.curveEaseInOut]) {
            self.backdrop.alpha = editing ? 1 : 0
            self.view.layoutIfNeeded()
        }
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
        resume()
    }

    private lazy var tabPan = UIPanGestureRecognizer(target:self,action:#selector(swipeTabs(_:)))
    private var neighbor: Page?
    private var direction: CGFloat = 0
    private var settling = false
    private let incomingTitle = UILabel()
    func gestureRecognizerShouldBegin(_ recognizer:UIGestureRecognizer) -> Bool {
        guard recognizer === tabPan else { return true }
        let v = tabPan.velocity(in:view)
        return prepared && !immersive && !settling && grid == nil && !address.isEditing &&
               presentedViewController == nil && abs(v.x) > abs(v.y)*1.25
    }
    @objc private func swipeTabs(_ pan:UIPanGestureRecognizer) {
        let width = max(stage.bounds.width,1)
        let offset = pan.translation(in:view).x
        let speed = pan.velocity(in:view).x
        let distance = width + 12
        let labelWidth = address.bounds.width + 18
        switch pan.state {
        case .began:
            guard let i = pages.firstIndex(of:current) else { return }
            direction = (offset == 0 ? speed : offset) < 0 ? -1 : 1
            let next = i + (direction < 0 ? 1 : -1)
            stage.clipsToBounds = true
            if pages.indices.contains(next) {
                let page = pages[next]
                neighbor = page
                current.capture()
                current.snapshot()
                let target = page.view
                target.frame = stage.bounds
                target.scrollView.contentInset.bottom = web.scrollView.contentInset.bottom
                target.transform = CGAffineTransform(translationX:-direction*distance,y:0)
                stage.addSubview(target)
                if target.url == nil && !target.isLoading { target.visit(page.item.url) }
                incomingTitle.font = address.font
                incomingTitle.textColor = .label
                incomingTitle.textAlignment = .center
                incomingTitle.lineBreakMode = .byTruncatingTail
                let name = target.url?.host ?? page.item.domain
                incomingTitle.text = name.hasPrefix("www.") ? String(name.dropFirst(4)) : name
                incomingTitle.transform = .identity
                incomingTitle.frame = address.frame
                incomingTitle.alpha = 0
                search.insertSubview(incomingTitle,belowSubview:address)
                incomingTitle.transform = CGAffineTransform(translationX:-direction*labelWidth,y:0)
            }
        case .changed:
            let amount = min(1,max(0,offset*direction/width))
            let travel = neighbor == nil ? min(38,abs(offset)*0.2) : amount*distance
            web.transform = CGAffineTransform(translationX:direction*travel,y:0)
            neighbor?.view.transform = CGAffineTransform(translationX:direction*(travel-distance),y:0)
            let phase = neighbor == nil ? travel/width : amount
            address.transform = CGAffineTransform(translationX:direction*labelWidth*phase,y:0)
            address.alpha = max(0,1-phase*2.4)
            incomingTitle.transform = CGAffineTransform(translationX:direction*(phase-1)*labelWidth,y:0)
            incomingTitle.alpha = max(0,phase*2.4-1.4)
            search.superview?.transform = CGAffineTransform(translationX:direction*min(10,travel*0.09),y:0)
        case .ended,.cancelled,.failed:
            guard direction != 0 else { return }
            settling = true
            let move = pan.state == .ended && neighbor != nil && (offset + speed*0.16)*direction > width*0.32
            let original = web!
            let candidate = neighbor
            let sign = direction
            UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0.16 : 0.39,delay:0,usingSpringWithDamping:0.94,initialSpringVelocity:0.35,options:[.beginFromCurrentState,.curveEaseOut],animations:{
                original.transform = move ? CGAffineTransform(translationX:sign*distance,y:0) : .identity
                candidate?.view.transform = move ? .identity : CGAffineTransform(translationX:-sign*distance,y:0)
                self.address.alpha = move ? 0 : 1
                self.address.transform = move ? CGAffineTransform(translationX:sign*labelWidth,y:0) : .identity
                self.incomingTitle.alpha = move ? 1 : 0
                self.incomingTitle.transform = move ? .identity : CGAffineTransform(translationX:-sign*labelWidth,y:0)
                self.search.superview?.transform = .identity
            }) { _ in
                UIView.performWithoutAnimation {
                    if move, let candidate, self.web === original, self.pages.contains(candidate) {
                        let prior = self.current
                        original.removeFromSuperview()
                        self.web = candidate.view
                        self.engine.didActivateTab(candidate,previousActiveTab:prior)
                        self.observe()
                        self.persist()
                    } else if candidate?.view !== self.web { candidate?.view.removeFromSuperview() }
                    original.transform = .identity
                    candidate?.view.transform = .identity
                    self.incomingTitle.removeFromSuperview()
                    self.address.transform = .identity
                    self.address.alpha = 1
                    self.neighbor = nil
                    self.direction = 0
                    self.settling = false
                    self.syncBar()
                    self.view.setNeedsLayout()
                }
            }
        default: break
        }
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { gestureRecognizer !== tabPan && other !== tabPan }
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
        view.layoutIfNeeded()
        immersive = full
        persist()
        syncStore()
        bar.isUserInteractionEnabled = !full
        let duration = UIAccessibility.isReduceMotionEnabled ? 0.18 : 0.42
        if let snapshot = stage.snapshotView(afterScreenUpdates:false) {
            snapshot.frame = stage.frame
            snapshot.isUserInteractionEnabled = false
            view.insertSubview(snapshot,belowSubview:bar)
            UIView.animate(withDuration:duration,delay:0,options:[.curveEaseInOut,.beginFromCurrentState],animations:{ snapshot.alpha = 0 }) { _ in snapshot.removeFromSuperview() }
        }
        NSLayoutConstraint.deactivate(full ? regular : expanded)
        NSLayoutConstraint.activate(full ? expanded : regular)
        UIView.animate(withDuration:duration,delay:0,options:[.curveEaseInOut,.beginFromCurrentState,.allowUserInteraction]) {
            self.bar.alpha = full ? 0 : 1
            self.bar.transform = full && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(translationX:0,y:28) : .identity
            self.setNeedsStatusBarAppearanceUpdate()
            self.setNeedsUpdateOfHomeIndicatorAutoHidden()
            self.view.layoutIfNeeded()
        }
    }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    func textFieldShouldReturn(_ field: UITextField) -> Bool {
        let text = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        field.resignFirstResponder()
        guard !text.isEmpty else { return true }
        current.pending = nil
        let input = text.contains("://") ? text : "https://" + text
        if !text.contains(" "), let url = URL(string: input),
           let host = url.host, host.contains(".") || host == "localhost",
           ["https","http"].contains(url.scheme?.lowercased() ?? "") {
            web.visit(url)
        } else {
            model.data.queries.removeAll { $0 == text }
            model.data.queries.insert(text,at:0)
            model.data.queries = Array(model.data.queries.prefix(60))
            var search = URLComponents(string: "https://www.google.com/search")!
            search.queryItems = [URLQueryItem(name: "q", value: text)]
            if let url = search.url { web.visit(url) }
        }
        return true
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        webView.pageZoom = model.data.zoom[webView.url?.host ?? ""] ?? 1
        if webView === web { syncBar() }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let url = action.request.url, ["http","https"].contains(url.scheme ?? "") {
            newPage(LinkItem(url),configuration:configuration)
            return web
        }
        return nil
    }
    private func alert(_ title: String, _ message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === web, (error as NSError).code != NSURLErrorCancelled, !((error as NSError).domain == "WebKitErrorDomain" && (error as NSError).code == 102) else { return }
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
        let a = UIAlertController(title: "Extensões", message: "Na página da extensão, toque em Instalar no Vela. A compatibilidade depende do WebKit.", preferredStyle: .actionSheet)
        if StorePackage.id(web.url) != nil {
            a.addAction(UIAlertAction(title:"Instalar no Vela",style:.default) { _ in self.installFromStore() })
        }
        a.addAction(UIAlertAction(title:"Abrir Chrome Web Store",style:.default) { _ in self.openStore() })
        a.addAction(UIAlertAction(title: "Importar ZIP", style: .default) { _ in
            self.present(UIDocumentPickerViewController.makePicker(self), animated: true)
        })
        for (name, context, file) in installed {
            a.addAction(UIAlertAction(title: name, style: .default) { _ in
                let ext = context.webExtension
                let state = self.web.url.map { context.hasInjectedContent(for: $0) } == true ? "Há scripts ou estilos para este site." : "Sem injeção automática neste site."
                let issues = (ext.errors + context.errors).map { $0.localizedDescription }
                let info = UIAlertController(title: name, message: ([state] + issues).joined(separator: "\n"), preferredStyle: .alert)
                if context.action(for: self.current) != nil {
                    info.addAction(UIAlertAction(title: "Abrir extensão", style: .default) { _ in
                        context.userGesturePerformed(in: self.current)
                        context.performAction(for: self.current)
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
            let origin = file.deletingPathExtension().lastPathComponent
            let source = origin.count == 32 ? "Chrome Web Store • ID verificado\n" + origin + "\n\n" : ""
            let details = "Pode ler e alterar dados nos sites indicados até ser removida. Instale apenas código confiável.\n\nSites: " + (sites.isEmpty ? "nenhum" : sites.joined(separator: ", ")) + "\nPermissões: " + (permissions.isEmpty ? "nenhuma" : permissions.joined(separator: ", "))
            let a = UIAlertController(title: name, message: ([source + details] + ext.errors.map { $0.localizedDescription }).joined(separator: "\n"), preferredStyle: .alert)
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

extension Browser: WKWebExtensionControllerDelegate, WKWebExtensionWindow {
    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor context: WKWebExtensionContext) -> [any WKWebExtensionWindow] { [self] }
    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { self }
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { pages }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { current }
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

import SwiftUI
import UserNotifications

struct LinkItem: Codable, Identifiable, Hashable {
    var url: URL
    var title: String
    var y: Double = 0
    var group = ""
    var id: String { url.absoluteString }
    var domain: String { url.host ?? title }
    init(_ url: URL, _ name: String = "", _ y: Double = 0) {
        self.url = url
        title = name.isEmpty ? (url.host ?? url.absoluteString) : name
        self.y = y
    }
}
let home = URL(string: "https://www.google.com/")!
let picks = ["google.com","youtube.com","wikipedia.org","github.com","apple.com","reddit.com","instagram.com","netflix.com","maps.google.com","translate.google.com","spotify.com","gmail.com","mercadolivre.com.br","gov.br"].map { LinkItem(URL(string: "https://" + $0 + "/")!, $0.components(separatedBy: ".")[0].capitalized) }
struct Shelf: Codable {
    var saved = Array(picks.prefix(4))
    var recent = [LinkItem]()
    var reading = [LinkItem]()
    var closed = [LinkItem]()
    var open = [LinkItem]()
    var lastFull: Bool?
    var selected = 0
    var queries = [String]()
    var online = false
    var zoom = [String:Double]()
}
@MainActor final class Page: NSObject, WKWebExtensionTab, Identifiable {
    let id = UUID()
    let view: WKWebView
    weak var owner: Browser?
    var item: LinkItem
    var pending: Double?
    var image: UIImage?
    init(_ web: WKWebView, _ item: LinkItem, _ owner: Browser) {
        self.view = web
        self.item = item
        self.owner = owner
        pending = item.y > 0 ? item.y : nil
    }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { view }
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { owner }
    func indexInWindow(for context: WKWebExtensionContext) -> Int { owner?.pages.firstIndex(of:self) ?? 0 }
    func capture() {
        guard let url = view.url, ["https","http"].contains(url.scheme ?? "") else { return }
        item = LinkItem(url, view.title ?? "", pending ?? max(0,view.scrollView.contentOffset.y))
    }
    func snapshot() {
        let conf = WKSnapshotConfiguration()
        conf.snapshotWidth = 360
        view.takeSnapshot(with: conf) { [weak self] image,_ in self?.image = image }
    }
}
private let libraryBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor(red:28/255.0,green:28/255.0,blue:30/255.0,alpha:1) : .systemGroupedBackground
}
private final class GlassShell: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = bounds.height/2
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        CATransaction.commit()
    }
}
@MainActor private final class SiteImages {
    static let shared = SiteImages()
    let cache = NSCache<NSString,UIImage>()
    var urls = [String:[URL]]()
    var tasks = [String:Task<UIImage?,Never>]()
    let network: URLSession
    init() {
        cache.countLimit = 120
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 8
        network = URLSession(configuration:config)
    }
    func asset(_ host:String) -> String? {
        switch host.lowercased() {
        case "apple.com","www.apple.com": return "SiteApple"
        case "google.com","www.google.com","google.com.br","www.google.com.br": return "SiteGoogle"
        case "icloud.com","www.icloud.com": return "SiteiCloud"
        case "youtube.com","www.youtube.com","m.youtube.com","youtu.be": return "SiteYouTube"
        default: return nil
        }
    }
    func discover(_ web:WKWebView) {
        guard let host = web.url?.host, asset(host) == nil else { return }
        let code = #"""
        Array.from(document.querySelectorAll('link[rel~="apple-touch-icon"],link[rel~="icon"],link[rel~="apple-touch-icon-precomposed"]'))
          .map(n=>({url:n.href,size:parseInt(n.sizes.value)||(/apple-touch/.test(n.rel)?180:0)}))
          .sort((a,b)=>b.size-a.size).slice(0,6).map(n=>n.url)
        """#
        web.evaluateJavaScript(code) { [weak self] result,_ in
            guard let self,let strings = result as? [String] else { return }
            let choices = strings.compactMap { URL(string:$0) }.filter { $0.scheme == "https" && $0.host == host && $0.user == nil && $0.password == nil }
            if !choices.isEmpty && self.urls[host] != choices {
                self.urls[host] = choices
                self.cache.removeObject(forKey:host as NSString)
            }
        }
    }
    func image(_ host:String) async -> UIImage? {
        if let img = cache.object(forKey:host as NSString) { return img }
        if let running = tasks[host] { return await running.value }
        let job = Task<UIImage?,Never> {
            var options = urls[host] ?? []
            for path in ["apple-touch-icon.png","apple-touch-icon-precomposed.png","favicon-192x192.png","favicon.ico"] {
                if let url = URL(string:"https://" + host + "/" + path), !options.contains(url) { options.append(url) }
            }
            var best: UIImage?
            var pixels = 0
            for url in options {
                guard let (data,res) = try? await network.data(from:url),
                      let http = res as? HTTPURLResponse, http.statusCode == 200, data.count <= 3_000_000,
                      let source = CGImageSourceCreateWithData(data as CFData,nil) else { continue }
                for i in 0..<min(CGImageSourceGetCount(source),16) {
                    guard let info = CGImageSourceCopyPropertiesAtIndex(source,i,nil) as? [CFString:Any],
                          let w = info[kCGImagePropertyPixelWidth] as? Int,let h = info[kCGImagePropertyPixelHeight] as? Int,
                          min(w,h) >= 96, min(w,h) > pixels, max(w,h) <= 4096,
                          let cg = CGImageSourceCreateThumbnailAtIndex(source,i,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:256] as CFDictionary) else { continue }
                    pixels = min(w,h)
                    best = UIImage(cgImage:cg)
                }
                if pixels >= 180 { break }
            }
            if let best { cache.setObject(best,forKey:host as NSString) }
            return best
        }
        tasks[host] = job
        let image = await job.value
        tasks[host] = nil
        return image
    }
}
struct SiteIcon: View {
    let link: LinkItem
    @State private var icon: UIImage?
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width,geo.size.height)
            let asset = SiteImages.shared.asset(link.domain)
            ZStack {
                if let asset {
                    Color.white
                    Image(asset).resizable().interpolation(.high).scaledToFit()
                        .padding(side * (asset == "SiteGoogle" ? 0.13 : asset == "SiteYouTube" ? 0.07 : 0))
                } else if let icon {
                    Color.white
                    Image(uiImage:icon).resizable().interpolation(.high).scaledToFit()
                        .padding(side * (icon.size.width < 144 ? 0.19 : 0.075))
                } else {
                    LinearGradient(colors:[Color.blue,Color.indigo],startPoint:.topLeading,endPoint:.bottomTrailing)
                    Text(String(link.domain.replacingOccurrences(of:"www.",with:"").prefix(1)).uppercased())
                        .font(.system(size:side*0.5,weight:.semibold,design:.rounded)).foregroundStyle(.white)
                }
            }.frame(width:side,height:side)
                .clipShape(RoundedRectangle(cornerRadius:side*0.225,style:.continuous))
                .shadow(color:.black.opacity(0.10),radius:3,y:2)
                .task(id:link.domain) {
                    icon = nil
                    guard asset == nil else { return }
                    let img = await SiteImages.shared.image(link.domain)
                    if !Task.isCancelled { withAnimation(.easeInOut(duration:0.2)) { icon = img } }
                }
        }
    }
}
private struct CardBounds: PreferenceKey {
    static var defaultValue: [UUID:CGRect] { [:] }
    static func reduce(value: inout [UUID:CGRect], nextValue: () -> [UUID:CGRect]) {
        value.merge(nextValue(),uniquingKeysWith:{ _,new in new })
    }
}
struct TabGrid: View {
    @State var pages: [Page]
    @State var chosen: UUID
    let select: (Page?, CGRect?) -> Void
    let close: (Page) -> Void
    let ready: (CGRect) -> Void
    @State private var frames = [UUID:CGRect]()
    @State private var searching = false
    @State private var query = ""
    @State private var listMode = false
    @State private var reverse = false
    @FocusState private var focus: Bool
    var filtered: [Page] {
        let result = pages.filter { query.isEmpty || ($0.item.title+" "+$0.item.domain).localizedCaseInsensitiveContains(query) }
        return reverse ? Array(result.reversed()) : result
    }
    var selectedPage: Page? { pages.first { $0.id == chosen } ?? pages.first }
    private func pick(_ page:Page) { select(page,frames[page.id]) }
    private func remove(_ page:Page) {
        guard let index = pages.firstIndex(of:page) else { return }
        withAnimation(.smooth(duration:0.32)) {
            pages.remove(at:index)
            if chosen == page.id && !pages.isEmpty { chosen = pages[min(index,pages.count-1)].id }
        }
        close(page)
    }
    private func chip(_ symbol:String,_ size:CGFloat = 42) -> some View {
        Image(systemName:symbol).font(.system(size:size*0.41,weight:.bold))
            .frame(width:size,height:size).background(.ultraThinMaterial,in:Circle())
    }
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            LinearGradient(colors:[Color(red:0.17,green:0.22,blue:0.34),Color(red:0.24,green:0.34,blue:0.33),Color(red:0.10,green:0.23,blue:0.34)],startPoint:.topTrailing,endPoint:.bottomLeading).opacity(0.93).ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:16),count:listMode ? 1 : 2),spacing:16) {
                        ForEach(filtered) { page in
                            card(page).id(page.id)
                        }
                    }.padding(.horizontal,16).padding(.top,69).padding(.bottom,86)
                    if filtered.isEmpty { Text("Nenhuma aba encontrada").foregroundStyle(.secondary) }
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { proxy.scrollTo(chosen,anchor:.center) }
                .onPreferenceChange(CardBounds.self) { bounds in
                    frames = bounds
                    if let f = bounds[chosen], f.height > 1 { ready(f) }
                }
                .overlay(alignment:.top) { header.padding(.horizontal,16).padding(.top,4) }
                .overlay(alignment:.bottom) {
                    HStack(spacing:9) {
                        Button { select(nil,nil) } label: { chip("plus",48) }.accessibilityLabel("Nova aba")
                        Button { withAnimation(.smooth) { proxy.scrollTo(chosen,anchor:.center) } } label: {
                            Text("\(pages.count) " + (pages.count == 1 ? "Aba" : "Abas"))
                                .font(.subheadline.bold()).padding(.horizontal,20).frame(height:40)
                                .background(.white.opacity(0.14),in:Capsule()).frame(maxWidth:.infinity).frame(height:48)
                                .background(.ultraThinMaterial,in:Capsule())
                        }
                        Button { if let p = selectedPage { pick(p) } } label: {
                            Image(systemName:"checkmark").font(.system(size:21,weight:.bold)).frame(width:48,height:48).background(.blue,in:Circle())
                        }.accessibilityLabel("Concluir")
                    }.padding(.horizontal,32).padding(.bottom,4)
                }
            }
        }.foregroundStyle(.white).environment(\.colorScheme,.dark)
    }
    private var header: some View {
        HStack(spacing:10) {
            if searching {
                TextField("Buscar abas",text:$query).focused($focus).padding(.horizontal,16).frame(height:44).background(.regularMaterial,in:Capsule())
                Button { withAnimation(.smooth) { searching = false; query = "" } } label: { chip("xmark") }
            } else {
                Button { withAnimation(.smooth) { searching = true }; focus = true } label: { chip("magnifyingglass") }.accessibilityLabel("Buscar abas")
                Button { withAnimation(.smooth) { listMode.toggle() } } label: { chip(listMode ? "square.grid.2x2" : "line.3.horizontal.decrease") }.accessibilityLabel("Alternar disposição")
                Spacer()
                Menu {
                    Button("Nova aba",systemImage:"plus") { select(nil,nil) }
                    Button("Inverter ordem",systemImage:"arrow.up.arrow.down") { withAnimation(.smooth) { reverse.toggle() } }
                    if let p = selectedPage { Button("Fechar aba atual",systemImage:"xmark",role:.destructive) { remove(p) } }
                } label: { chip("ellipsis") }
            }
        }
    }
    private func card(_ page:Page) -> some View {
        VStack(spacing:6) {
            ZStack(alignment:.topTrailing) {
                Color(uiColor:.systemBackground)
                    .overlay {
                        if let image = page.image {
                            GeometryReader { geo in
                                Image(uiImage:image).resizable().scaledToFill()
                                    .frame(width:geo.size.width,height:geo.size.height,alignment:.top).clipped()
                            }
                        } else { SiteIcon(link:page.item).frame(width:58,height:58) }
                    }.aspectRatio(listMode ? 1.7 : 0.71,contentMode:.fit)
                    .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
                    .background(GeometryReader { g in Color.clear.preference(key:CardBounds.self,value:[page.id:g.frame(in:.global)]) })
                    .shadow(color:.black.opacity(0.2),radius:5,y:3)
                    .onTapGesture { pick(page) }
                Button { remove(page) } label: {
                    Image(systemName:"xmark").font(.system(size:12,weight:.bold)).frame(width:24,height:24)
                        .background(.black.opacity(0.69),in:Circle()).padding(5).contentShape(Rectangle())
                }.accessibilityLabel("Fechar aba")
            }
            HStack(spacing:4) {
                SiteIcon(link:page.item).frame(width:17,height:17)
                Text(page.item.title).font(.system(size:12,weight:.semibold)).lineLimit(1)
            }.onTapGesture { pick(page) }
        }.transition(.scale(scale:0.84).combined(with:.opacity))
    }
}
@MainActor final class LibraryModel: ObservableObject {
    @Published var data = Shelf()
    @Published var query = ""
    @Published var terms = [String]()
    var request: Task<Void,Never>?
    func suggest(_ input: String) {
        request?.cancel()
        query = input.trimmingCharacters(in:.whitespacesAndNewlines)
        terms = []
        let q = query
        guard data.online, q.count >= 2, !q.contains("/"), !q.contains("@"), !q.contains(":") else { return }
        request = Task {
            do {
                try await Task.sleep(for:.milliseconds(280))
                var c = URLComponents(string:"https://suggestqueries.google.com/complete/search")!
                c.queryItems = [URLQueryItem(name:"client",value:"firefox"),URLQueryItem(name:"hl",value:"pt-BR"),URLQueryItem(name:"q",value:q)]
                let (bytes,_) = try await URLSession.shared.data(from:c.url!)
                if !Task.isCancelled, let arr = try JSONSerialization.jsonObject(with:bytes) as? [Any],arr.count > 1 {
                    terms = arr[1] as? [String] ?? []
                }
            } catch {}
        }
    }
}
struct LibraryScreen: View {
    @ObservedObject var model: LibraryModel
    let go: (LinkItem,Int) -> Void
    let submit: (String) -> Void
    let remove: (Int, LinkItem) -> Void
    let done: () -> Void
    var data: Shelf { model.data }
    var recentSites: [LinkItem] {
        var seen = Set<String>()
        return Array(data.recent.filter { seen.insert($0.domain.replacingOccurrences(of:"www.",with:"")).inserted }.prefix(8))
    }
    var matches: [LinkItem] {
        var seen = Set<String>()
        let all = data.saved + data.recent + data.reading + data.closed + picks
        return all.filter { ($0.id + " " + $0.title).localizedCaseInsensitiveContains(model.query) && seen.insert($0.id).inserted }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text(model.query.isEmpty ? "Página Inicial" : "Resultados").font(.system(size:22,weight:.bold))
                Spacer()
                Button(action:done) { Image(systemName:"xmark").font(.system(size:15,weight:.bold)).foregroundStyle(.primary).frame(width:34,height:34).background(.thinMaterial,in:Circle()) }.accessibilityLabel("Cancelar")
            }.padding()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:16) {
                    if model.query.isEmpty {
                        section(0,"Preferidos",data.saved,"Toque em ☰ e escolha Adicionar a Favoritos.")
                        section(1,"Visualizados recentemente",recentSites,"As páginas visitadas aparecerão aqui.")
                        section(2,"Sugestões",Array(picks.dropFirst(4).prefix(8)),"")
                        section(3,"Lista de leitura",data.reading,"Salve páginas no menu para ler depois.")
                        section(4,"Abas fechadas recentemente",data.closed,"Suas abas fechadas aparecerão aqui.")
                    } else {
                        term(model.query,"magnifyingglass")
                        ForEach(Array(matches.prefix(5))) { link in row(link,-1) }
                        ForEach(Array(data.queries.filter { $0.localizedCaseInsensitiveContains(model.query) }.prefix(4)),id:\.self) { text in term(text,"clock") }
                        ForEach(Array(model.terms.prefix(7)),id:\.self) { text in term(text,"magnifyingglass") }
                    }
                }.padding(.horizontal).padding(.bottom,32)
                .animation(.smooth(duration:0.24),value:model.query)
            }.scrollDismissesKeyboard(.never)
        }.background(Color(uiColor:libraryBackground)).ignoresSafeArea(.keyboard)
    }
    func term(_ text:String,_ icon:String) -> some View {
        Button { submit(text) } label: {
            HStack { Image(systemName:icon); Text(text).foregroundStyle(.primary).lineLimit(2); Spacer(); Image(systemName:"arrow.up.left") }.frame(minHeight:38).contentShape(Rectangle())
        }
    }
    @ViewBuilder func section(_ index:Int,_ name:String,_ links:[LinkItem],_ empty:String) -> some View {
        Text(name).font(.title3.bold()).padding(.top,6)
        if links.isEmpty { Text(empty).font(.subheadline).foregroundStyle(.secondary) }
        else if index <= 2 {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:4),spacing:16) {
                ForEach(links) { item in
                    Button { go(item,index) } label: {
                        VStack(spacing:7) { SiteIcon(link:item).frame(width:60,height:60); Text(index == 1 ? item.domain.replacingOccurrences(of:"www.",with:"") : item.title).font(.caption).lineLimit(1)
                            if !item.group.isEmpty { Text(item.group).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        }
                    }.buttonStyle(.plain).contextMenu { if index == 0 || index == 1 { delete(index,item) } }
                }
            }
        } else { ForEach(links) { row($0,index) } }
    }
    func delete(_ index:Int,_ item:LinkItem) -> some View {
        Button(role:.destructive) { remove(index,item) } label: { Label("Remover",systemImage:"trash") }
    }
    func row(_ item:LinkItem,_ index:Int) -> some View {
        Button { go(item,index) } label: {
            HStack {
                SiteIcon(link:item).frame(width:38,height:38)
                VStack(alignment:.leading) { Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1); Text(item.domain).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { if index >= 0 { delete(index,item) } }
    }
}
extension Browser: UNUserNotificationCenterDelegate {
    private var current: Page { pages.first { $0.view === web }! }
    private func make(_ item:LinkItem, config:WKWebViewConfiguration? = nil) -> Page {
        let c = config ?? WKWebViewConfiguration()
        if config == nil {
            c.webExtensionController = engine
            c.allowsInlineMediaPlayback = true
            c.allowsAirPlayForMediaPlayback = true
            c.websiteDataStore = .default()
            c.defaultWebpagePreferences.preferredContentMode = SiteMode.desktop(item.url) ? .desktop : .mobile
            c.userContentController.addUserScript(WKUserScript(source:Self.signInHints,injectionTime:.atDocumentEnd,forMainFrameOnly:false,in:.defaultClient))
        }
        let w = WKWebView(frame:.zero,configuration:c)
        SiteMode.apply(w,to:item.url)
        w.navigationDelegate = self
        w.uiDelegate = self
        w.isFindInteractionEnabled = true
        w.allowsLinkPreview = !webOnly
        w.allowsBackForwardNavigationGestures = true
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        let page = Page(w,item,self)
        pages.append(page)
        return page
    }
    private func observe() {
        observations = [web.observe(\.estimatedProgress,options:[.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.syncBar() }
        }, web.observe(\.url,options:[.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.syncBar() }
        }, web.observe(\.isLoading,options:[.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.syncBar() }
        }]
    }
    private func switchTo(_ page:Page, load:Bool = true) {
        guard page.view !== web else { return }
        let prior = current
        prior.capture()
        prior.snapshot()
        let old = web!
        web = page.view
        web.frame = stage.bounds
        UIView.transition(with:stage,duration:0.32,options:[.transitionCrossDissolve,.allowAnimatedContent,.beginFromCurrentState]) {
            old.removeFromSuperview()
            self.stage.addSubview(page.view)
        }
        engine.didActivateTab(page,previousActiveTab:prior)
        observe()
        if load && web.url == nil && !web.isLoading { web.visit(page.item.url) }
        syncBar()
        view.setNeedsLayout()
        persist()
    }
    private func newPage(_ item:LinkItem, configuration:WKWebViewConfiguration? = nil) {
        let page = make(item,config:configuration)
        engine.didOpenTab(page)
        switchTo(page,load:configuration == nil)
    }
    private func closePage(_ page:Page) {
        guard let i = pages.firstIndex(of:page) else { return }
        page.capture()
        let link = page.item
        model.data.closed.removeAll { $0.url == link.url }
        model.data.closed.insert(link,at:0)
        model.data.closed = Array(model.data.closed.prefix(30))
        if pages.count == 1 {
            newPage(LinkItem(home))
            if grid != nil { exitGrid(current,nil) }
        } else if web === page.view { switchTo(pages[i == 0 ? 1 : i-1]) }
        page.view.stopLoading()
        page.view.navigationDelegate = nil
        page.view.uiDelegate = nil
        pages.removeAll { $0 === page }
        engine.didCloseTab(page,windowIsClosing:false)
        persist()
    }
    func webViewDidClose(_ webView: WKWebView) {
        if let page = pages.first(where: { $0.view === webView }) { closePage(page) }
    }
    @objc private func overview() {
        guard grid == nil else { return }
        view.endEditing(true)
        current.capture()
        let page = current
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = 520
        let still = stage.snapshotView(afterScreenUpdates:false)
        let screen = TabGrid(pages:pages,chosen:page.id,select:{ [weak self] p,rect in
            self?.exitGrid(p,rect)
        },close:{ [weak self] p in self?.closePage(p) },ready:{ [weak self] rect in
            self?.targetRect = rect
        })
        let host = UIHostingController(rootView:screen)
        host.view.backgroundColor = .clear
        grid = host
        syncStore()
        targetRect = nil
        web.takeSnapshot(with:config) { [weak self,weak host] image,_ in
            guard let self, let host, self.grid === host else { return }
            if let image { page.image = image; if host.parent == nil { host.rootView = screen } }
            self.enterGrid(host,still)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.16) { [weak self,weak host] in
            guard let self,let host,self.grid === host,host.parent == nil else { return }
            self.enterGrid(host,still)
        }
    }
    private func enterGrid(_ host:UIViewController,_ still:UIView?) {
        guard host.parent == nil else { return }
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        host.view.alpha = 0
        host.view.isUserInteractionEnabled = false
        view.addSubview(host.view)
        host.didMove(toParent:self)
        host.view.layoutIfNeeded()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.04) {
            guard self.grid === host else { return }
            let w = (self.view.bounds.width-48)*0.5
            let fallback = CGRect(x:16,y:self.view.safeAreaInsets.top+69,width:w,height:w/0.71)
            let rect = self.targetRect ?? fallback
            if let still, !UIAccessibility.isReduceMotionEnabled {
                still.frame = self.stage.frame
                still.clipsToBounds = true
                still.isUserInteractionEnabled = false
                self.view.addSubview(still)
                self.morph(still,from:self.stage.frame,to:rect,opening:true)
            }
            host.view.layer.add(self.softFocus(true),forKey:"focus")
            UIView.animate(withDuration:0.3,animations:{ host.view.alpha = 1; self.bar.alpha = 0 }) { _ in host.view.isUserInteractionEnabled = true }
        }
    }
    private func softFocus(_ opening:Bool) -> CAAnimation {
        let a = CABasicAnimation(keyPath:"transform.scale")
        a.fromValue = opening ? 1.065 : 1
        a.toValue = opening ? 1 : 1.065
        a.duration = 0.32
        a.timingFunction = CAMediaTimingFunction(name:.easeOut)
        return a
    }
    private func morph(_ image:UIView,from:CGRect,to:CGRect,opening:Bool) {
        image.frame = from
        image.layer.cornerCurve = .continuous
        image.layer.cornerRadius = opening ? 0 : 16
        UIView.animate(withDuration:0.42,delay:0,usingSpringWithDamping:0.88,initialSpringVelocity:0.45,options:[.curveEaseInOut,.allowUserInteraction],animations:{
            image.frame = to
            image.layer.cornerRadius = opening ? 16 : 0
        })
        UIView.animate(withDuration:0.13,delay:0.27,options:.curveEaseOut,animations:{ image.alpha = 0 }) { _ in image.removeFromSuperview() }
    }
    private func exitGrid(_ page:Page?,_ rect:CGRect?) {
        guard let host = grid else { return }
        host.view.isUserInteractionEnabled = false
        if let page { switchTo(page) } else { newPage(LinkItem(home)) }
        if let rect,rect.intersects(view.bounds),!UIAccessibility.isReduceMotionEnabled,let img = page?.image {
            let still = UIImageView(image:img)
            still.contentMode = .scaleAspectFill
            still.clipsToBounds = true
            view.addSubview(still)
            morph(still,from:rect,to:stage.frame,opening:false)
        }
        host.willMove(toParent:nil)
        host.view.layer.add(softFocus(false),forKey:"focus")
        UIView.animate(withDuration:0.32,animations:{ host.view.alpha = 0; self.bar.alpha = 1 }) { _ in
            host.view.removeFromSuperview()
            host.removeFromParent()
            self.grid = nil
            self.syncStore()
        }
    }
    @objc private func persist() {
        guard prepared, !pages.isEmpty else { return }
        current.capture()
        model.data.open = pages.map { $0.item }
        model.data.lastFull = immersive
        model.data.selected = pages.firstIndex(of:current) ?? 0
        if let bytes = try? JSONEncoder().encode(model.data) {
            try? bytes.write(to:URL.applicationSupportDirectory.appendingPathComponent("session.json"),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        }
    }
    private func resume() {
        if let bytes = try? Data(contentsOf:URL.applicationSupportDirectory.appendingPathComponent("session.json")),
           let state = try? JSONDecoder().decode(Shelf.self,from:bytes), !state.open.isEmpty {
            model.data = state
            pages[0].item = state.open[0]
            pages[0].pending = state.open[0].y
            for item in state.open.dropFirst() { engine.didOpenTab(make(item)) }
            let idx = min(max(0,state.selected),pages.count-1)
            if idx != 0 { switchTo(pages[idx],load:false) }
        }
        if !UserDefaults.standard.bool(forKey:"seed04") {
            if model.data.saved.isEmpty { model.data.saved = Array(picks.prefix(4)) }
            UserDefaults.standard.set(true,forKey:"seed04")
        }
        prepared = true
        if model.data.lastFull == true { layout(true) }
        web.visit(current.item.url)
        if let url = delayedLink { delayedLink = nil; receiveShortcut(url) }
        if let item = notificationItem { newPage(item); notificationItem = nil }
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
        guard let page = pages.first(where:{ $0.view === webView }), let url = webView.url, ["http","https"].contains(url.scheme ?? "") else { return }
        SiteImages.shared.discover(webView)
        page.capture()
        let item = page.item
        model.data.recent.removeAll { $0.url == url }
        model.data.recent.insert(item,at:0)
        model.data.recent = Array(model.data.recent.prefix(100))
        if let y = page.pending {
            Task { [weak page] in
                for _ in 0..<16 {
                    try? await Task.sleep(for:.milliseconds(140))
                    guard let page, page.pending == y, webView.url == url, !webView.scrollView.isDragging else { page?.pending = nil; return }
                    if webView.scrollView.contentSize.height - webView.bounds.height >= y {
                        webView.scrollView.setContentOffset(CGPoint(x:0,y:y),animated:false)
                        break
                    }
                }
                page?.pending = nil
            }
        }
        persist()
    }
    @objc private func typing() { model.suggest(address.text ?? "") }
    private func library() {
        model.suggest("")
        let screen = LibraryScreen(model:model,go:{ [weak self] item,index in
            guard let self else { return }
            self.address.resignFirstResponder()
            if index == 4 { self.model.data.closed.removeAll { $0.url == item.url }; self.newPage(item) }
            else { self.current.pending = item.y; self.web.visit(item.url) }
        },submit:{ [weak self] text in
            guard let self else { return }
            self.address.text = text
            _ = self.textFieldShouldReturn(self.address)
        },remove:{ [weak self] index,item in
            guard let self else { return }
            withAnimation(.smooth) {
                switch index {
                case 0: self.model.data.saved.removeAll { $0.url == item.url }
                case 1: self.model.data.recent.removeAll { $0.domain == item.domain }
                case 3: self.model.data.reading.removeAll { $0.url == item.url }
                default: self.model.data.closed.removeAll { $0.url == item.url }
                }
            }
            self.persist()
        },done:{ [weak self] in self?.address.resignFirstResponder() })
        let host = UIHostingController(rootView:screen)
        host.view.backgroundColor = libraryBackground
        host.safeAreaRegions = []
        panel = host
        addChild(host)
        view.insertSubview(host.view,belowSubview:bar)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([host.view.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),host.view.bottomAnchor.constraint(equalTo:bar.topAnchor,constant:-6),host.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),host.view.trailingAnchor.constraint(equalTo:view.trailingAnchor)])
        host.didMove(toParent:self)
        host.view.alpha = 0
        host.view.transform = CGAffineTransform(translationX:0,y:18)
        UIView.animate(withDuration:0.28) { host.view.alpha = 1; host.view.transform = .identity }
    }
    private func hideLibrary() {
        model.request?.cancel()
        guard let host = panel else { return }
        panel = nil
        host.willMove(toParent:nil)
        UIView.animate(withDuration:0.24,animations:{ host.view.alpha = 0; host.view.transform = CGAffineTransform(translationX:0,y:12) }) { _ in
            host.view.removeFromSuperview()
            host.removeFromParent()
        }
    }
    private func toggleSuggestions() {
        if model.data.online { model.data.online = false; persist(); return }
        let a = UIAlertController(title:"Sugestões do Google",message:"O texto da busca será enviado ao Google enquanto você digita.",preferredStyle:.alert)
        a.addAction(UIAlertAction(title:"Cancelar",style:.cancel))
        a.addAction(UIAlertAction(title:"Ativar",style:.default) { _ in self.model.data.online = true; self.persist() })
        present(a,animated:true)
    }
    private func toast(_ text:String) {
        let label = UILabel()
        label.text = "   " + text + "   "
        label.font = .preferredFont(forTextStyle:.subheadline)
        label.textColor = .white
        label.backgroundColor = .black.withAlphaComponent(0.82)
        label.layer.cornerRadius = 18
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo:view.centerXAnchor),label.bottomAnchor.constraint(equalTo:bar.topAnchor,constant:-16),label.heightAnchor.constraint(equalToConstant:38),label.widthAnchor.constraint(lessThanOrEqualTo:view.widthAnchor,constant:-20)])
        label.alpha = 0
        UIView.animate(withDuration:0.2) { label.alpha = 1 }
        UIView.animate(withDuration:0.35,delay:2.2,options:.curveEaseOut,animations:{ label.alpha = 0 }) { _ in label.removeFromSuperview() }
    }
    private func saveItem(_ item:LinkItem) {
        model.data.saved.removeAll { $0.url == item.url }
        model.data.saved.insert(item,at:0)
        persist()
        toast("Favorito salvo")
    }
    private func performTool(_ key:String) {
        current.capture()
        var item = current.item
        let url = item.url
        switch key {
        case "zoom": adjustZoom()
        case "online": toggleSuggestions()
        case "desktop": toggleDesktop()
        case "webOnly":
            webOnly.toggle()
            pages.forEach { $0.view.allowsLinkPreview = !webOnly }
            if webOnly && web.url?.host == "open.spotify.com" { web.reload() }
            toast(webOnly ? "Apenas Web ativado" : "Apenas Web desativado")
        case "shortcut": editShortcut(item)
        case "extensions": extensionsMenu()
        case "full": full()
        case "find": web.findInteraction?.presentFindNavigator(showingReplace:false)
        case "share":
            let vc = UIActivityViewController(activityItems:[url],applicationActivities:nil)
            vc.popoverPresentationController?.sourceView = bar
            present(vc,animated:true)
        case "translate":
            let a = UIAlertController(title:"Traduzir para português",message:"O endereço desta página será enviado ao Google Tradutor. Use em páginas públicas.",preferredStyle:.alert)
            a.addAction(UIAlertAction(title:"Cancelar",style:.cancel))
            a.addAction(UIAlertAction(title:"Traduzir",style:.default) { _ in
                var c = URLComponents(string:"https://translate.google.com/translate")!
                c.queryItems = ["sl":"auto","tl":"pt","u":url.absoluteString].map { URLQueryItem(name:$0.key,value:$0.value) }
                if let target = c.url { self.newPage(LinkItem(target)) }
            })
            present(a,animated:true)
        case "save": saveItem(item)
        case "folder":
            let a = UIAlertController(title:"Adicionar favorito a…",message:"Digite uma pasta nova ou existente.",preferredStyle:.alert)
            a.addTextField { $0.text = item.title }
            a.addTextField { $0.placeholder = "Nome da pasta" }
            a.addAction(UIAlertAction(title:"Cancelar",style:.cancel))
            a.addAction(UIAlertAction(title:"Salvar",style:.default) { [weak a] _ in
                if let fields = a?.textFields {
                    item.title = fields[0].text?.isEmpty == false ? fields[0].text! : item.title
                    item.group = fields[1].text ?? ""
                    self.saveItem(item)
                }
            })
            present(a,animated:true)
        case "read":
            model.data.reading.removeAll { $0.url == url }
            model.data.reading.insert(item,at:0)
            persist()
            toast("Salvo na Lista de Leitura")
        case "remind": remind(item)
        case "play":
            web.evaluateJavaScript("document.getAnimations({subtree:true}).forEach(a=>a.play());document.querySelectorAll('svg').forEach(e=>e.unpauseAnimations?.());void 0")
            toast("Animações da página retomadas")
        case "hide":
            web.evaluateJavaScript(#"""
            (() => {
              if(window.velaPick) return;
              window.velaPick = e => {
                e.preventDefault(); e.stopImmediatePropagation();
                document.removeEventListener('click',window.velaPick,true);delete window.velaPick;
                const n=e.target;if(n===document.body||n===document.documentElement)return;
                (window.velaHidden??=[]).push([n,n.style.cssText]);
                n.animate([{opacity:1},{opacity:0}],{duration:320}).onfinish=()=>n.style.setProperty('display','none','important');
              };
              document.addEventListener('click',window.velaPick,true);
            })()
            """#)
            toast("Toque no item que deseja ocultar")
        case "show":
            web.evaluateJavaScript("if(window.velaPick){document.removeEventListener('click',window.velaPick,true);delete window.velaPick};for(const [n,s] of window.velaHidden||[]){n.style.cssText=s;n.animate([{opacity:0},{opacity:1}],300)};window.velaHidden=[];void 0")
        default: break
        }
    }
    private func remind(_ item:LinkItem) {
        let a = UIAlertController(title:"Me avisar para ler",message:item.domain,preferredStyle:.actionSheet)
        for (name,seconds) in [("Em 15 minutos",900),("Em 1 hora",3600),("Em 24 horas",86400)] {
            a.addAction(UIAlertAction(title:name,style:.default) { _ in
                Task {
                    let center = UNUserNotificationCenter.current()
                    do {
                        guard try await center.requestAuthorization(options:[.alert,.sound]) else { self.alert("Notificações desativadas","Ative as notificações do Vela nos Ajustes."); return }
                        let content = UNMutableNotificationContent()
                        content.title = "Continuar lendo"
                        content.body = item.title
                        content.userInfo = ["url":item.id]
                        let trigger = UNTimeIntervalNotificationTrigger(timeInterval:Double(seconds),repeats:false)
                        try await center.add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:trigger))
                        self.toast("Lembrete agendado")
                    } catch { self.alert("Lembrete",error.localizedDescription) }
                }
            })
        }
        a.addAction(UIAlertAction(title:"Cancelar",style:.cancel))
        a.popoverPresentationController?.sourceView = bar
        present(a,animated:true)
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) { completionHandler([.banner,.list]) }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping ()->Void) {
        if let text = response.notification.request.content.userInfo["url"] as? String, let url = URL(string:text), ["http","https"].contains(url.scheme ?? "") {
            Task { @MainActor in
                if self.prepared { self.newPage(LinkItem(url)) } else { self.notificationItem = LinkItem(url) }
            }
        }
        completionHandler()
    }
}

import CryptoKit
import Security

private enum StorePackage {
    static func id(_ url:URL?) -> String? {
        guard let url,url.scheme == "https",url.host == "chromewebstore.google.com" || url.host == "chrome.google.com",
              url.pathComponents.contains("detail"),let code = url.pathComponents.last,
              code.utf8.count == 32,code.utf8.allSatisfy({ (97...112).contains($0) }) else { return nil }
        return code
    }
    static func failure(_ text:String) -> NSError {
        NSError(domain:"Vela.Store",code:1,userInfo:[NSLocalizedDescriptionKey:text])
    }
    static var invalid: NSError { failure("Não foi possível confirmar a assinatura e o identificador do pacote CRX3.") }
    static func fields(_ bytes:Data) throws -> [Int:[Data]] {
        var cursor = 0
        func number() throws -> Int {
            var value = 0
            for shift in stride(from:0,to:35,by:7) {
                guard cursor < bytes.count else { throw invalid }
                let b = bytes[cursor]
                cursor += 1
                value |= Int(b & 127) << shift
                if b < 128 { return value }
            }
            throw invalid
        }
        var result = [Int:[Data]]()
        while cursor < bytes.count {
            let tag = try number()
            guard tag & 7 == 2 else { throw invalid }
            let length = try number()
            guard length <= bytes.count - cursor else { throw invalid }
            result[tag >> 3,default:[]].append(bytes.subdata(in:cursor..<(cursor+length)))
            cursor += length
        }
        return result
    }
    static func publicKey(_ spki:Data, rsa:Bool) -> SecKey? {
        var pos = 0
        func block(_ tag:UInt8) -> Range<Int>? {
            guard pos+2 <= spki.count,spki[pos] == tag else { return nil }
            pos += 1
            var len = Int(spki[pos]); pos += 1
            if len >= 128 {
                let n = len-128
                guard (1...4).contains(n),pos+n <= spki.count else { return nil }
                len = 0
                for _ in 0..<n { len = (len << 8) | Int(spki[pos]); pos += 1 }
            }
            guard pos+len <= spki.count else { return nil }
            return pos..<(pos+len)
        }
        guard let root = block(48),root.upperBound == spki.count,let algorithm = block(48) else { return nil }
        pos = algorithm.upperBound
        guard let key = block(3),key.count > 1,spki[pos] == 0 else { return nil }
        let raw = spki.subdata(in:(pos+1)..<key.upperBound)
        let attrs = [kSecAttrKeyType:rsa ? kSecAttrKeyTypeRSA : kSecAttrKeyTypeECSECPrimeRandom,kSecAttrKeyClass:kSecAttrKeyClassPublic] as CFDictionary
        return SecKeyCreateWithData(raw as CFData,attrs,nil)
    }
    static func unpack(_ data:Data,id:String) throws -> Data {
        guard data.count > 16, data.prefix(8) == Data([67,114,50,52,3,0,0,0]) else { throw invalid }
        let size = (8..<12).reversed().reduce(0) { ($0 << 8) | Int(data[$1]) }
        guard size < 1_048_576, size+16 < data.count else { throw invalid }
        let header = try fields(data.subdata(in:12..<(12+size)))
        guard let signed = header[10000]?.first,let rawID = try fields(signed)[1]?.first,rawID.count == 16 else { throw invalid }
        let name = String(decoding:rawID.flatMap { [97+($0 >> 4),97+($0 & 15)] },as:UTF8.self)
        guard name == id else { throw invalid }
        let zip = data.subdata(in:(12+size)..<data.count)
        guard zip.starts(with:[80,75,3,4]) else { throw invalid }
        var hash = SHA256()
        hash.update(data:Data("CRX3 SignedData\0".utf8))
        var length = UInt32(signed.count).littleEndian
        withUnsafeBytes(of:&length) { hash.update(bufferPointer:$0) }
        hash.update(data:signed)
        hash.update(data:zip)
        let digest = Data(hash.finalize())
        for type in [2,3] {
            for proof in header[type] ?? [] {
                let pair = try fields(proof)
                guard let encoded = pair[1]?.first,let signature = pair[2]?.first,
                      Data(SHA256.hash(data:encoded).prefix(16)) == rawID,
                      let key = publicKey(encoded,rsa:type == 2) else { continue }
                let algorithms:[SecKeyAlgorithm] = type == 2 ? [.rsaSignatureDigestPKCS1v15SHA256,.rsaSignatureDigestPSSSHA256] : [.ecdsaSignatureDigestX962SHA256]
                for algorithm in algorithms where SecKeyVerifySignature(key,algorithm,digest as CFData,signature as CFData,nil) { return zip }
            }
        }
        throw invalid
    }
    static func download(_ id:String) async throws -> URL {
        let url = URL(string:"https://clients2.google.com/service/update2/crx?response=redirect&prodversion=140.0.0.0&acceptformat=crx3&x=id%3D" + id + "%26installsource%3Dondemand%26uc")!
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (file,res) = try await session.download(from:url)
        guard let http = res as? HTTPURLResponse,http.statusCode == 200,res.url?.scheme == "https",let host = res.url?.host,
              host == "clients2.google.com" || host.hasSuffix(".googleusercontent.com") || host.hasSuffix(".gvt1.com") || host.hasSuffix(".google.com") else {
            throw failure("A loja não disponibilizou o pacote desta extensão.")
        }
        let size = try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size > 0,size <= 100*1024*1024 else { throw failure("Pacote vazio ou maior que 100 MB.") }
        let zip = try unpack(Data(contentsOf:file,options:.mappedIfSafe),id:id)
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(id+".zip")
        try zip.write(to:dest,options:.atomic)
        return dest
    }
}
extension Browser {
    private func syncStore() {
        let visible = StorePackage.id(web.url) != nil && !immersive && !address.isEditing && grid == nil && menuView == nil
        let alpha: CGFloat = visible ? 1 : 0
        guard storeButton.alpha != alpha else { return }
        storeButton.isUserInteractionEnabled = visible
        UIView.animate(withDuration:0.24,delay:0,options:.beginFromCurrentState) {
            self.storeButton.alpha = alpha
            self.storeButton.transform = visible ? .identity : CGAffineTransform(translationX:0,y:12)
        }
    }
    @objc private func installFromStore() {
        guard let id = StorePackage.id(web.url), !downloading else { return }
        if installed.contains(where:{ $0.2.lastPathComponent == id+".zip" }) {
            alert("Já instalada","Esta extensão já está no Vela. Abra o menu Extensões para gerenciá-la.")
            return
        }
        downloading = true
        storeButton.configuration?.title = "Baixando…"
        storeButton.isEnabled = false
        Task {
            defer {
                downloading = false
                storeButton.configuration?.title = "Instalar no Vela"
                storeButton.isEnabled = true
            }
            do {
                let file = try await StorePackage.download(id)
                await review(file)
            } catch { await showWhenReady("Não foi possível instalar",error.localizedDescription) }
        }
    }
    @objc private func openStore() {
        newPage(LinkItem(URL(string:"https://chromewebstore.google.com/category/extensions?hl=pt-BR")!))
    }
}

extension Browser {
    private var webOnly: Bool {
        get { !UserDefaults.standard.bool(forKey:"externalAppLinks") }
        set { UserDefaults.standard.set(!newValue,forKey:"externalAppLinks") }
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if action.targetFrame?.isMainFrame == true, let destination = action.request.url,
           ["http","https"].contains(destination.scheme ?? "") {
            preferences.preferredContentMode = SiteMode.desktop(destination) ? .desktop : .mobile
            SiteMode.apply(webView,to:destination)
        }
        guard webOnly else { decisionHandler(.allow, preferences); return }
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.cancel, preferences)
            return
        }
        let top = action.targetFrame?.isMainFrame ?? true
        if scheme == "spotify" {
            decisionHandler(.cancel, preferences)
            // Only map explicit music links. Ignore automatic app launches and auth callbacks.
            if top && action.navigationType == .linkActivated {
                let parts = url.absoluteString.split(separator:":")
                if parts.count == 3, ["album","artist","track","episode","show","playlist"].contains(String(parts[1])),
                   parts[2].count == 22, parts[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                   let target = URL(string:"https://open.spotify.com/" + String(parts[1]) + "/" + String(parts[2])) {
                    webView.visit(target)
                }
            }
            return
        }
        guard ["https","http","about","data","blob","javascript","webkit-extension"].contains(scheme) else {
            decisionHandler(.cancel, preferences)
            if action.navigationType == .linkActivated && webView === web { toast("Apenas Web • app externo bloqueado") }
            return
        }

        // WebKit WKNavigationDelegatePrivate.h: _WKNavigationActionPolicyAllowWithoutTryingAppLink.
        // Apply at policy time, including navigations initiated by scripts and redirects.
        let inBrowser = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2)
        if scheme == "http" || scheme == "https" {
            decisionHandler(inBrowser ?? .cancel, preferences)
        } else {
            decisionHandler(.allow, preferences)
        }
    }

    @objc private func displayMenu() {
        guard menuView == nil, !immersive else { return }
        let cover = UIControl(frame:view.bounds)
        cover.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        cover.addTarget(self,action:#selector(cancelMenu),for:.touchUpInside)
        let effect:UIVisualEffect
        if #available(iOS 26.0,*) { effect = UIGlassEffect(style:.regular) }
        else { effect = UIBlurEffect(style:.systemMaterial) }
        let box = UIVisualEffectView(effect:effect)
        box.layer.cornerCurve = .continuous
        box.layer.cornerRadius = 30
        box.clipsToBounds = true
        let scroll = UIScrollView()
        let list = UIStackView()
        list.axis = .vertical
        list.isLayoutMarginsRelativeArrangement = true
        list.directionalLayoutMargins = .init(top:10,leading:10,bottom:10,trailing:10)
        cover.addSubview(box)
        box.contentView.addSubview(scroll)
        scroll.addSubview(list)
        view.addSubview(cover)
        for v in [box,scroll,list] { v.translatesAutoresizingMaskIntoConstraints = false }
        let safe = cover.safeAreaLayoutGuide
        let align = box.leadingAnchor.constraint(equalTo:bar.leadingAnchor,constant:44)
        align.priority = .defaultHigh
        let width = box.widthAnchor.constraint(equalToConstant:278)
        width.priority = .init(999)
        let height = box.heightAnchor.constraint(equalToConstant:700)
        height.priority = .init(999)
        NSLayoutConstraint.activate([
            align,width,height,
            box.leadingAnchor.constraint(greaterThanOrEqualTo:safe.leadingAnchor,constant:10),
            box.trailingAnchor.constraint(lessThanOrEqualTo:safe.trailingAnchor,constant:-10),
            box.bottomAnchor.constraint(equalTo:bar.bottomAnchor),
            box.topAnchor.constraint(greaterThanOrEqualTo:safe.topAnchor,constant:10),
            scroll.leadingAnchor.constraint(equalTo:box.contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo:box.contentView.trailingAnchor),
            scroll.topAnchor.constraint(equalTo:box.contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo:box.contentView.bottomAnchor),
            list.topAnchor.constraint(equalTo:scroll.contentLayoutGuide.topAnchor),
            list.bottomAnchor.constraint(equalTo:scroll.contentLayoutGuide.bottomAnchor),
            list.leadingAnchor.constraint(equalTo:scroll.contentLayoutGuide.leadingAnchor),
            list.trailingAnchor.constraint(equalTo:scroll.contentLayoutGuide.trailingAnchor),
            list.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor)
        ])
        func divider() {
            let line = UIView()
            line.backgroundColor = .separator
            line.heightAnchor.constraint(equalToConstant:0.5).isActive = true
            list.addArrangedSubview(line)
        }
        func row(_ title:String,_ symbol:String,_ key:String,_ checked:Bool = false) {
            var config = UIButton.Configuration.plain()
            config.baseForegroundColor = .label
            config.image = UIImage(systemName:symbol) ?? UIImage(systemName:"globe")
            config.imagePadding = 12
            config.title = title + (checked ? "  ✓" : "")
            config.titleLineBreakMode = .byWordWrapping
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attrs = attributes
                attrs.font = .systemFont(ofSize:16,weight:.medium)
                return attrs
            }
            config.contentInsets = .init(top:10,leading:12,bottom:10,trailing:8)
            let b = UIButton(configuration:config)
            b.contentHorizontalAlignment = .leading
            b.heightAnchor.constraint(greaterThanOrEqualToConstant:47).isActive = true
            b.addAction(UIAction { [weak self] _ in self?.hideMenu(key) },for:.touchUpInside)
            list.addArrangedSubview(b)
        }
        row("Traduzir Site…","translate","translate")
        divider()
        row("Compartilhar","square.and.arrow.up","share")
        row("Adicionar a Favoritos","bookmark","save")
        row("Adicionar Favorito a…","book.badge.plus","folder")
        row("Adicionar à Tela de Início","plus.square","shortcut")
        divider()
        row("Tela Cheia","arrow.up.left.and.arrow.down.right","full")
        row("Apenas Web","globe","webOnly",webOnly)
        row("Versão para computador","desktopcomputer","desktop",SiteMode.desktop(web.url))
        row("Buscar na Página","doc.text.magnifyingglass","find")
        row("Zoom da Página","plus.magnifyingglass","zoom")
        row("Me Avisar","bell","remind")
        row("Reproduzir Todas as Animações","play.circle","play")
        row("Ocultar Itens que Distraem","eye.slash","hide")
        divider()
        row("Lista de Leitura","eyeglasses","read")
        row("Mostrar Itens Ocultos","eye","show")
        row("Extensões","puzzlepiece.extension","extensions")
        row("Sugestões do Google","magnifyingglass","online",model.data.online)
        menuView = cover
        menuBox = box
        view.layoutIfNeeded()
        box.transform = menuTransform(box)
        cover.alpha = 0
        UIView.animate(withDuration:0.38,delay:0,usingSpringWithDamping:0.87,initialSpringVelocity:0.15,options:.beginFromCurrentState,animations:{
            box.transform = .identity
            cover.alpha = 1
            self.bar.alpha = 0
            self.storeButton.alpha = 0
        })
    }
    private func menuTransform(_ box:UIView) -> CGAffineTransform {
        if UIAccessibility.isReduceMotionEnabled { return .identity }
        let button = search.arrangedSubviews[0]
        let point = button.convert(CGPoint(x:button.bounds.midX,y:button.bounds.midY),to:view)
        return CGAffineTransform(translationX:point.x-box.center.x,y:point.y-box.center.y).scaledBy(x:0.17,y:0.08)
    }
    @objc private func cancelMenu() { hideMenu(nil) }
    private func hideMenu(_ key:String?) {
        guard let cover = menuView,let box = menuBox,cover.isUserInteractionEnabled else { return }
        cover.isUserInteractionEnabled = false
        let shrink = menuTransform(box)
        UIView.animate(withDuration:0.39,delay:0,options:[.beginFromCurrentState,.curveEaseInOut],animations:{
            box.transform = shrink
            self.bar.alpha = key == "full" ? 0 : 1
        }) { _ in
            cover.removeFromSuperview()
            self.menuView = nil
            self.menuBox = nil
            self.syncStore()
            if let key { self.performTool(key) }
        }
        UIView.animate(withDuration:0.27,delay:0.10,options:[.curveEaseOut,.beginFromCurrentState]) { cover.alpha = 0 }
    }
    private func adjustZoom() {
        let a = UIAlertController(title:"Zoom da Página",message:nil,preferredStyle:.actionSheet)
        for n in [50,75,85,90,100,110,125,150,175,200,250,300] {
            a.addAction(UIAlertAction(title:"\(n)%" + (Int((web.pageZoom*100).rounded()) == n ? " ✓" : ""),style:.default) { _ in
                let zoom = Double(n)/100
                UIView.transition(with:self.stage,duration:0.25,options:.transitionCrossDissolve) { self.web.pageZoom = zoom }
                self.model.data.zoom[self.web.url?.host ?? ""] = zoom
                self.persist()
            })
        }
        a.addAction(UIAlertAction(title:"Cancelar",style:.cancel))
        a.popoverPresentationController?.sourceView = bar
        present(a,animated:true)
    }
}

import PhotosUI
private struct LaunchSite: Codable {
    let id:UUID
    let title:String
    let url:URL
    let full:Bool
    var link:String { "velabrowser://site/" + id.uuidString }
}
private struct ShortcutEditor: View {
    let item:LinkItem
    @State var name:String
    @State var full:Bool
    @State private var selection: PhotosPickerItem?
    @State private var photo:UIImage?
    @State private var symbol = ""
    @State private var result:LaunchSite?
    @State private var share:URL?
    @State private var failure = ""
    @Environment(\.dismiss) private var dismiss
    private var icon:some View {
        ZStack {
            if let photo {
                Image(uiImage:photo).resizable().scaledToFill().frame(width:100,height:100).clipped()
            } else if symbol.isEmpty { SiteIcon(link:item) }
            else {
                LinearGradient(colors:[Color.cyan,Color.blue,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing)
                Image(systemName:symbol).font(.system(size:48,weight:.semibold)).foregroundStyle(.white)
            }
        }.frame(width:100,height:100).clipShape(RoundedRectangle(cornerRadius:22))
    }
    private func save() {
        let entry = LaunchSite(id:UUID(),title:name.trimmingCharacters(in:.whitespacesAndNewlines),url:item.url,full:full)
        do {
            let file = URL.applicationSupportDirectory.appendingPathComponent("site-"+entry.id.uuidString+".json")
            try JSONEncoder().encode(entry).write(to:file,options:.atomic)
            let renderer = ImageRenderer(content:icon)
            renderer.scale = 5.12
            let text = entry.title.components(separatedBy:CharacterSet.alphanumerics.union(.whitespaces).inverted).joined().prefix(40)
            let png = URL.temporaryDirectory.appendingPathComponent((text.isEmpty ? "Vela" : String(text))+".png")
            if let bytes = renderer.uiImage?.pngData() { try bytes.write(to:png,options:.atomic); share = png }
            UIPasteboard.general.string = entry.link
            withAnimation(.smooth) { result = entry }
        } catch { failure = error.localizedDescription }
    }
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing:8) {
                        icon
                        Text(name).font(.headline).lineLimit(1)
                        Text(item.domain).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity).padding(.vertical,12)
                }
                if let result {
                    Section("Concluir no app Atalhos") {
                        Text("1. Salve o ícone em Arquivos e copie o link abaixo.")
                        if let share { ShareLink(item:share) { Label("Salvar ícone",systemImage:"square.and.arrow.up") } }
                        Button("Copiar link do Vela") { UIPasteboard.general.string = result.link }
                        Text("2. No app Atalhos, toque em +, adicione a ação Abrir URLs e cole o link no campo URL.")
                        Text("3. Nos detalhes do atalho, toque em Adicionar à Tela de Início. Use o nome “" + result.title + "” e escolha o ícone salvo em Arquivos.")
                        Button("Abrir Atalhos") {
                            UIPasteboard.general.string = result.link
                            UIApplication.shared.open(URL(string:"shortcuts://create-shortcut")!)
                        }
                    }
                } else {
                    Section("Atalho") {
                        TextField("Nome",text:$name)
                        Toggle("Abrir em tela cheia",isOn:$full)
                    }
                    Section("Ícone") {
                        HStack {
                            ForEach(["globe","star.fill","heart.fill","play.fill","music.note"],id:\.self) { sym in
                                Button { photo = nil; symbol = sym } label: { Image(systemName:sym).frame(maxWidth:.infinity,minHeight:36) }
                            }
                        }.buttonStyle(.borderless)
                        PhotosPicker(selection:$selection,matching:.images) { Label("Escolher foto",systemImage:"photo") }
                            .onChange(of:selection) { _,value in
                                Task { if let data = try? await value?.loadTransferable(type:Data.self) { photo = UIImage(data:data) } }
                            }
                        Button("Usar ícone do site") { selection = nil; photo = nil; symbol = "" }
                    }
                    Section {
                        Button("Preparar atalho e copiar link") { save() }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                    } footer: { Text("O iOS pede que você finalize no app Atalhos. O link abre este site no Vela deste iPhone.") }
                }
            }.navigationTitle("Tela de Início").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
extension Browser {
    private func editShortcut(_ item:LinkItem) {
        guard ["https","http"].contains(item.url.scheme ?? "") else { return }
        let screen = ShortcutEditor(item:item,name:item.title,full:true)
        present(UIHostingController(rootView:screen),animated:true)
    }
    func receiveShortcut(_ url:URL) {
        guard url.scheme == "velabrowser",url.host == "site",let id = UUID(uuidString:url.lastPathComponent),
              let bytes = try? Data(contentsOf:URL.applicationSupportDirectory.appendingPathComponent("site-"+id.uuidString+".json")),
              let site = try? JSONDecoder().decode(LaunchSite.self,from:bytes),site.id == id,
              ["https","http"].contains(site.url.scheme ?? "") else { return }
        guard prepared else { delayedLink = url; return }
        view.endEditing(true)
        if let grid { grid.willMove(toParent:nil); grid.view.removeFromSuperview(); grid.removeFromParent(); self.grid = nil }
        menuView?.removeFromSuperview()
        menuView = nil
        menuBox = nil
        if presentedViewController != nil { dismiss(animated:false) }
        bar.alpha = immersive ? 0 : 1
        if let existing = pages.first(where:{ ($0.view.url ?? $0.item.url) == site.url }) { switchTo(existing) }
        else { newPage(LinkItem(site.url,site.title)) }
        layout(site.full)
        syncBar()
    }
}

import AVFoundation

private enum SiteMode {
    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    static func desktop(_ url:URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        let modes = UserDefaults.standard.dictionary(forKey:"desktopByHost") as? [String:Bool] ?? [:]
        return modes[host] ?? (host == "open.spotify.com")
    }
    static func set(_ value:Bool,for host:String) {
        var modes = UserDefaults.standard.dictionary(forKey:"desktopByHost") as? [String:Bool] ?? [:]
        modes[host.lowercased()] = value
        UserDefaults.standard.set(modes,forKey:"desktopByHost")
    }
    static func apply(_ w:WKWebView,to url:URL?) {
        let agent = desktop(url) ? desktopUA : nil
        if w.customUserAgent != agent { w.customUserAgent = agent }
    }
}
private extension WKWebView {
    func visit(_ url:URL) {
        SiteMode.apply(self,to:url)
        load(URLRequest(url:url))
    }
}
extension Browser {
    private func toggleDesktop() {
        guard let url = web.url, let host = url.host, ["http","https"].contains(url.scheme ?? "") else { return }
        let desktop = !SiteMode.desktop(url)
        SiteMode.set(desktop,for:host)
        SiteMode.apply(web,to:url)
        current.pending = max(0,web.scrollView.contentOffset.y)
        web.reloadFromOrigin()
        toast(desktop ? "Versão para computador" : "Versão para celular")
    }
    // WebKit provides the focused document URL to Password AutoFill. Supply missing
    // semantic hints only. No value access, native message handler or credential store.
    private static let signInHints = #"""
    (() => {
      if (location.protocol !== 'https:') return;
      const hint = field => {
        if (!(field instanceof HTMLInputElement) || field.disabled || field.readOnly) return;
        const form = field.form;
        if (!form || form.autocomplete === 'off') return;
        const action = new URL(form.action || location.href,location.href);
        if (action.origin !== location.origin || action.protocol !== 'https:') return;
        const inputs = Array.from(form.elements).filter(e => e instanceof HTMLInputElement);
        const pass = inputs.filter(e => e.type === 'password');
        if (pass.length !== 1 || inputs.some(e => e.autocomplete.includes('new-password'))) return;
        const p = pass[0];
        const login = [form.id,form.name,location.pathname,p.name,p.id].join(' ');
        if (/signup|sign.up|register|registration|reset|recover|create.account|change.password|confirm.password|cadastro|nova.senha/i.test(login)) return;
        const candidates = inputs.slice(0,inputs.indexOf(p)).filter(e =>
            (e.type === 'email' || e.type === 'text' || e.type === 'tel') &&
            !e.disabled && !e.readOnly && e.getClientRects().length &&
            (e.type === 'email' || /username|user|e.?mail|login|usuario|identifier/i.test(e.id+' '+e.name)));
        if (candidates.length !== 1) return;
        const u = candidates[0];
        if (field !== u && field !== p) return;
        if (!u.hasAttribute('autocomplete')) u.setAttribute('autocomplete','username');
        if (!p.hasAttribute('autocomplete')) p.setAttribute('autocomplete','current-password');
      };
      const handle = event => hint(event.target);
      document.addEventListener('pointerdown',handle,true);
      document.addEventListener('focus',handle,true);
      document.querySelectorAll('input[type="password"]').forEach(hint);
    })();
    """#
}
