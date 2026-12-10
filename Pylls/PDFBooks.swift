import SwiftUI
import PDFKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import UniformTypeIdentifiers

/// PDF books a grown-up imported, copied into Application Support/Books.
enum PDFBookStore {
    static var directoryURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("Books", isDirectory: true)
    }

    static func url(for fileName: String) -> URL? {
        directoryURL?.appendingPathComponent(fileName)
    }

    /// Copies a picked PDF into Pylls' own storage and returns its new file name.
    static func importFile(at source: URL) -> String? {
        guard let directoryURL else { return nil }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let fileName = "\(UUID().uuidString).pdf"
        let destination = directoryURL.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            return nil
        }
        guard PDFDocument(url: destination) != nil else {
            try? FileManager.default.removeItem(at: destination)
            return nil
        }
        return fileName
    }

    static func delete(named fileName: String) {
        guard let url = url(for: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// JPEG cover made from page 1.
    static func coverData(forFile fileName: String) -> Data? {
        guard let url = url(for: fileName),
              let document = PDFDocument(url: url),
              let page = document.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let scale = 600 / max(bounds.width, bounds.height, 1)
        let size = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        let thumbnail = page.thumbnail(of: size, for: .mediaBox)
#if os(iOS)
        return thumbnail.jpegData(compressionQuality: 0.85)
#else
        guard let tiff = thumbnail.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
#endif
    }
}

struct PDFDestination: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    /// Used to remember the last page read.
    let fileName: String
}

/// Last page read, per book file.
enum PDFReadingPosition {
    private static func key(_ fileName: String) -> String { "pylls.pdf-last-page.\(fileName)" }

    static func page(for fileName: String) -> Int {
        UserDefaults.standard.integer(forKey: key(fileName))
    }

    static func save(_ page: Int, for fileName: String) {
        UserDefaults.standard.set(page, forKey: key(fileName))
    }
}

/// Lets the big page buttons (and debug screenshots) turn pages in either reader.
@MainActor
final class PDFReaderController: ObservableObject {
    var goNext: (() -> Void)?
    var goPrevious: (() -> Void)?

    func next() { goNext?() }
    func previous() { goPrevious?() }
}

enum PDFPageRenderer {
    /// Renders one page to fit `size` (points) at the screen's scale.
    static func image(for page: PDFPage, fitting size: CGSize, scale: CGFloat) -> PlatformImage {
        let pixelSize = CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
        return page.thumbnail(of: pixelSize, for: .cropBox)
    }
}

#if os(iOS)
/// One page of the book, drawn from PDFKit. `index` past the last page is a blank back page.
final class PDFPageController: UIViewController {
    let document: PDFDocument
    let index: Int
    private let imageView = UIImageView()
    private var renderedSize: CGSize = .zero

    init(document: PDFDocument, index: Int) {
        self.document = document
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        imageView.contentMode = .scaleAspectFit
        imageView.frame = view.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(imageView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size.width > 0, size.height > 0, size != renderedSize else { return }
        renderedSize = size
        if let page = document.page(at: index) {
            imageView.image = PDFPageRenderer.image(for: page, fitting: size, scale: view.window?.screen.scale ?? 2)
        } else {
            imageView.image = nil
        }
    }
}

/// Page-curl book on iPhone/iPad: UIPageViewController(.pageCurl). iPhone shows one page;
/// iPad in landscape shows two pages with the spine in the middle. Tap the left/right
/// edge or swipe to turn a page.
struct PageCurlPDFView: UIViewControllerRepresentable {
    let document: PDFDocument
    let twoUp: Bool
    @Binding var pageIndex: Int
    let controller: PDFReaderController

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let spine: UIPageViewController.SpineLocation = twoUp ? .mid : .min
        let pager = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal,
                                         options: [.spineLocation: NSNumber(value: spine.rawValue)])
        pager.isDoubleSided = twoUp
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .clear
        context.coordinator.pager = pager
        context.coordinator.show(startingAt: pageIndex, direction: .forward, animated: false)

