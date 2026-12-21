import ReplayKit
import UIKit

/// Az iOS "Képernyő közvetítése" választó beállító lépése: azonnal jóváhagyja az indítást.
final class BroadcastSetupViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        DispatchQueue.main.async { [weak self] in
            let setupInfo: [String: NSCoding & NSObjectProtocol] = ["broadcastName": "VTMK SQUAD" as NSString]
            self?.extensionContext?.completeRequest(withBroadcast: URL(string: "https://vtmk.hu")!, setupInfo: setupInfo)
        }
    }
    func userDidCancelSetup() {
        extensionContext?.cancelRequest(withError: NSError(domain: "hu.vtmk.squad.broadcast", code: -1))
    }
}
