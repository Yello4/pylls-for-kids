import SwiftUI
import PDFKit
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
}

/// Holds the PDFView so the big page buttons can turn pages.
@MainActor
final class PDFReaderController: ObservableObject {
    weak var view: PDFView?

    func next() { view?.goToNextPage(nil) }
    func previous() { view?.goToPreviousPage(nil) }
}

#if os(iOS)
struct PDFKitView: UIViewRepresentable {
    let url: URL
    let controller: PDFReaderController

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.usePageViewController(true, withViewOptions: nil)
        view.backgroundColor = UIColor(PyllsTheme.cream)
        controller.view = view
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) { }
}
#else
struct PDFKitView: NSViewRepresentable {
    let url: URL
    let controller: PDFReaderController

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.backgroundColor = NSColor(PyllsTheme.cream)
        controller.view = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) { }
}
#endif

/// Full-screen reader that stays inside Pylls (works under Guided Access and Kid Lock).
struct PDFReaderView: View {
    let destination: PDFDestination
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = PDFReaderController()

    var body: some View {
        ZStack {
            PyllsTheme.cream.ignoresSafeArea()
            PDFKitView(url: destination.url, controller: controller)
                .ignoresSafeArea(edges: .bottom)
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
            .accessibilityLabel("Close book")
        }
        .overlay(alignment: .bottom) {
            HStack {
                pageButton("chevron.left", label: "Previous page") { controller.previous() }
                Spacer()
                pageButton("chevron.right", label: "Next page") { controller.next() }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
#if os(macOS)
        .frame(minWidth: 820, minHeight: 680)
#endif
    }

    private func pageButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(PyllsTheme.band)
                .frame(width: 64, height: 64)
                .background(Color.white.opacity(0.95), in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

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
