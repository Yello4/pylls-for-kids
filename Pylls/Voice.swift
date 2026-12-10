import SwiftUI
import AVFoundation
import Speech

// MARK: - Talk to Pyll (speech to text, on-device when the device supports it)

/// Listens to the child and turns speech into text for Ask Pyll.
/// Uses Apple's Speech framework; when on-device recognition is available it is required,
/// so audio never leaves the device. Nothing is saved.
@MainActor
final class PyllListener: ObservableObject {
    @Published var isListening = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    /// Called with what the child said when listening ends.
    var onFinish: ((String) -> Void)?

    func toggle() {
        if isListening { finish() } else { start() }
    }

    func start() {
        transcript = ""
        errorMessage = nil
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.errorMessage = "Ask a grown-up to turn on Speech Recognition for Pylls in Settings."
                    return
                }
                VoicePermissions.requestMicrophone { granted in
                    Task { @MainActor in
                        guard granted else {
                            self.errorMessage = "Ask a grown-up to turn on the microphone for Pylls in Settings."
                            return
                        }
                        self.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Pyll can’t listen right now. Try typing or tapping a question."
            return
        }
#if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
#endif
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            errorMessage = "Pylls couldn’t find a microphone."
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            errorMessage = "Pylls couldn’t start the microphone."
            return
        }
        isListening = true

        task = recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                if let text { self.transcript = text }
                if isFinal || failed { self.finish() }
            }
        }
        // Kids' questions are short: stop after 10 seconds.
        timeout?.cancel()
        timeout = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if !Task.isCancelled, self.isListening { self.finish() }
        }
    }

    /// Stops listening and hands over what was heard.
    func finish() {
        guard isListening else { return }
        stopAudio()
        let heard = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !heard.isEmpty { onFinish?(heard) }
    }

    /// Stops listening without sending anything.
    func cancel() {
        guard isListening else { return }
        stopAudio()
    }

    private func stopAudio() {
        timeout?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
#if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
#endif
    }
}

enum VoicePermissions {
    static func requestMicrophone(_ done: @escaping @Sendable (Bool) -> Void) {
#if os(iOS)
        AVAudioSession.sharedInstance().requestRecordPermission { done($0) }
#else
        AVCaptureDevice.requestAccess(for: .audio) { done($0) }
#endif
    }
}

// MARK: - Voice recordings (kept only on this device)

struct VoiceRecording: Identifiable, Hashable {
    let url: URL
    let date: Date
    var id: URL { url }
}

/// Records short voice clips (up to 60 seconds) into Application Support/Recordings.
@MainActor
final class VoiceRecorderStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var recordings: [VoiceRecording] = []
    @Published private(set) var isRecording = false
    @Published private(set) var playingURL: URL?
    @Published var errorMessage: String?
    @Published private(set) var elapsed: Int = 0

    static let maxSeconds = 60
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var ticker: Task<Void, Never>?

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override init() {
        super.init()
        reload()
    }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        recordings = urls.filter { $0.pathExtension == "m4a" }.map { url in
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            return VoiceRecording(url: url, date: date)
        }.sorted { $0.date > $1.date }
    }

    func toggleRecording() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        errorMessage = nil
        stopPlaying()
        VoicePermissions.requestMicrophone { granted in
            Task { @MainActor in
                guard granted else {
                    self.errorMessage = "Ask a grown-up to turn on the microphone for Pylls in Settings."
                    return
                }
                self.beginRecording()
            }
        }
    }

    private func beginRecording() {
#if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try? session.setActive(true)
#endif
        let name = "Recording-\(Int(Date().timeIntervalSince1970)).m4a"
        let url = Self.folder.appendingPathComponent(name)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            guard recorder.record(forDuration: TimeInterval(Self.maxSeconds)) else {
                errorMessage = "Pylls couldn’t start recording."
                return
            }
            self.recorder = recorder
            isRecording = true
            elapsed = 0
            ticker?.cancel()
            ticker = Task { @MainActor in
                while !Task.isCancelled, self.isRecording {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard self.isRecording else { break }
                    self.elapsed += 1
                    if self.elapsed >= Self.maxSeconds || !(self.recorder?.isRecording ?? false) {
                        self.stopRecording()
                    }
                }
            }
        } catch {
            errorMessage = "Pylls couldn’t start recording."
        }
    }

    func stopRecording() {
        ticker?.cancel()
        recorder?.stop()
        recorder = nil
        isRecording = false
        reload()
    }

    func togglePlay(_ recording: VoiceRecording) {
        if playingURL == recording.url { stopPlaying(); return }
        stopPlaying()
#if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
#endif
        do {
            let player = try AVAudioPlayer(contentsOf: recording.url)
            player.delegate = self
            player.play()
            self.player = player
            playingURL = recording.url
        } catch {
            errorMessage = "Pylls couldn’t play that recording."
        }
    }

    func stopPlaying() {
        player?.stop()
        player = nil
        playingURL = nil
    }

    func delete(_ recording: VoiceRecording) {
        if playingURL == recording.url { stopPlaying() }
        try? FileManager.default.removeItem(at: recording.url)
        reload()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.player = nil
            self.playingURL = nil
        }
    }
}

/// "My Voice": record yourself and play it back. Recordings stay on this device.
struct VoiceRecorderView: View {
    @StateObject private var store = VoiceRecorderStore()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(store.isRecording ? "Recording… \(store.elapsed)s" : "Tap the big button and say something!")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(PyllsTheme.ink)
                    .padding(.top, 20)

                Button {
                    store.toggleRecording()
                } label: {
                    ZStack {
                        Circle()
                            .fill(store.isRecording ? Color.red : PyllsTheme.band)
                            .frame(width: 130, height: 130)
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 5)
                        if store.isRecording {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white)
                                .frame(width: 44, height: 44)
                        } else {
                            Circle().fill(Color.white).frame(width: 52, height: 52)
                            Circle().fill(Color.red).frame(width: 40, height: 40)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.isRecording ? "Stop recording" : "Start recording")

                Text("Up to \(VoiceRecorderStore.maxSeconds) seconds. Recordings stay on this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let message = store.errorMessage {
                    Text(message)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                List {
                    if store.recordings.isEmpty {
                        Text("No recordings yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.recordings) { recording in
                        HStack(spacing: 12) {
                            Button {
                                store.togglePlay(recording)
                            } label: {
                                Image(systemName: store.playingURL == recording.url ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 34))
                                    .foregroundStyle(PyllsTheme.band)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(store.playingURL == recording.url ? "Stop" : "Play")
                            Text(recording.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                            Spacer()
                            Button(role: .destructive) {
                                store.delete(recording)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete recording")
                        }
                    }
                }
            }
            .navigationTitle("My Voice")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        store.stopRecording()
                        store.stopPlaying()
                        dismiss()
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 440, minHeight: 560)
#endif
    }
}
