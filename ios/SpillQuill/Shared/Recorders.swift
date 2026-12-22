import AVFoundation
import WebKit

struct RecorderProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Something that writes the microphone to a file.
@MainActor
protocol AudioRecorder: AnyObject {
    /// Loudness from 0 to 1.
    var level: Double { get }
    var seconds: Double { get }
    /// iOS keeps the recording open but lets no sound through, for example while another app has the microphone.
    var isSilenced: Bool { get }
    /// Recording ended without `stop()`, with the reason.
    var onInterruption: ((String) -> Void)? { get set }
    /// Throws when the microphone cannot be used. The file's extension decides about its format.
    func start(writingTo url: URL) async throws
    /// Turns the microphone off and closes the file. Returns the length in seconds.
    func stop() async throws -> Double
    /// Called ten times a second while recording.
    func beat()
}

/// Writes what a recorder hears, and measures it.
@MainActor
final class RecordingSink {
    let file: RecordingFile
    private(set) var level = 0.0
    private(set) var seconds = 0.0
    var onFailure: (() -> Void)?

    init(_ url: URL) throws { file = try RecordingFile(url) }

    /// Mono samples, as 32-bit floats in the file's input format.
    func write(_ data: Data) {
        let count = data.count / MemoryLayout<Float>.size
        guard count > 0, let audio = AVAudioPCMBuffer(pcmFormat: file.inputFormat, frameCapacity: AVAudioFrameCount(count)),
              let target = audio.floatChannelData?[0] else { return }
        _ = data.copyBytes(to: UnsafeMutableBufferPointer(start: target, count: count))
        audio.frameLength = AVAudioFrameCount(count)
        let power = (0..<count).reduce(Float(0)) { $0 + target[$1] * target[$1] } / Float(count)
        level = min(max((Double(10 * log10(max(power, 1e-16))) + 50) / 35, 0), 1)
        do {
            try file.write(audio)
        } catch {
            onFailure?()
            return
        }
        seconds += Double(count) / file.inputFormat.sampleRate
    }
}

/// Records with the microphone directly. The app uses it, and so does the keyboard in the simulator, where web
/// pages only hear silence. It says nothing about whether a keyboard can record on a device.
@MainActor
final class NativeRecorder: AudioRecorder {
    var level: Double { sink?.level ?? 0 }
    var seconds: Double { sink?.seconds ?? 0 }
    let isSilenced = false
    var onInterruption: ((String) -> Void)?
    private var engine: AVAudioEngine?
    private var sink: RecordingSink?
    private var observer: (any NSObjectProtocol)?

    func start(writingTo url: URL) async throws {
        let sink = try RecordingSink(url)
        sink.onFailure = { [weak self] in self?.onInterruption?("the recording could not be saved") }
        self.sink = sink
        let format = sink.file.inputFormat
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, options: .mixWithOthers)
        try session.setActive(true)
        let engine = AVAudioEngine()
        let input = engine.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, input.channelCount > 0, let converter = AVAudioConverter(from: input, to: format)
        else { throw RecorderProblem("No microphone is available.") }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: input) { @Sendable buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / input.sampleRate) + 32
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
            converter.convert(to: output, error: nil) { _, status in
                defer { next = nil }
                status.pointee = next == nil ? .noDataNow : .haveData
                return next
            }
            guard output.frameLength > 0, let samples = output.floatChannelData?[0] else { return }
            let data = Data(bytes: samples, count: Int(output.frameLength) * MemoryLayout<Float>.size)
            DispatchQueue.main.async { MainActor.assumeIsolated { sink.write(data) } }
        }
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            if began { MainActor.assumeIsolated { self?.onInterruption?("a call or another app took the microphone") } }
        }
        do {
            try engine.start()
        } catch {
            _ = try? await stop()
            throw error
        }
        self.engine = engine
    }

    func stop() async throws -> Double {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let engine {
            self.engine = nil
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            // Lets the last audio arrive before the file is closed.
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let sink = sink
        self.sink = nil
        try sink?.file.close()
        return sink?.seconds ?? 0
    }

    func beat() {}
}

/// Records through a web page, because iOS gives keyboards no microphone of their own. The page is part of this
/// file and cannot load anything. It stops by itself when nobody calls `beat()` for three seconds.
@MainActor
final class WebRecorder: NSObject, AudioRecorder {
    /// The view has to be in a window while recording.
    let view: WKWebView
    var level: Double { sink?.level ?? 0 }
    var seconds: Double { sink?.seconds ?? 0 }
    private(set) var isSilenced = false
    var onInterruption: ((String) -> Void)?

