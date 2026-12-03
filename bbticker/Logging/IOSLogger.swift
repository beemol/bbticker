//
//  AppLog.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 09/08/2026.
//

import Foundation
import os
import LLDomain

struct IOSLogger: LogsProtocol {
    private var subsystem = getBundleIdentifier()
    
    func log(type: LogType, message: String, category: LogCategory) {
        switch type {
        case .error:
            Logger(subsystem: getBundleIdentifier(), category: category.rawValue).error("\(message)")
        case .debug:
            Logger(subsystem: getBundleIdentifier(), category: category.rawValue).debug("\(message)")
        case .info:
            Logger(subsystem: getBundleIdentifier(), category: category.rawValue).info("\(message)")
        }
        
    }
}

@available(*, deprecated, renamed: "IOSLogger", message: "")
enum AppLog {
    private static let subsystem = getBundleIdentifier()

    static let api          = Logger(subsystem: subsystem, category: "API")
    static let client       = Logger(subsystem: subsystem, category: "Client")
    static let websocket    = Logger(subsystem: subsystem, category: "WebSocket")
    static let keychain     = Logger(subsystem: subsystem, category: "Keychain")
    static let settings     = Logger(subsystem: subsystem, category: "Settings")
    static let iap          = Logger(subsystem: subsystem, category: "IAP")
    static let remoteConfig = Logger(subsystem: subsystem, category: "RemoteConfig")
    static let donation     = Logger(subsystem: subsystem, category: "Donation")
    static let service      = Logger(subsystem: subsystem, category: "Service")
    static let background   = Logger(subsystem: subsystem, category: "Background")
    static let siri         = Logger(subsystem: subsystem, category: "Siri")
}
