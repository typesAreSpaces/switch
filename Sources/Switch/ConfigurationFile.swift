import Darwin
import Foundation

/// The file is shared by Switch builds. UserDefaults supplies fast reads for the
/// event tap and background window enumeration.
final class ConfigurationFile {
    static let shared = ConfigurationFile(
        url: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/switch/preferences.plist"),
        defaults: .standard
    )

    private let url: URL
    private let defaults: UserDefaults

    init(url: URL, defaults: UserDefaults) {
        self.url = url
        self.defaults = defaults
    }

    private var legacySettings: [String: Any] {
        defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("switch.") }
    }

    func load() {
        let previous = legacySettings
        do {
            let saved = try updateFile { _ in }
            for key in previous.keys where saved[key] == nil {
                defaults.removeObject(forKey: key)
            }
            for (key, value) in saved where key.hasPrefix("switch.") {
                defaults.set(value, forKey: key)
            }
        } catch {
            NSLog("Could not load Switch configuration at %@: %@", url.path, error.localizedDescription)
        }
    }

    func set(_ value: Any?, forKey key: String) {
        update([key], to: value)
    }

    func remove(_ keys: [String]) {
        update(keys, to: nil)
    }

    private func update(_ keys: [String], to value: Any?) {
        do {
            _ = try updateFile { settings in
                for key in keys { settings[key] = value }
            }
        } catch {
            NSLog("Could not save Switch configuration at %@: %@", url.path, error.localizedDescription)
        }
        for key in keys { defaults.set(value, forKey: key) }
    }

    private func updateFile(_ edit: (inout [String: Any]) -> Void) throws -> [String: Any] {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Lock the directory because atomic writes replace the plist inode.
        let descriptor = open(directory.path, O_RDONLY)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        let existing: [String: Any]?
        do {
            let data = try Data(contentsOf: url)
            guard let dictionary = try PropertyListSerialization.propertyList(from: data, format: nil)
                    as? [String: Any] else { throw CocoaError(.propertyListReadCorrupt) }
            existing = dictionary
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            existing = nil
        }
        var settings = existing ?? legacySettings
        edit(&settings)
        if let existing, NSDictionary(dictionary: settings).isEqual(to: existing) { return settings }
        let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
        return settings
    }
}
