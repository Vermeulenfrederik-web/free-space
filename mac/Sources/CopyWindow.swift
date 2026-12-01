// Free Space - catalogus van schijven, kaarten en projecten
// Copyright (C) 2026 Fred Raket
// Vrije software onder de GNU GPL v3.0 of later, zie LICENSE.

import AppKit

/// Venstertje met de voortgang van het kopiëren: totaal, huidig bestand, snelheid, resterende tijd, stoppen.
final class CopyProgressWindow: NSWindowController {
    private static var all: [CopyProgressWindow] = []
    private let titleLabel = NSTextField(labelWithString: "")
    private let fileLabel = NSTextField(labelWithString: "Voorbereiden…")
    private let detailLabel = NSTextField(labelWithString: "")
    private let totalBar = NSProgressIndicator()
    private let fileBar = NSProgressIndicator()
    private let stopButton = NSButton(title: "Stoppen", target: nil, action: nil)
    private let finderButton = NSButton(title: "Toon in Finder", target: nil, action: nil)
    private var folder: String?
    private var finished = false
    /// Gelezen door de kopieer-thread.
    private(set) var stopped = false

    static func open(title: String) -> CopyProgressWindow {
        let w = CopyProgressWindow(title: title)
        all.append(w)
        w.showWindow(nil)
        w.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return w
    }

    init(title: String) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 210),
                           styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        win.title = "Kopiëren naar \(title)"
        win.appearance = NSAppearance(named: .darkAqua)
        win.isReleasedWhenClosed = false
        win.center()
        super.init(window: win)
        titleLabel.stringValue = "Kopiëren naar \(title)"
        titleLabel.font = .boldSystemFont(ofSize: 14)
        fileLabel.lineBreakMode = .byTruncatingMiddle
        fileLabel.textColor = .secondaryLabelColor
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        for b in [totalBar, fileBar] {
            b.isIndeterminate = false
            b.minValue = 0
            b.maxValue = 1
            b.style = .bar
        }
        fileBar.controlSize = .small
        stopButton.target = self
        stopButton.action = #selector(stop)
        finderButton.target = self
        finderButton.action = #selector(showFinder)
        finderButton.isHidden = true
        let buttons = NSStackView(views: [NSView(), finderButton, stopButton])
        buttons.orientation = .horizontal
        let stack = NSStackView(views: [titleLabel, totalBar, fileLabel, fileBar, detailLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            totalBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            fileBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            fileLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
        ])
        win.contentView = root
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: win, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            if !self.finished { self.stopped = true }       // venster dicht = stoppen
            CopyProgressWindow.all.removeAll { $0 === self }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(phase: String, file: String, total: Double, fileFrac: Double, detail: String) {
        guard !finished else { return }
        totalBar.doubleValue = total
        fileBar.doubleValue = fileFrac
        fileLabel.stringValue = "\(phase): \(file)"
        detailLabel.stringValue = detail
    }

    func finish(ok: Bool, text: String, folder: String?) {
        finished = true
        self.folder = folder
        totalBar.doubleValue = 1
        fileBar.isHidden = true
        titleLabel.stringValue = ok ? "Klaar: alles gekopieerd en gecontroleerd" : "Klaar, maar niet alles is gelukt"
        titleLabel.textColor = ok ? NSColor.systemGreen : NSColor.systemOrange
        fileLabel.stringValue = text
        fileLabel.lineBreakMode = .byWordWrapping
        fileLabel.maximumNumberOfLines = 4
        detailLabel.stringValue = "De catalogus wordt nu bijgewerkt."
        stopButton.title = "Sluiten"
        finderButton.isHidden = folder == nil
        window?.setContentSize(NSSize(width: 520, height: 240))
    }

    @objc private func stop() {
        if finished { window?.close(); return }
        stopped = true
        stopButton.isEnabled = false
        stopButton.title = "Stoppen…"
    }

    @objc private func showFinder() {
        if let f = folder { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: f) }
    }
}