        controller.goNext = { [weak coordinator = context.coordinator] in coordinator?.turn(forward: true) }
        controller.goPrevious = { [weak coordinator = context.coordinator] in coordinator?.turn(forward: false) }
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PageCurlPDFView
        weak var pager: UIPageViewController?

        init(_ parent: PageCurlPDFView) { self.parent = parent }

        private var pageCount: Int { parent.document.pageCount }
        /// In two-up, an odd page count gets one blank back page.
        private var slotCount: Int { parent.twoUp && pageCount % 2 == 1 ? pageCount + 1 : pageCount }
        private var step: Int { parent.twoUp ? 2 : 1 }

        func page(_ index: Int) -> PDFPageController {
            PDFPageController(document: parent.document, index: index)
        }

        func show(startingAt index: Int, direction: UIPageViewController.NavigationDirection, animated: Bool) {
            guard let pager, pageCount > 0 else { return }
            var start = min(max(0, index), pageCount - 1)
            if parent.twoUp { start -= start % 2 }
            let controllers: [UIViewController] = parent.twoUp ? [page(start), page(start + 1)] : [page(start)]
            pager.setViewControllers(controllers, direction: direction, animated: animated)
            report(start)
        }

        func turn(forward: Bool) {
            guard let current = pager?.viewControllers?.first as? PDFPageController else { return }
            let target = current.index + (forward ? step : -step)
            guard target >= 0, target < slotCount else { return }
            show(startingAt: target, direction: forward ? .forward : .reverse, animated: true)
        }

        private func report(_ index: Int) {
            DispatchQueue.main.async { self.parent.pageIndex = index }
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? PDFPageController, current.index > 0 else { return nil }
            return page(current.index - 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? PDFPageController, current.index + 1 < slotCount else { return nil }
            return page(current.index + 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let first = pageViewController.viewControllers?.first as? PDFPageController else { return }
            report(first.index)
        }
    }
}
#else
/// Mac book: the page turns with a 3D flip around its left edge (about 0.5 s).
/// Arrow keys and the big buttons turn pages.
struct MacFlipPDFView: View {
    let document: PDFDocument
    @Binding var pageIndex: Int
    let controller: PDFReaderController

    private enum Turn { case forward(from: Int, to: Int), backward(from: Int, to: Int) }

    @State private var turn: Turn?
    @State private var angle: Double = 0
    private let duration = 0.5

    var body: some View {
        GeometryReader { geo in
            let size = pageSize(in: geo.size)
            ZStack {
                pageImage(baseIndex, size: size)
                if let top = topIndex {
                    pageImage(top, size: size)
                        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0),
                                          anchor: .leading, perspective: 0.6)
                        .shadow(color: .black.opacity(0.25), radius: 12, x: 6)
                }
            }
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 30)
        .onAppear {
            controller.goNext = { flip(forward: true) }
            controller.goPrevious = { flip(forward: false) }
        }
    }

    private var baseIndex: Int {
        switch turn {
        case .forward(_, let to): return to
        case .backward(let from, _): return from
        case nil: return pageIndex
        }
    }

    private var topIndex: Int? {
        switch turn {
        case .forward(let from, _): return from
        case .backward(_, let to): return to
        case nil: return nil
        }
    }

    private func pageSize(in available: CGSize) -> CGSize {
        guard let page = document.page(at: max(0, min(pageIndex, document.pageCount - 1))) else { return available }
        let bounds = page.bounds(for: .cropBox)
        let ratio = bounds.width / max(bounds.height, 1)
        var height = available.height
        var width = height * ratio
        if width > available.width {
            width = available.width
            height = width / max(ratio, 0.01)
        }
        return CGSize(width: width, height: height)
    }

    @ViewBuilder
    private func pageImage(_ index: Int, size: CGSize) -> some View {
        if let page = document.page(at: index) {
            Image(nsImage: PDFPageRenderer.image(for: page, fitting: size, scale: NSScreen.main?.backingScaleFactor ?? 2))
                .resizable()
                .scaledToFit()
                .frame(width: size.width, height: size.height)
                .background(Color.white)
        } else {
            Color.white.frame(width: size.width, height: size.height)
        }
    }

    private func flip(forward: Bool) {
        guard turn == nil else { return }
        let target = pageIndex + (forward ? 1 : -1)
        guard target >= 0, target < document.pageCount else { return }
        if forward {
            angle = 0
            turn = .forward(from: pageIndex, to: target)
            withAnimation(.easeInOut(duration: duration)) { angle = -90 }
        } else {
            angle = -90
            turn = .backward(from: pageIndex, to: target)
            withAnimation(.easeInOut(duration: duration)) { angle = 0 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            pageIndex = target
            turn = nil
            angle = 0
        }
    }
}
#endif

