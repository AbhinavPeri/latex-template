// TeXPreview — a minimal, native live-reloading PDF viewer for LaTeX workflows.
//
// Watches a PDF on disk and reloads it in place whenever it changes, preserving
// scroll position, zoom, and page. Built on PDFKit, so pages render identically
// to Preview.app.

import AppKit
import PDFKit

/// Opt-in tracing for the reload path: `TEXPREVIEW_DEBUG=1`.
private let debugLog = ProcessInfo.processInfo.environment["TEXPREVIEW_DEBUG"] == "1"

private func trace(_ message: @autoclosure () -> String) {
    guard debugLog else { return }
    FileHandle.standardError.write("[texpreview] \(message())\n".data(using: .utf8)!)
}

// MARK: - SyncTeX bridge

/// Thin wrapper over the `synctex` CLI that ships with TeX Live. Parsing its
/// line-oriented output is far less work than reading the .synctex.gz format.
enum SyncTeX {
    struct SourceLocation {
        let file: String
        let line: Int
    }

    private static var binary: String {
        ProcessInfo.processInfo.environment["TEXPREVIEW_SYNCTEX"] ?? "synctex"
    }

    /// PDF position -> source location. `x`/`y` are in PDF points measured from
    /// the *top-left* of the page, which is what synctex expects.
    static func reverse(pdf: URL, page: Int, x: CGFloat, y: CGFloat) -> SourceLocation? {
        let spec = String(format: "%d:%.2f:%.2f:%@", page, x, y, pdf.path)
        guard let out = run(["edit", "-o", spec]) else { return nil }

        var file: String?
        var line: Int?
        for raw in out.split(separator: "\n") {
            let l = String(raw)
            if l.hasPrefix("Input:"), file == nil {
                file = String(l.dropFirst("Input:".count))
            } else if l.hasPrefix("Line:"), line == nil {
                line = Int(l.dropFirst("Line:".count).trimmingCharacters(in: .whitespaces))
            }
        }
        guard let f = file, let n = line else { return nil }
        return SourceLocation(file: (f as NSString).standardizingPath, line: n)
    }

    private static func run(_ args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = [binary] + args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch {
            trace("synctex launch failed: \(error.localizedDescription)")
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Editor launch

enum Editor {
    /// Known editor CLIs, tried in order. Override with TEXPREVIEW_EDITOR, e.g.
    ///   export TEXPREVIEW_EDITOR='nvim --server /tmp/nvim.sock --remote +{line} {file}'
    private static let candidates: [(path: String, args: (String, Int) -> [String])] = [
        ("/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code",
         { f, l in ["--goto", "\(f):\(l)"] }),
        ("/Applications/Cursor.app/Contents/Resources/app/bin/cursor",
         { f, l in ["--goto", "\(f):\(l)"] }),
        ("/Applications/Zed.app/Contents/MacOS/cli",
         { f, l in ["\(f):\(l)"] }),
    ]

    static func reveal(file: String, line: Int) {
        let env = ProcessInfo.processInfo.environment
        if let template = env["TEXPREVIEW_EDITOR"], !template.isEmpty {
            let cmd = template
                .replacingOccurrences(of: "{file}", with: "'\(file)'")
                .replacingOccurrences(of: "{line}", with: String(line))
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = ["-c", cmd]
            try? proc.run()
            return
        }

        for candidate in candidates
        where FileManager.default.isExecutableFile(atPath: candidate.path) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: candidate.path)
            proc.arguments = candidate.args(file, line)
            try? proc.run()
            return
        }

        NSWorkspace.shared.open(URL(fileURLWithPath: file))
    }
}

// MARK: - PDF view with command-click hook

final class ClickablePDFView: PDFView {
    var onCommandClick: ((PDFPage, NSPoint) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let viewPoint = convert(event.locationInWindow, from: nil)
            if let page = page(for: viewPoint, nearest: true) {
                onCommandClick?(page, convert(viewPoint, to: page))
                return
            }
        }
        super.mouseDown(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if NSEvent.modifierFlags.contains(.command) {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }
}

// MARK: - Reload state captured across a document swap

private struct ViewState {
    var pageIndex: Int
    var point: NSPoint
    var scaleFactor: CGFloat
    var autoScales: Bool
}

// MARK: - Controller

final class PreviewController: NSObject, NSWindowDelegate, PDFViewDelegate {
    private let url: URL
    private let pdfView = ClickablePDFView()
    private var window: NSWindow!

