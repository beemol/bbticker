//
//  AnalyticsEvent.swift
//  bbticker
//
//  App-specific analytics events. Domain-level events (e.g. `APIEvent`)
//  live in LLDomain so they can be emitted from any module.
//

import Foundation
import LLDomain

enum AnalyticsEvent: AnalyticsEventProtocol {
    case appLaunch
    case appLaunchTime(duration: TimeInterval)
    case connectionAttempt
    case connectionSuccess
    case disconnection(error: String)
    case settingsOpened
    case credentialsSaved
    case credentialsDeleted
    case keychainError(operation: String, status: OSStatus)
    case widgetConfiguration(enabled: Bool, refreshInterval: Double)
    case unexpectedError(context: String, description: String)
    case settingsChange(key: String, newValue: String)
    case other(msg: String)
    
    var name: String {
        switch self {
        case .appLaunch:
            return "app_launch"
        case .appLaunchTime:
            return "app_launch_time"
        case .connectionAttempt:
            return "connection_attempt"
        case .connectionSuccess:
            return "connection_success"
        case .disconnection:
            return "disconnection"
        case .settingsOpened:
            return "settings_opened"
        case .credentialsSaved:
            return "credentials_saved"
        case .credentialsDeleted:
            return "credentials_deleted"
        case .keychainError:
            return "keychain_error"
        case .widgetConfiguration:
            return "widget_configured"
        case .unexpectedError:
            return "unexpected_error"
        case .settingsChange:
            return "settings_change"
        case .other:
            return "other"
        }
    }
    
    var parameters: [String: Any]? {
        switch self {
        case .appLaunch, .connectionAttempt, .connectionSuccess, .settingsOpened, .credentialsSaved, .credentialsDeleted, .settingsChange:
            return nil
            
        case .disconnection(let error):
            return ["error": error]
            
        case .appLaunchTime(let duration):
            return ["duration": duration]
            
        case .keychainError(let operation, let status):
            return [
                "operation": operation,
                "status": Int(status)
            ]
            
        case .widgetConfiguration(let enabled, let refreshInterval):
            return [
                "enabled": enabled,
                "refresh_interval": refreshInterval
            ]
            
        case .unexpectedError(let context, let description):
            return [
                "context": context,
                "description": description
            ]
        case .other(let msg):
            return ["message": msg]
        }
    }
}
