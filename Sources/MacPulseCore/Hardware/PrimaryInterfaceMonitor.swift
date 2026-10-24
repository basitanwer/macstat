import Foundation
import os
import SystemConfiguration

/// The BSD name of the interface carrying the default route (`en0`), or `nil` while offline.
public protocol PrimaryInterfaceSource: Sendable {
    var primaryInterface: String? { get }
}

/// Follows the primary interface through SystemConfiguration change notifications instead of polling.
public final class PrimaryInterfaceMonitor: PrimaryInterfaceSource, @unchecked Sendable {
    // `store` is only touched in init and deinit; the current name is guarded by `latest`.
    private static let ipv4Key = "State:/Network/Global/IPv4"
    private static let ipv6Key = "State:/Network/Global/IPv6"
    private let latest = OSAllocatedUnfairLock<String?>(initialState: nil)
    private var store: SCDynamicStore?

    public init() {
        var context = SCDynamicStoreContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil
        )
        let callback: SCDynamicStoreCallBack = { store, _, info in
            guard let info else { return }
            Unmanaged<PrimaryInterfaceMonitor>.fromOpaque(info).takeUnretainedValue().refresh(from: store)
        }
        guard let store = SCDynamicStoreCreate(nil, "MacPulse" as CFString, callback, &context) else { return }
        SCDynamicStoreSetNotificationKeys(store, [Self.ipv4Key, Self.ipv6Key] as CFArray, nil)
        SCDynamicStoreSetDispatchQueue(store, DispatchQueue(label: "MacPulse.PrimaryInterface", qos: .utility))
        self.store = store
        refresh(from: store)
    }

    deinit {
        if let store {
            SCDynamicStoreSetDispatchQueue(store, nil)
        }
    }

    public var primaryInterface: String? {
        latest.withLock { $0 }
    }

    /// IPv4's primary interface wins; IPv6's is used on an IPv6-only network.
    private func refresh(from store: SCDynamicStore) {
        let name = Self.primaryInterface(in: SCDynamicStoreCopyValue(store, Self.ipv4Key as CFString))
            ?? Self.primaryInterface(in: SCDynamicStoreCopyValue(store, Self.ipv6Key as CFString))
        latest.withLock { $0 = name }
    }

    private static func primaryInterface(in value: CFPropertyList?) -> String? {
        (value as? [String: Any])?["PrimaryInterface"] as? String
    }
}