    private var dirSource: DispatchSourceFileSystemObject?
    private var dirFD: Int32 = -1
    private var pollTimer: Timer?
    private var debounce: DispatchWorkItem?

    private var lastStamp: (mtime: TimeInterval, size: Int64) = (0, 0)
    private var inverted = false
    private var activeHighlight: PDFAnnotation?

    /// Forward search drops a small sentinel file next to the PDF rather than
    /// using IPC; the directory is already under watch, so it arrives instantly.
    private var gotoFile: URL {
        url.deletingLastPathComponent().appendingPathComponent(".texpreview-goto")
    }

    private let hud = HUDLabel()
    private let placeholder = NSTextField(labelWithString: "")

    init(url: URL) {
        self.url = url.standardizedFileURL
        super.init()
    }

    // MARK: Window

    func show() {
        let frame = NSRect(x: 0, y: 0, width: 760, height: 940)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .visible
        window.title = url.lastPathComponent
        window.delegate = self
        window.setFrameAutosaveName("TeXPreviewWindow:\(url.path)")
        window.tabbingMode = .disallowed

        let container = NSView(frame: frame)
        container.autoresizingMask = [.width, .height]
        window.contentView = container
        window.minSize = NSSize(width: 360, height: 420)

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = NSEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        pdfView.backgroundColor = NSColor(name: "pageBackdrop") { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(calibratedWhite: 0.16, alpha: 1)
                : NSColor(calibratedWhite: 0.88, alpha: 1)
        }
        pdfView.delegate = self
        pdfView.wantsLayer = true
        pdfView.onCommandClick = { [weak self] page, point in
            self?.jumpToSource(page: page, point: point)
        }
        pdfView.displayBox = .cropBox
        container.addSubview(pdfView)

        // Pin to the content layout guide, not the raw bounds: with a transparent
        // full-size titlebar the window's top strip is reserved for the traffic
        // lights, and content must not slide underneath it.
        let topAnchor = (window.contentLayoutGuide as? NSLayoutGuide)?.topAnchor ?? container.topAnchor
        NSLayoutConstraint.activate([
            pdfView.topAnchor.constraint(equalTo: topAnchor),
            pdfView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            pdfView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        placeholder.stringValue = "Waiting for first build…"
        placeholder.font = .systemFont(ofSize: 13, weight: .medium)
        placeholder.textColor = .tertiaryLabelColor
        placeholder.alignment = .center
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])

        hud.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hud)
        NSLayoutConstraint.activate([
            hud.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            hud.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -18),
        ])

        if window.frameAutosaveName.isEmpty || !window.setFrameUsingName(window.frameAutosaveName) {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)

        loadDocument(initial: true)
        startWatching()

    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }

    // MARK: Loading

    private func captureState() -> ViewState? {
        guard let doc = pdfView.document,
              let dest = pdfView.currentDestination,
              let page = dest.page
        else { return nil }
        return ViewState(
            pageIndex: doc.index(for: page),
            point: dest.point,
            scaleFactor: pdfView.scaleFactor,
            autoScales: pdfView.autoScales
        )
    }

    private func restore(_ state: ViewState, into doc: PDFDocument) {
        let idx = min(max(state.pageIndex, 0), max(doc.pageCount - 1, 0))
        guard let page = doc.page(at: idx) else { return }
        pdfView.autoScales = state.autoScales
        if !state.autoScales { pdfView.scaleFactor = state.scaleFactor }
        pdfView.go(to: PDFDestination(page: page, at: state.point))
    }