/// Full-screen reader that stays inside Pylls (works under Guided Access and Kid Lock).
struct PDFReaderView: View {
    let destination: PDFDestination
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = PDFReaderController()
    @State private var document: PDFDocument?
    @State private var pageIndex = 0

    var body: some View {
        ZStack {
            PyllsTheme.cream.ignoresSafeArea()
            if let document {
                reader(document)
            } else {
                Text("This book couldn’t be opened.")
                    .font(PyllsTheme.heavy(20))
                    .foregroundStyle(PyllsTheme.ink)
            }
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .frame(width: 68, height: 68)
                    .background(PyllsTheme.lockBlue, in: Circle())
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            }
            .buttonStyle(.plain)
            .padding(16)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close book")
        }
        .overlay(alignment: .bottom) {
            HStack {
                pageButton("chevron.left", label: "Previous page", key: .leftArrow) { controller.previous() }
                Spacer()
                if let document {
                    Text("\(min(pageIndex + 1, document.pageCount)) / \(document.pageCount)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(PyllsTheme.ink.opacity(0.6))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.white.opacity(0.85), in: Capsule())
                }
                Spacer()
                pageButton("chevron.right", label: "Next page", key: .rightArrow) { controller.next() }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .onAppear(perform: load)
        .onChange(of: pageIndex) { PDFReadingPosition.save($0, for: destination.fileName) }
#if os(macOS)
        .frame(minWidth: 820, minHeight: 680)
#endif
    }

    @ViewBuilder
    private func reader(_ document: PDFDocument) -> some View {
#if os(iOS)
        GeometryReader { geo in
            let twoUp = UIDevice.current.userInterfaceIdiom == .pad && geo.size.width > geo.size.height
            PageCurlPDFView(document: document, twoUp: twoUp, pageIndex: $pageIndex, controller: controller)
                .id(twoUp)
                .padding(.horizontal, twoUp ? 24 : 8)
                .padding(.top, 92)
                .padding(.bottom, 96)
        }
#else
        MacFlipPDFView(document: document, pageIndex: $pageIndex, controller: controller)
            .padding(.horizontal, 40)
            .padding(.bottom, 70)
#endif
    }

    private func load() {
        guard document == nil else { return }
        document = PDFDocument(url: destination.url)
        let saved = PDFReadingPosition.page(for: destination.fileName)
        pageIndex = min(max(0, saved), max(0, (document?.pageCount ?? 1) - 1))
#if DEBUG
        DebugSamplePDF.scheduleScreenshotFlip(controller)
#endif
    }

    private func pageButton(_ symbol: String, label: String, key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(PyllsTheme.band)
                .frame(width: 64, height: 64)
                .background(Color.white.opacity(0.95), in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: [])
        .accessibilityLabel(label)
    }
}

#if DEBUG
/// CI only: an original 5-page test PDF (no real book is ever bundled or committed),
/// and an optional slowed-down page turn so a screenshot can catch it mid-flip.
enum DebugSamplePDF {
    static func make() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("debug-sample.pdf")
#if os(iOS)
        let bounds = CGRect(x: 0, y: 0, width: 420, height: 600)
        let colors: [UIColor] = [.systemBlue, .systemOrange, .systemGreen, .systemPurple, .systemRed]
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        do {
            try renderer.writePDF(to: url) { context in
                for number in 1...5 {
                    context.beginPage()
                    let color = colors[number - 1]
                    color.withAlphaComponent(0.15).setFill()
                    UIRectFill(bounds)
                    color.setFill()
                    UIBezierPath(ovalIn: CGRect(x: 110, y: 150, width: 200, height: 200)).fill()
                    UIBezierPath(rect: CGRect(x: 60, y: 420, width: 300, height: 24)).fill()
                    let text = "Page \(number)" as NSString
                    text.draw(at: CGPoint(x: 120, y: 60), withAttributes: [
                        .font: UIFont.systemFont(ofSize: 54, weight: .heavy),
                        .foregroundColor: UIColor.black
                    ])
                }
            }
            PDFReadingPosition.save(0, for: "debug-sample.pdf")
            return url
        } catch {
            return nil
        }
#else
        return nil
#endif
    }

    /// `-PyllsScreenshotFlip YES`: after 8 s, slow animations way down and turn the page.
    @MainActor
    static func scheduleScreenshotFlip(_ controller: PDFReaderController) {
        guard UserDefaults.standard.bool(forKey: "PyllsScreenshotFlip") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
#if os(iOS)
            for scene in UIApplication.shared.connectedScenes {
                (scene as? UIWindowScene)?.windows.forEach { $0.layer.speed = 0.06 }
            }
#endif
            controller.next()
        }
    }
}
#endif