    private static let host = "recorder.invalid"
    private var sink: RecordingSink?
    /// The last recording being closed. The next one waits for it, or the clean-up would close the new one.
    private var stopping: Task<Double, any Error>?
    private var loading: CheckedContinuation<Void, any Error>?
    private var isLoaded = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        super.init()
        view.alpha = 0.02
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.uiDelegate = self
        view.navigationDelegate = self
        configuration.userContentController.add(WeakHandler(self), name: "recorder")
    }

    func start(writingTo url: URL) async throws {
        while let stopping { _ = try? await stopping.value }
        try Task.checkCancellation()
        let sink = try RecordingSink(url)
        sink.onFailure = { [weak self] in self?.interrupt("the recording could not be saved") }
        self.sink = sink
        isSilenced = false
        do {
            try await load()
            // Cancelled while the page was loading: nobody would turn the microphone off again.
            try Task.checkCancellation()
            let problem = try await view.callAsyncJavaScript(
                "return await begin(false, rate)", arguments: ["rate": sink.file.inputFormat.sampleRate],
                contentWorld: .page
            )
            if let problem = problem as? String { throw RecorderProblem(problem) }
        } catch {
            // After a cancel, the recorder may already belong to the next recording.
            if self.sink === sink { _ = try? await stop() }
            throw error
        }
    }

    private func load() async throws {
        guard !isLoaded else { return }
        try await withCheckedThrowingContinuation { continuation in
            loading = continuation
            view.loadHTMLString(Self.page, baseURL: URL(string: "https://\(Self.host)/"))
        }
        isLoaded = true
    }

    func beat() { view.evaluateJavaScript("beat()") }

    func stop() async throws -> Double {
        if let stopping { return try await stopping.value }
        let task = Task {
            defer { stopping = nil }
            _ = try? await view.callAsyncJavaScript("await finish()", contentWorld: .page)
            let sink = sink
            self.sink = nil
            isSilenced = false
            try sink?.file.close()
            return sink?.seconds ?? 0
        }
        stopping = task
        return try await task.value
    }

    fileprivate func receive(_ body: [String: Any]) {
        switch body["type"] as? String {
        case "audio":
            guard let text = body["data"] as? String, let data = Data(base64Encoded: text) else { return }
            sink?.write(data)
        case "ended":
            interrupt(body["reason"] as? String ?? "unknown")
        case "silenced":
            isSilenced = sink != nil
        default: break
        }
    }

    private func interrupt(_ reason: String) {
        guard sink != nil else { return }
        onInterruption?(reason)
    }

    private static let page = """
    <!doctype html><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' blob:">
    <script>
    let context, stream, timer, lastBeat = 0, run = 0;
    const send = (message) => webkit.messageHandlers.recorder.postMessage(message);
    const beat = () => { lastBeat = performance.now(); };
    const worklet = `registerProcessor('tap', class extends AudioWorkletProcessor {
        constructor() {
            super();
            this.buffer = new Float32Array(2048);
            this.used = 0;
            this.port.onmessage = () => { this.flush(); this.port.postMessage(null); };
        }
        flush() { if (this.used) this.port.postMessage(this.buffer.slice(0, this.used)); this.used = 0; }
        process(inputs) {
            const input = inputs[0][0];
            if (input) for (const sample of input) {
                this.buffer[this.used++] = sample;
                if (this.used === this.buffer.length) this.flush();
            }
            return true;
        }
    })`;
    let tap;
    function release() {
        run++;
        clearInterval(timer);
        if (stream) for (const track of stream.getTracks()) { track.onended = null; track.stop(); }
        if (context) context.close();
        context = stream = tap = undefined;
    }
    function end(reason) { release(); send({ type: 'ended', reason }); }
    async function begin(tone, rate) {
        release();
        const mine = run;
        try {
            if (!tone) {
                const opened = await navigator.mediaDevices.getUserMedia({ audio: true });
                // Cancelled while iOS was still turning the microphone on.
                if (mine !== run) { opened.getTracks().forEach((track) => track.stop()); return 'Cancelled.'; }
                stream = opened;
                stream.getTracks()[0].onended = () => end('iOS turned the microphone off');
            }
            context = new AudioContext({ sampleRate: rate });
            if (context.sampleRate !== rate) throw new Error('Sample rate ' + context.sampleRate);
            const url = URL.createObjectURL(new Blob([worklet], { type: 'text/javascript' }));
            await context.audioWorklet.addModule(url);
            if (mine !== run) return 'Cancelled.';
            tap = new AudioWorkletNode(context, 'tap');
            tap.port.onmessage = ({ data }) => {
                if (data) send({ type: 'audio', data: btoa(String.fromCharCode(...new Uint8Array(data.buffer))) });
                else if (tap && tap.flushed) tap.flushed();
            };
            let source;
            if (tone) { source = new OscillatorNode(context, { frequency: 440 }); source.start(); }
            else source = context.createMediaStreamSource(stream);
            source.connect(tap);
            // Silent, but without it the audio does not flow.
            tap.connect(context.destination);
            await context.resume();
            beat();
            let quiet = 0;
            timer = setInterval(() => {
                if (performance.now() - lastBeat > 3000) return end('the keyboard stopped answering');
                const lost = context.state !== 'running' || (stream && stream.getTracks()[0].muted);
                quiet = lost ? quiet + 1 : 0;
                if (quiet === 3) send({ type: 'silenced' });
            }, 1000);
            return null;
        } catch (error) {
            if (mine === run) release();
            return error.name + ': ' + error.message;
        }
    }
    async function finish() {
        if (tap) await Promise.race([
            new Promise((done) => { tap.flushed = done; tap.port.postMessage(null); }),
            new Promise((done) => setTimeout(done, 300)),
        ]);
        release();
    }
    </script>
    """
}

extension WebRecorder: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading?.resume()
        loading = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        loading?.resume(throwing: error)
        loading = nil
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        loading?.resume(throwing: error)
        loading = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoaded = false
        loading?.resume(throwing: RecorderProblem("iOS ended the recorder page."))
        loading = nil
        interrupt("iOS ended the recorder page")
    }

    /// The app has asked the user before. iOS still refuses when they said no.
    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone && origin.host == Self.host ? .grant : .deny)
    }
}

/// The web view keeps its handlers alive, which would keep the recorder alive forever.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var recorder: WebRecorder?
    init(_ recorder: WebRecorder) { self.recorder = recorder }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { recorder?.receive(body) }
    }
}

