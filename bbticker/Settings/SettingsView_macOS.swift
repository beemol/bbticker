import SwiftUI
import Combine

//#if os(macOS)
struct SettingsView_macOS: View {
    @ObservedObject var viewModel: SettingsViewModel
    
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(VaultStatusStore.self) private var vaultStatus
    @Environment(NetworkStore.self) private var networkMonitor
    @State private var isAPIKeyCreationExpanded = false
    @State private var isImportantNotesExpanded = false
    @State private var apiKeySteps: [String] = []
    @State private var apiKeyNotes: String? = nil
    @State private var isShowingExchangeInfoPopover = false
    
    private var cancellables = Set<AnyCancellable>()
    
    init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
    }
    
    var body: some View {
        //let _ = Self._printChanges()
        
        return VStack(spacing: 0) {
            // Header
            HStack {
                Text("Settings")
                    .font(.title2)
                    .bold()
                Spacer()
                Button("Done") {
                    dismissWindow(id: "settings")
                }
            }
            .padding()
            #if os(macOS)
            .background(Color(.controlBackgroundColor))
            #endif
            
            // Content
            Form {
                ExchangeSection(settingsService: viewModel.settingsService)
                ApiCredentialsSection (
                    settingsService: viewModel.settingsService,
                    credentialManager: viewModel.credentialManager,
                    vault: viewModel.vault
                )
                VaultStatusSection(
                    status: vaultStatus.status,
                    isOnline: networkMonitor.state.isInternetReachable,
                    vault: viewModel.vault,
                    accounts: viewModel.vaultAccounts
                ) {
                    Task { await viewModel.vault?.syncNow() }
                }
                apiKeyCreationSection
                ProSectionView(viewModel: viewModel)
                analyticsSection
                securitySection
                //importantNotesSection
                contactSection
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 500, minHeight: 600)
        .onAppear {
            Task { await AnalyticsManager.shared.track(.settingsOpened) }
            Task { await viewModel.performInitialLoad() }
            if let steps = viewModel.loadAPIKeySteps() {
                apiKeySteps = steps.steps
                apiKeyNotes = steps.notes
            }
        }
        .onChange(of: viewModel.purchaseState) { _, state in
            // in case of failing operation we need to manually dump left overs of the NSRemoteView
            // which mac os could possibly left behind and block all the mouse clicks
            if case .failed = state {
                purgeGhostViews()
            }
        }
    }
    
    // MARK: - View Components

    private var apiDetailsView: some View {
        Image(systemName: "info.circle")
        .foregroundColor(.secondary)
        .onHover { hovering in
            isShowingExchangeInfoPopover = hovering
        }
        .popover(isPresented: $isShowingExchangeInfoPopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("API details for \(viewModel.exchange.displayName.capitalized)")
                    .font(.headline)
                Divider()
                Text("Base URL")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(viewModel.exchangeBaseURLString)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .textSelection(.enabled)
                Text("Endpoint")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.top, 6)
                Text(viewModel.walletEndpointString)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding()
            .frame(maxWidth: 420, alignment: .leading)
        }
    }

    private var apiKeyCreationSection: some View {
        Section {
            DisclosureGroup(
                isExpanded: $isAPIKeyCreationExpanded,
                content: {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Follow these steps to create your API key:")
                            .font(.callout)
                            .fontWeight(.medium)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(apiKeySteps.indices, id: \.self) { idx in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(idx + 1).")
                                        .fontWeight(.medium)
                                    Text(apiKeySteps[idx])
                                }
                            }
                        }
                        .font(.callout)
                        if let notes = apiKeyNotes {
                            Text(notes)
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundColor(.orange)
                                .padding(.top, 8)
                        }
                    }
                    .padding(.top, 8)
                },
                label: {
                    HStack {
                        Image(systemName: "questionmark.circle")
                            .foregroundColor(.accentColor)
                        Text("How to create an API key")
                            .fontWeight(.medium)
                        Spacer()
                    }
                }
            )
        }
    }
    
    private var analyticsSection: some View {
        Section("Privacy & Analytics") {
            Toggle(isOn: viewModel.analyticsEnabledBinding) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Anonymous usage data", systemImage: "chart.bar")
                        .font(.callout)
                        .fontWeight(.medium)
                    Text("Help improve BBTicker by sharing anonymous app usage data. No personal or exchange information is ever collected. You can turn this off at any time.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .toggleStyle(.switch)
            
            if let privacyURL = URL(string: "https://beemol.github.io/bbticker-releases/privacy.html") {
                Link("Privacy Policy", destination: privacyURL)
            }
        }
    }
    
    private var securitySection: some View {
        Section("Security & Disclaimer") {
            VStack(alignment: .leading, spacing: 12) {
                Label("Read-only access", systemImage: "eye")
                    .font(.callout)
                    .fontWeight(.medium)
                Text("BBTicker uses read-only API keys. It can never place trades or withdraw funds. Create keys with read-only permissions only.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Label("Secure storage", systemImage: "lock")
                    .font(.callout)
                    .fontWeight(.medium)
                Text("Your API keys are stored encrypted in the macOS Keychain and are sent only to your exchange over HTTPS.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Label("Not financial advice", systemImage: "exclamationmark.shield")
                    .font(.callout)
                    .fontWeight(.medium)
                Text("BBTicker is a monitoring tool and does not provide financial advice. Trading cryptocurrencies involves risk.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var contactSection: some View {
        Section("Contact Support") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if let contactURL = URL(string: "https://beemol.github.io/bbticker-releases/contact.html"),
                       let issuesURL = URL(string: "https://github.com/beemol/bbticker-releases/issues") {
                        Link("Contact", destination: contactURL)
                        Text("or")
                        Link("Go to GitHub Issues", destination: issuesURL)
                    } else {
                        Text("fedorov.oleg@gmail.com")
                    }
                }
            }
            .font(.callout)
        }
    }

    @MainActor
    private func purgeGhostViews() {
        #if os(macOS)
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0.title == "Settings" }) else { return }

            // Clear any stuck sheet tracking object
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
            }

            // Recursively remove any remote view bridge components
            @MainActor func removeRemoteViews(from view: NSView) {
                for subview in view.subviews {
                    let className = String(describing: type(of: subview))
                    if className.contains("RemoteView") || className.contains("ViewBridge") {
                        subview.removeFromSuperview()
                    } else {
                        removeRemoteViews(from: subview)
                    }
                }
            }

            if let contentView = window.contentView {
                removeRemoteViews(from: contentView)
            }
        }
        #endif
    }
}

struct SettingsView_macOS_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView_macOS(viewModel: Mocks.MockSettingsViewModel())
            .frame(width: 500, height: 600)
    }
}

//#endif // os(macOS)