/// Grown-up flow: pick a .pdf, check the cover made from page 1, edit the title, save.
struct AddPDFBookView: View {
    let onSave: (KidBook, Data?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var fileName: String?
    @State private var title = ""
    @State private var coverData: Data?
    @State private var message: String?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        importing = true
                    } label: {
                        Label(fileName == nil ? "Choose a PDF" : "Choose a Different PDF", systemImage: "doc.richtext")
                    }
                    Text("The PDF is copied into Pylls, so it opens in Pylls’ own reader, even with Guided Access or Kid Lock on.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("PDF file")
                }

                if fileName != nil {
                    Section("Book") {
                        TextField("Title", text: $title)
                        HStack(alignment: .top, spacing: 14) {
                            if let coverData, let image = PlatformImage(data: coverData) {
                                Image(platformImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .shadow(radius: 2)
                            }
                            Text("Cover made from the first page.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add PDF Book")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(fileName == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType.pdf]) { result in
                handleImport(result)
            }
            .alert("Couldn’t add this PDF", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("OK", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 440)
#endif
        .onDisappear {
            // Picked but never saved: don't leave the copy behind.
            if !saved, let fileName { PDFBookStore.delete(named: fileName) }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            guard let newFile = PDFBookStore.importFile(at: url) else {
                message = "That file couldn’t be opened as a PDF. Try another file."
                return
            }
            if let old = fileName { PDFBookStore.delete(named: old) }
            fileName = newFile
            coverData = PDFBookStore.coverData(forFile: newFile)
            if title.isEmpty {
                title = url.deletingPathExtension().lastPathComponent
            }
        case .failure:
            message = "The file couldn’t be read. Try again or pick another PDF."
        }
    }

    private func cancel() {
        dismiss()
    }

    private func save() {
        guard let fileName else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let book = KidBook(title: trimmed, urlString: "", colorIndex: LauncherPalette.royalBlue,
                           localFileName: fileName)
        guard onSave(book, coverData) else {
            message = "The cover couldn’t be saved. Please try again."
            return
        }
        saved = true
        dismiss()
    }
}
