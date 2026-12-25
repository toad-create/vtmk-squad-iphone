import Foundation
import Network
import ReplayKit
import SwiftUI
import UIKit
import CoreMedia
import CoreVideo

/// A kiegészítő modul (BroadcastExtension) a készülék loopback hálózatán küldi ide a képernyőképeket.
final class ScreenReceiver {
    static let port: UInt16 = 49731
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onConnected: (() -> Void)?
    var onEnded: (() -> Void)?

    private let queue = DispatchQueue(label: "hu.vtmk.squad.screen.receive")
    private var listener: NWListener?
    private var connection: NWConnection?
    private var buffer = Data()
    private var greeted = false

    func start() throws {
        stop()
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: Self.port) else { return }
        let l = try NWListener(using: params, on: port)
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: queue)
        listener = l
    }

    func stop() {
        connection?.cancel(); connection = nil
        listener?.cancel(); listener = nil
        buffer = Data(); greeted = false
    }

    private func accept(_ c: NWConnection) {
        connection?.cancel()
        connection = c; buffer = Data(); greeted = false
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self = self, let c = c, self.connection === c else { return }
            if case .failed = state { self.ended() }
            if case .cancelled = state { }
        }
        c.start(queue: queue)
        receive(c)
    }

    private func ended() {
        let had = greeted
        connection?.cancel(); connection = nil; greeted = false
        if had { DispatchQueue.main.async { self.onEnded?() } }
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self, weak c] data, _, complete, error in
            guard let self = self, let c = c, self.connection === c else { return }
            if let data = data { self.buffer.append(data); self.parse() }
            if complete || error != nil { self.ended(); return }
            self.receive(c)
        }
    }

        private func parse() {
        if !greeted {
            guard buffer.count >= 8 else { return }
            guard String(data: buffer.prefix(8), encoding: .utf8) == "VTMKSCR1" else { connection?.cancel(); connection = nil; return }
            buffer = buffer.subdata(in: (buffer.startIndex + 8)..<buffer.endIndex)
            greeted = true
            DispatchQueue.main.async { self.onConnected?() }
        }
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0, length <= 1_500_000 else { connection?.cancel(); connection = nil; return }
            guard buffer.count >= 4 + length else { return }
            let start = buffer.startIndex
            let jpeg = buffer.subdata(in: (start + 4)..<(start + 4 + length))
            buffer = buffer.subdata(in: (start + 4 + length)..<buffer.endIndex)
            if let pixels = Self.pixelBuffer(fromJPEG: jpeg) { DispatchQueue.main.async { self.onFrame?(pixels) } }
        }
    }

    static func pixelBuffer(fromJPEG data: Data) -> CVPixelBuffer? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let w = image.width, h = image.height
        var out: CVPixelBuffer?
        let attrs: [CFString: Any] = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true,
                                       kCVPixelBufferIOSurfacePropertiesKey: [:]]
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &out) == kCVReturnSuccess, let pb = out else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pb
    }

    static func sampleBuffer(from pixels: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels, formatDescriptionOut: &format) == noErr,
              let format = format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid,
            presentationTimeStamp: CMTime(value: Int64(DispatchTime.now().uptimeNanoseconds), timescale: 1_000_000_000), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels, formatDescription: format,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr else { return nil }
        return sample
    }
}

/// Az iOS rendszer "Képernyő közvetítése" választója. A telepítő átnevezheti az azonosítókat, ezért a kiegészítő
/// azonosítóját futásidőben, a csomagból olvassuk ki.
struct BroadcastPicker: UIViewRepresentable {
    static func uploadExtensionID() -> String? {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return nil }
        for url in items where url.pathExtension == "appex" {
            guard let b = Bundle(url: url),
                  let ext = b.infoDictionary?["NSExtension"] as? [String: Any],
                  ext["NSExtensionPointIdentifier"] as? String == "com.apple.broadcast-services-upload" else { continue }
            return b.bundleIdentifier
        }
        return nil
    }

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 160, height: 160))
        v.preferredExtension = Self.uploadExtensionID()
        v.showsMicrophoneButton = false
        for sub in v.subviews { if let b = sub as? UIButton { b.imageView?.tintColor = .white; b.transform = CGAffineTransform(scaleX: 3, y: 3) } }
        return v
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

struct ScreenPickerSheet: View {
    var close: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            Text("Teljes képernyő megosztása").font(.headline)
            Text("Koppints az alábbi gombra, válaszd a „VTMK SQUAD” közvetítőt, majd a „Közvetítés elindítása” gombot. Utána bármelyik másik appot megnyithatod.")
                .multilineTextAlignment(.center).font(.footnote)
            BroadcastPicker().frame(width: 160, height: 160)
            Button("Mégse") { close() }
        }.padding(24)
    }
}
