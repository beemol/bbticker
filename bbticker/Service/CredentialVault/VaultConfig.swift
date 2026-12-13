import Foundation

enum VaultConfig {
    /// Vault backend address. Point this at the deployed Vapor service.
    //static let baseURL = URL(string: "http://127.0.0.1:8080")!
    static var baseURL: URL {
        guard let remoteConfString = RemoteConfigManager().getDomainAddress() else { return URL(string: "http://127.0.0.1:8080")! }
        return  URL(string: remoteConfString) ?? URL(string: "http://127.0.0.1:8080")!
    }
}
