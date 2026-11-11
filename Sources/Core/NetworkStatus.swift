import Foundation
import Network

/// Whether the phone has a connection right now, and whether it is a metered one (mobile data).
@Observable
final class NetworkStatus {
    static let shared = NetworkStatus()

    private(set) var online = true
    private(set) var metered = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        #if DEBUG
        if CommandLine.arguments.contains("-nonet") { online = false }
        #endif
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                #if DEBUG
                if CommandLine.arguments.contains("-nonet") { self?.online = false; return }  // pretend there is no connection
                #endif
                self?.online = path.status == .satisfied
                self?.metered = Platform.hasMobileData && path.isExpensive
            }
        }
        monitor.start(queue: DispatchQueue(label: "space.asit.nativity.network", qos: .utility))
    }
}
