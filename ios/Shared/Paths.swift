import Foundation

/// Where tur keeps its files on an iPhone.
enum Paths {
    static let group = "group.app.tur"
    static let cloud = "iCloud.app.tur"

    /// The app group's folder; nil in a build that is not signed (a simulator build in CI).
    static var groupFolder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }

    /// tur's own folder: inside the app group, so the extensions reach it too, or in Application Support without one.
    static var home: URL {
        (groupFolder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
            .appendingPathComponent("tur", isDirectory: true)
    }

    /// The folder the Mac and the iPhone share in the user's iCloud Drive; nil when iCloud is off.
    /// The first call can take seconds: never call it on the main thread.
    static func shared() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: cloud)?
            .appendingPathComponent("Documents/sync", isDirectory: true)
    }
}
