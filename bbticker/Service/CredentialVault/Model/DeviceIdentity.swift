//
//  DeviceIdentity.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//

import Foundation

// not a secret, so UserDefaults is fine. It is lost on reinstall,
// which is acceptable — it’s only used for tie-breaking and diagnostics inside the encrypted payload, not for authentication.

/// Stable per-install identifier used only inside encrypted payload metadata.
enum DeviceIdentity {
    private static let key = "vault.device.id"

    static var current: String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: key) {
            return existing
        }
        let id = UUID().uuidString
        defaults.set(id, forKey: key)
        return id
    }
}
