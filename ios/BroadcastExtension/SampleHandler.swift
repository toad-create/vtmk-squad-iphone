import LiveKit

/// Teljes képernyős megosztás: az iOS rendszer-szintű képernyőfelvétele (ReplayKit) ezen a kiegészítőn át
/// küldi a képet a fő alkalmazásnak, az pedig a LiveKit-hez.
class SampleHandler: LKSampleHandler {
    override var enableLogging: Bool { false }
}
