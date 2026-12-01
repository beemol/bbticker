import SwiftUI
import Combine

struct ConnectionButton: View {
    let connectionStatus: ConnectionStatus
    let isNetworkConnected: Bool
    
    let onConnect: () async -> Void
    let onDisconnect: () -> Void
    
    @ObservedObject var disableCenter: DisableCenter
    
    let accountIdentifier: String
    let buttonStyle: ConnectionButtonStyle
    
    // MARK: - Constants
    private let horizontalPadding: CGFloat = 8
    private let verticalPadding: CGFloat = 8
    
    enum ConnectionButtonStyle {
        case prominent
        case plain
    }
    
    init(
        disableCenter: DisableCenter,
        accountIdentifier: String,
        style: ConnectionButtonStyle = .prominent,
        connectionStatus: ConnectionStatus = .disconnected,
        isNetworkConnected: Bool = false,
        onConnect: @escaping () async -> Void,
        onDisconnect: @escaping () -> Void
    ) {
        self.disableCenter = disableCenter
        self.accountIdentifier = accountIdentifier
        self.buttonStyle = style
        self.connectionStatus = connectionStatus
        self.isNetworkConnected = isNetworkConnected
        self.onConnect = onConnect
        self.onDisconnect = onDisconnect
    }
    
    var body: some View {
        switch connectionStatus {
        case .disconnected:
            Button(action: {
                // TODO: this should not be here
                // Check kill-switch first
                if disableCenter.isActive {
                    AppLog.client.warning("Connection blocked by kill-switch: \(disableCenter.message)")
                    return
                }
                
                Task {
                    await onConnect()
                }
            }) {
                Text("Connect")
                    .foregroundColor(buttonStyle == .prominent ? .white : .green)
                    .paddedIfProminent(buttonStyle == .prominent, h: self.horizontalPadding, v: self.verticalPadding)
                    .background(buttonStyle == .prominent ? Color.blue : Color.clear)
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .disabled(!isNetworkConnected || disableCenter.isActive)
            #if os(iOS)
            .controlSize(.large)
            #endif
            
        case .connected:
            Button(action: {
                onDisconnect()
            }) {
                Text("Disconnect")
                    .foregroundColor(buttonStyle == .prominent ? .white : .red)
                    .paddedIfProminent(buttonStyle == .prominent, h: self.horizontalPadding, v: self.verticalPadding)
                    .background(buttonStyle == .prominent ? Color.red : Color.clear)
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            #if os(iOS)
            .controlSize(.large)
            #endif
            
        case .connecting:
            Button(action: {}) {
                HStack(spacing: 4) {
//                    ProgressView()
//                        .scaleEffect(buttonStyle == .prominent ? 0.6 : 0.5)
                    Text("Connecting")
                        .font(.system(size: buttonStyle == .prominent ? 16 : 14))
                }
                .paddedIfProminent(buttonStyle == .prominent, h: self.horizontalPadding, v: self.verticalPadding)
                .background(buttonStyle == .prominent ? Color.gray : Color.clear)
                .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .disabled(true)
            #if os(iOS)
            .controlSize(.large)
            #endif
            
        }
    }
}

private extension View {
    func paddedIfProminent(_ prominent: Bool, h: CGFloat, v: CGFloat) -> some View {
        padding(prominent
                ? EdgeInsets(top: v, leading: h, bottom: v, trailing: h)
                : EdgeInsets())
    }
}

#if DEBUG

import LLCore
import LLDomain

struct ConnectionButton_Previews: PreviewProvider {
    class MockNetworkMonitorForPreviews: NetworkStoreProtocol {
        var statusStream: AsyncStream<Bool> = AsyncStream<Bool>.makeStream().stream
        
        var state: NetworkState = NetworkState()
    }
    
    class MockAPIServiceForPreviews: APIServiceProtocol {
        var registry: any ExchangeRegistryProtocol { Mocks.MockRegistry() }
        
        func fetchApiKeyInfo(for exchange: Exchange) async throws -> any ApiKeyInfo {
            ApiKeyInfoData(createdAt: Date())
        }
        
        func fetchWalletBalanceForCurrentExchange() async throws -> WalletData {
            return WalletData(totalEquity: 1000.00, walletBalance: 500.00)
        }
        
        func fetchWalletBalance(for exchange: Exchange) async throws -> WalletData {
            // Return mock data for previews
            return WalletData(totalEquity: 1000.00, walletBalance: 500.00)
        }
    }
    
    class MockSharedDataManagerForPreviews: SharedDataManagerProtocol {
        func setWidgetEnabled(_ enabled: Bool) {
            
        }
        
        func isWidgetEnabled() -> Bool {
            false
        }
        
        func setWidgetRefreshInterval(_ interval: Double) {
            
        }
        
        func getWidgetRefreshInterval() -> Double {
            1.0
        }
        
        func updateWidgetData(totalEquity: String, walletBalance: String, connectionStatus: String) {
            // Do nothing for previews
        }
    }
    
    actor MockCredentialManagerForPreviews: CredentialManagerProtocol {
        func saveCredentials(key: String, secret: String, passphrase: String, forAccount account: String) async -> CredentialsSaveResult {
            return .changed
        }
        
        func deleteCredentials(forAccount account: String) async -> OSStatus {
            return errSecSuccess
        }
        
        func getCredentials(forAccount account: String) async -> Credentials {
            return Credentials(apiKey: "preview-key", apiSecret: "preview-secret", passphrase: nil)
        }
        func invalidateCache(forAccount account: String) async {}
        func invalidateAll() async {}
    }
    
    class MockWalletRepository: WalletRepositoryProtocol, @unchecked Sendable {
        func getApiKeyInfo(for exchange: Exchange) async throws -> any ApiKeyInfo {
            ApiKeyInfoData(createdAt: Date())
        }
        
        func getWalletData(for exchange: Exchange) async throws -> WalletData {
            WalletData(totalEquity: 123.1, walletBalance: 32.1)
        }
    }
    
    class MockBybitClient: BBClient {
        init() {
            super.init(
                settingsService: Mocks.MockSettingsService(),
                networkMonitor: MockNetworkMonitorForPreviews(),
                //apiService: MockAPIServiceForPreviews(),
                sharedDataManager: MockSharedDataManagerForPreviews(),
                //credentialManager: MockCredentialManagerForPreviews()
                walletRepository: MockWalletRepository()
            )
            self.connectionStatus = .disconnected
        }
    }
    
    static var previews: some View {
        VStack(spacing: 20) {
            Text("Prominent Style")
            ConnectionButton(
                disableCenter: DisableCenter(),
                accountIdentifier: "preview",
                style: .prominent,
                onConnect: {},
                onDisconnect: {}
            )
            
            Text("Plain Style")
            ConnectionButton(
                disableCenter: DisableCenter(),
                accountIdentifier: "preview",
                style: .plain,
                onConnect: {},
                onDisconnect: {}
            )
        }
        .padding()
    }
}
#endif
