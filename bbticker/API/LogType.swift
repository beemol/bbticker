//
//  LogType.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/3/26.
//

enum LogType: String {
    case error, info, debug
}

enum LogCategory: String {
    case api, keychain, iap, background, siri, other
}

protocol LogsProtocol {
    func log(type: LogType, message: String, category: LogCategory)
}
