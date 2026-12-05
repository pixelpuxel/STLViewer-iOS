import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()
    private let detailLabel = UILabel()
    private let openButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .large)
    private var importID: UUID?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.075, alpha: 1)
        let symbol = UIImageView(image: UIImage(systemName: "cube.transparent.fill"))
        symbol.tintColor = .systemMint; symbol.contentMode = .scaleAspectFit
        symbol.heightAnchor.constraint(equalToConstant: 72).isActive = true
        statusLabel.text = "Datei wird übernommen …"
        statusLabel.font = .preferredFont(forTextStyle: .title2); statusLabel.textColor = .white
        detailLabel.text = "Wird lokal in STL Viewer gespeichert."
        detailLabel.font = .preferredFont(forTextStyle: .body); detailLabel.textColor = .lightGray
        for label in [statusLabel, detailLabel] {
            label.numberOfLines = 0; label.textAlignment = .center; label.adjustsFontForContentSizeCategory = true
        }
        var configuration = UIButton.Configuration.filled()
        configuration.title = "In STL Viewer öffnen"; configuration.baseBackgroundColor = .systemMint
        configuration.baseForegroundColor = .black; configuration.contentInsets = .init(top: 16, leading: 20, bottom: 16, trailing: 20)
        openButton.configuration = configuration; openButton.isHidden = true
        openButton.addTarget(self, action: #selector(openApp), for: .touchUpInside)
        let close = UIButton(type: .system)
        close.setTitle("Schließen", for: .normal); close.tintColor = .lightGray
        close.addTarget(self, action: #selector(closeExtension), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [symbol, statusLabel, detailLabel, spinner, openButton, close])
        stack.axis = .vertical; stack.spacing = 24; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -28),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        ])
        spinner.startAnimating()
        Task { await receiveFiles() }
    }
    private func receiveFiles() async {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var files: [URL] = []
            for provider in providers {
                let file = try await SharedFileReceiver.receive(provider,into:directory)
                files.append(file)
            }
            guard let primary = files.first(where: {SharedImportInbox.extensions.contains($0.pathExtension.lowercased())}) else {
                throw ViewerError.invalid("Bitte eine STL-, OBJ-, ZIP-, 3MF- oder G-Code-Datei teilen.")
            }
            let transferred = files
            importID = try await Task.detached(priority: .userInitiated) {try SharedImportInbox.stage(files: transferred, primary: primary)}.value
            spinner.stopAnimating(); statusLabel.text = "Datei gespeichert"
            detailLabel.text = primary.lastPathComponent + "\nSTL Viewer wird geöffnet …"
            openButton.isHidden = false; openHostApp()
        } catch {
            spinner.stopAnimating(); statusLabel.text = "Datei nicht übernommen"; detailLabel.text = error.localizedDescription
        }
    }
    @objc private func closeExtension() { extensionContext?.completeRequest(returningItems: nil) }
    @objc private func openApp() { openHostApp() }
    private func openHostApp() {
        guard let importID else { return }
        let url = SharedImportInbox.link(for: importID)
        openButton.isEnabled = false
        extensionContext?.open(url) { [weak self] opened in
            Task { @MainActor in
                guard let self else { return }
                if opened { self.closeExtension() } else { self.openThroughResponderChain(url) }
            }
        }
    }
    /// Same modern, scene-aware opening path used by Seedream's Share Extension.
    private func openThroughResponderChain(_ url: URL) {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:]) { [weak self] opened in
                    Task { @MainActor in
                        guard let self else { return }
                        if opened { self.closeExtension() } else { self.showOpenFallback() }
                    }
                }
                return
            }
            responder = current.next
        }
        showOpenFallback()
    }
    private func showOpenFallback() {
        openButton.isEnabled = true
        detailLabel.text = "Die Datei ist sicher gespeichert. Tippe auf „In STL Viewer öffnen“. Falls iOS den Wechsel verhindert, öffne STL Viewer – die Datei wird dort automatisch übernommen."
    }
}