    /// Attempts to load the PDF. latexmk rewrites the file in place, so a read can
    /// land mid-write and yield a nil/0-page document; retry briefly before giving up.
    private func loadDocument(initial: Bool = false, attempt: Int = 0) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            placeholder.isHidden = false
            placeholder.stringValue = "Waiting for first build…"
            return
        }

        let state = captureState()

        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            if attempt < 12 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.loadDocument(initial: initial, attempt: attempt + 1)
                }
            } else {
                placeholder.isHidden = false
                placeholder.stringValue = "Could not read PDF"
            }
            return
        }

        placeholder.isHidden = true
        trace("reload: \(doc.pageCount) pages, restoring=\(state.map { "page \($0.pageIndex)" } ?? "none"), attempt=\(attempt)")
        pdfView.document = doc
        if let state {
            restore(state, into: doc)
        } else if let first = doc.page(at: 0) {
            // PDFKit anchors a freshly installed document from the bottom of the
            // scroll view, which lands you on the last page. Pin to the top.
            let top = NSPoint(x: 0, y: first.bounds(for: .cropBox).maxY)
            let dest = PDFDestination(page: first, at: top)
            pdfView.go(to: dest)
            DispatchQueue.main.async { [weak self] in self?.pdfView.go(to: dest) }
        }
        updateTitle(pageCount: doc.pageCount)
        stampFile()
        if !initial { hud.flash("Updated") }
    }

    private func updateTitle(pageCount: Int) {
        let name = url.lastPathComponent
        window.title = pageCount > 0 ? "\(name) — \(pageCount) page\(pageCount == 1 ? "" : "s")" : name
    }

    // MARK: Watching

    private func stampFile() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        lastStamp = (mtime, size)
    }

    private func fileChanged() -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return false }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        return mtime != lastStamp.mtime || size != lastStamp.size
    }

    /// Watches the *containing directory*: TeX engines replace the PDF rather than
    /// mutating it, which invalidates any fd held on the file itself.
    private func startWatching() {
        let dir = url.deletingLastPathComponent()
        dirFD = open(dir.path, O_EVTONLY)
        if dirFD >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: dirFD,
                eventMask: [.write, .extend, .attrib, .rename, .delete],
                queue: .main
            )
            src.setEventHandler { [weak self] in
                self?.checkForwardSearch()
                self?.scheduleReload()
            }
            src.setCancelHandler { [weak self] in
                if let fd = self?.dirFD, fd >= 0 { close(fd) }
                self?.dirFD = -1
            }
            src.resume()
            dirSource = src
        }

        // Safety net for events the vnode source misses (network volumes, editors
        // that write through temp files in another directory, first-ever build).
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.checkForwardSearch()
            if self.pdfView.document == nil || self.fileChanged() { self.scheduleReload() }
        }
    }

    private func scheduleReload() {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.pdfView.document == nil || self.fileChanged() else { return }
            trace("change detected on \(self.url.lastPathComponent)")
            self.loadDocument()
        }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }


    // MARK: SyncTeX

    /// Command-click in the PDF -> open the editor at the source line.
    private func jumpToSource(page: PDFPage, point: NSPoint) {
        guard let doc = pdfView.document else { return }
        let bounds = page.bounds(for: .mediaBox)
        let pageNumber = doc.index(for: page) + 1
        // PDF pages are bottom-origin; synctex wants top-origin.
        let x = point.x - bounds.minX
        let y = bounds.maxY - point.y

        guard let loc = SyncTeX.reverse(pdf: url, page: pageNumber, x: x, y: y) else {
            hud.flash("No source for that spot")
            return
        }
        trace("reverse: page \(pageNumber) (\(Int(x)),\(Int(y))) -> \(loc.file):\(loc.line)")
        Editor.reveal(file: loc.file, line: loc.line)
        hud.flash("\((loc.file as NSString).lastPathComponent):\(loc.line)")
    }

    /// Editor -> PDF. The sentinel holds "page h v W H" in PDF points, already
    /// resolved by scripts/forward-search.sh (which has synctex on PATH).
    private func checkForwardSearch() {
        let file = gotoFile
        guard FileManager.default.fileExists(atPath: file.path),
              let text = try? String(contentsOf: file, encoding: .utf8)
        else { return }
        try? FileManager.default.removeItem(at: file)

        let nums = text.split(whereSeparator: { " \n\t".contains($0) }).compactMap { Double($0) }
        guard nums.count >= 5, let doc = pdfView.document else { return }

        let index = Int(nums[0]) - 1
        guard index >= 0, index < doc.pageCount, let page = doc.page(at: index) else { return }

        let bounds = page.bounds(for: .mediaBox)
        let h = CGFloat(nums[1]), v = CGFloat(nums[2])
        let w = CGFloat(nums[3]), ht = CGFloat(nums[4])
        // v is the baseline measured from the page top; the box rises by H.
        let rect = NSRect(
            x: bounds.minX + h,
            y: bounds.maxY - v,
            width: max(w, 10),
            height: max(ht, 11)
        )

        trace("forward: page \(index + 1) rect \(rect)")
        pdfView.go(to: rect.insetBy(dx: -40, dy: -120), on: page)
        flashHighlight(rect, on: page)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func flashHighlight(_ rect: NSRect, on page: PDFPage) {
        if let old = activeHighlight { old.page?.removeAnnotation(old) }

        let annotation = PDFAnnotation(
            bounds: rect.insetBy(dx: -3, dy: -2),
            forType: .highlight,
            withProperties: nil
        )
        annotation.color = NSColor.systemYellow.withAlphaComponent(0.5)
        page.addAnnotation(annotation)
        activeHighlight = annotation

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self, weak annotation] in
            guard let annotation, self?.activeHighlight === annotation else { return }
            annotation.page?.removeAnnotation(annotation)
            self?.activeHighlight = nil
        }
    }

    // MARK: Actions

    @objc func zoomIn(_ sender: Any?) { pdfView.autoScales = false; pdfView.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { pdfView.autoScales = false; pdfView.zoomOut(sender) }
    @objc func actualSize(_ sender: Any?) { pdfView.autoScales = false; pdfView.scaleFactor = 1.0 }
    @objc func fitWidth(_ sender: Any?) { pdfView.autoScales = true }

    @objc func toggleInvert(_ sender: Any?) {
        inverted.toggle()
        pdfView.layer?.filters = inverted ? [CIFilter(name: "CIColorInvert")!] : []
    }

    @objc func reloadNow(_ sender: Any?) { loadDocument() }

    @objc func revealInFinder(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

// MARK: - Transient status pill

final class HUDLabel: NSVisualEffectView {
    private let label = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        alphaValue = 0

        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func flash(_ text: String) {
        label.stringValue = text
        hideWork?.cancel()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            animator().alphaValue = 1
        }
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.45
                self?.animator().alphaValue = 0
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }
}

// MARK: - Menu

private func buildMenu(target: PreviewController) {
    let main = NSMenu()

    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "About TeXPreview", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Hide TeXPreview", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    appMenu.addItem(withTitle: "Quit TeXPreview", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    main.addItem(appItem)

    let fileItem = NSMenuItem()
    let fileMenu = NSMenu(title: "File")
    add(fileMenu, "Reload", #selector(PreviewController.reloadNow(_:)), "r", target)
    add(fileMenu, "Reveal in Finder", #selector(PreviewController.revealInFinder(_:)), "R", target)
    fileMenu.addItem(.separator())
    fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    fileItem.submenu = fileMenu
    main.addItem(fileItem)

    let viewItem = NSMenuItem()
    let viewMenu = NSMenu(title: "View")
    add(viewMenu, "Zoom In", #selector(PreviewController.zoomIn(_:)), "+", target)
    add(viewMenu, "Zoom Out", #selector(PreviewController.zoomOut(_:)), "-", target)
    add(viewMenu, "Actual Size", #selector(PreviewController.actualSize(_:)), "0", target)
    add(viewMenu, "Fit Width", #selector(PreviewController.fitWidth(_:)), "9", target)
    viewMenu.addItem(.separator())
    let inv = add(viewMenu, "Invert Colors", #selector(PreviewController.toggleInvert(_:)), "i", target)
    inv.keyEquivalentModifierMask = [.command, .shift]
    viewMenu.addItem(.separator())
    viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        .keyEquivalentModifierMask = [.command, .control]
    viewItem.submenu = viewMenu
    main.addItem(viewItem)

    NSApp.mainMenu = main
}

@discardableResult
private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String, _ target: AnyObject) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.target = target
    menu.addItem(item)
    return item
}

// MARK: - Entry point

let args = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
guard let path = args.first else {
    FileHandle.standardError.write("usage: texpreview <file.pdf>\n".data(using: .utf8)!)
    exit(2)
}

let fileURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let controller = PreviewController(url: fileURL)
buildMenu(target: controller)

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller: PreviewController
    init(controller: PreviewController) { self.controller = controller }
    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.show()
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let delegate = AppDelegate(controller: controller)
app.delegate = delegate
app.run()
