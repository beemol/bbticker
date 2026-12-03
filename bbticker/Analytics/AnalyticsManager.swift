import Foundation
import FirebaseAnalytics
import FirebaseCrashlytics
import LLDomain

// MARK: - Simple Firebase Analytics Manager
public actor AnalyticsManager: AnalyticsManagerProtocol {
    private let defaults = UserDefaults.standard
    private let enabledKey = "analytics_enabled"

    // In-memory source of truth for quick reads
    private var _enabled: Bool
    
    static let shared = AnalyticsManager()

    private init() {
        let persisted = defaults.object(forKey: enabledKey) as? Bool ?? false
        _enabled = persisted
        
        if FirebaseBootstrap.isConfigured {
            // Keep Analytics and Crashlytics aligned (init previously only toggled Crashlytics).
            Analytics.setAnalyticsCollectionEnabled(persisted)
            Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(persisted)
        } else {
            // force-disable when firebase is not configured
            _enabled = false
        }
    }

    public var isEnabled: Bool {
        get {
            _enabled
        }
        set {
            _enabled = newValue
            defaults.set(newValue, forKey: enabledKey)
            
            if FirebaseBootstrap.isConfigured {
                Analytics.setAnalyticsCollectionEnabled(newValue)
                Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(newValue)
            }
        }
    }
    
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
    }

    public func track(_ event: any AnalyticsEventProtocol) {
        guard FirebaseBootstrap.isConfigured, _enabled else { return }
        Analytics.logEvent(event.name, parameters: event.parameters)
    }

    /// App-specific overload that keeps `.widgetConfiguration(...)` call style.
    func track(_ event: AnalyticsEvent) {
        track(event as any AnalyticsEventProtocol)
    }
}
