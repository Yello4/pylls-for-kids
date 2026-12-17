import SwiftUI
#if os(iOS)
import AVFoundation
#endif

struct PairKidView: View {
    @EnvironmentObject private var store: PyllotStore
    @Binding var path: [PyllotRoute]
    @AppStorage(PyllotStore.parentNameKey) private var parentName = ""

    @State private var code = ""
    @State private var error: String?
    @State private var scanning = false
    @State private var working = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                PyllotLogo()
                    .frame(width: 72, height: 72)
                    .padding(.top, 6)
                PyllotOutlinedText("Pair a kid", size: 36)

                PyllotCard(title: "1. On the kid’s device", symbol: "ipad.and.iphone", color: PyllotTheme.band) {
                    Text("Open Pylls, tap the lock to go to Grown-ups, and scroll to Pyllot. You’ll see a QR code and a 6-digit code.")
                        .font(.subheadline)
                        .foregroundStyle(Color(white: 0.3))
                }

                PyllotCard(title: "2. Your name", symbol: "person.fill", color: PyllotTheme.purple) {
                    TextField("Shown in Pylls, e.g. Mom", text: $parentName)
                        .textFieldStyle(.roundedBorder)
                }

                PyllotCard(title: "3. Scan or type the code", symbol: "qrcode.viewfinder", color: PyllotTheme.green) {
#if os(iOS)
                    Button { scanning = true } label: {
                        Label("Scan QR code", systemImage: "camera.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle(color: PyllotTheme.green))
#endif
                    TextField("123 456", text: $code)
                        .font(PyllotTheme.heavy(30))
                        .multilineTextAlignment(.center)
                        .monospacedDigit()
                        .textFieldStyle(.roundedBorder)
                        .pyllotNumberPad()
                        .onChange(of: code) { value in
                            let digits = String(value.filter(\.isNumber).prefix(6))
                            if digits != value && !value.hasPrefix("playpod://") { code = digits }
                        }
                    Button {
                        pair(code)
                    } label: {
                        HStack(spacing: 10) {
                            if store.pairingInProgress {
                                ProgressView().tint(.white)
                            }
                            Text(store.pairingInProgress ? "Looking for Pylls…" : "Pair")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle())
                    .disabled(working || (code.filter(\.isNumber).count != 6 && PairingInvite.parse(code) == nil))
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(PyllotTheme.red)
                    }
                }

                Text("The QR code works anywhere. The 6-digit code works when this device and the kid’s device are on the same Wi-Fi with Grown-ups → Pyllot open. After pairing, Pyllot syncs on Wi-Fi or, away from home, through an end-to-end encrypted internet relay.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(PyllotTheme.cream.ignoresSafeArea())
        .navigationTitle("Pair")
        .pyllotInlineTitle()
#if os(iOS)
        .sheet(isPresented: $scanning) {
            QRScannerSheet { text in
                scanning = false
                pair(text)
            }
        }
#endif
    }

    private func pair(_ text: String) {
        guard !working else { return }
        working = true
        error = nil
        Task {
            do {
                let kid = try await store.pair(using: text)
                error = nil
                code = ""
                path = [.kid(kid.deviceID)]
            } catch let e {
                error = e.localizedDescription
            }
            working = false
        }
    }
}

#if os(iOS)
/// Camera QR scanner. Compiled only: the simulator has no camera.
struct QRScannerSheet: View {
    let onFound: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QRScannerView(onFound: onFound)
                .ignoresSafeArea()
                .navigationTitle("Scan the code in Pylls")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
    }
}

struct QRScannerView: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerController {
        let vc = QRScannerController()
        vc.onFound = onFound
        return vc
    }

    func updateUIViewController(_ vc: QRScannerController, context: Context) {}
}

final class QRScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onFound: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            let label = UILabel()
            label.text = "Camera isn’t available. Type the code instead."
            label.textColor = .white
            label.numberOfLines = 0
            label.textAlignment = .center
            label.frame = view.bounds.insetBy(dx: 24, dy: 24)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(label)
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !done,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let text = object.stringValue,
              PairingInvite.parse(text) != nil else { return }
        done = true
        onFound?(text)
    }
}
#endif
