import ReplayKit
import Network
import CoreImage
import ImageIO

/// Teljes képernyős megosztás: a ReplayKit képkockákat JPEG-ként küldi a fő alkalmazásnak a készülék saját
/// (loopback) hálózatán, így nincs szükség app group jogosultságra, és oldalról telepítve is működik.
final class SampleHandler: RPBroadcastSampleHandler {
    static let port: UInt16 = 49731
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "hu.vtmk.squad.screen.upload")
    private let lock = NSLock()
    private var busy = false
    private var ready = false
    private var finished = false
    private var lastFrame: TimeInterval = 0
    private let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let port = NWEndpoint.Port(rawValue: Self.port) else { return }
        let c = NWConnection(host: "127.0.0.1", port: port, using: .tcp)
        connection = c
        c.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                c.send(content: Data("VTMKSCR1".utf8), completion: .contentProcessed { error in
                    if let error = error { self.fail(error); return }
                    self.lock.lock(); self.ready = true; self.lock.unlock()
                    // A fő alkalmazás a kapcsolat lezárásával jelzi a leállítást.
                    c.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, complete, error in
                        if complete || error != nil { self.fail(self.stopError()) }
                    }
                })
            case .failed:
                self.fail(NSError(domain: "VTMK.Broadcast", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Nyisd meg a VTMK SQUAD alkalmazást, indítsd el benne a megosztást, majd próbáld újra."]))
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self = self else { return }
            self.lock.lock(); let ok = self.ready || self.finished; self.lock.unlock()
            if !ok { self.fail(NSError(domain: "VTMK.Broadcast", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "A VTMK SQUAD alkalmazás nem válaszolt. Nyisd meg, és előbb a 🖥 gombbal indítsd a megosztást."])) }
        }
    }

    private func stopError() -> NSError {
        NSError(domain: "VTMK.Broadcast", code: NSUserCancelledError, userInfo: [NSLocalizedDescriptionKey: "A megosztás leállt."])
    }

    private func fail(_ error: Error) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true; ready = false; lock.unlock()
        finishBroadcastWithError(error)
    }

    override func broadcastFinished() {
        lock.lock(); ready = false; finished = true; lock.unlock()
        connection?.cancel(); connection = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard ready, !busy, now - lastFrame >= 0.1 else { lock.unlock(); return }
        busy = true; lastFrame = now; lock.unlock()
        autoreleasepool {
            let source = CIImage(cvPixelBuffer: buffer)
            let scale = min(1, 960 / max(source.extent.width, source.extent.height))
            let image = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cg = context.createCGImage(image, from: image.extent) else { release(); return }
            let bytes = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(bytes as CFMutableData, "public.jpeg" as CFString, 1, nil) else { release(); return }
            var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.8]
            if let o = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) {
                props[kCGImagePropertyOrientation] = o
            }
            CGImageDestinationAddImage(dest, cg, props as CFDictionary)
            guard CGImageDestinationFinalize(dest), bytes.length <= 900_000 else { release(); return }
            var length = UInt32(bytes.length).bigEndian
            var payload = Data(bytes: &length, count: 4)
            payload.append(bytes as Data)
            connection?.send(content: payload, completion: .contentProcessed { [weak self] error in
                self?.release()
                if let error = error { self?.fail(error) }
            })
        }
    }

    private func release() { lock.lock(); busy = false; lock.unlock() }
}
