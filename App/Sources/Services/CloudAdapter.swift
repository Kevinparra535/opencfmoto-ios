// SPDX-License-Identifier: AGPL-3.0-or-later
// The rider's iCloud for «Copia en iCloud» (docs/spec/rutas.md §13): Apple's small key-value box, one per app and per
// Apple Account. No server and no container; its identifier comes from the signing (App/Entitlements/full-icloud.entitlements).

import Foundation
import OpenCfMotoCore
import OpenCfMotoAppModel

@MainActor
final class CloudAdapter: CloudStoring {
    /// Info.plist `OCMCloudCopy`, written with the entitlement (Config/OpenCfMoto.xcconfig, OCM_ICLOUD): without it Apple's
    /// store accepts everything and keeps nothing.
    let isAvailable = (Bundle.main.object(forInfoDictionaryKey: "OCMCloudCopy") as? String) == "YES"
    var onChange: ((CloudStoreChange) -> Void)?
    private var observer: NSObjectProtocol?

    private var store: NSUbiquitousKeyValueStore { .default }

    func start() {
        guard isAvailable, observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                          object: store, queue: .main) { [weak self] note in
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated { self?.onChange?(reason == NSUbiquitousKeyValueStoreQuotaViolationChange ? .full : .arrived) }
        }
        if !store.synchronize() { Log.w("icloud", "iCloud did not answer: is the entitlement in the signature?") }
    }

    func keys() -> [String] { isAvailable ? Array(store.dictionaryRepresentation.keys) : [] }
    func data(forKey key: String) -> Data? { isAvailable ? store.data(forKey: key) : nil }

    func set(_ data: Data?, forKey key: String) {
        guard isAvailable else { return }
        if let data { store.set(data, forKey: key) } else { store.removeObject(forKey: key) }
        store.synchronize()
    }
}
