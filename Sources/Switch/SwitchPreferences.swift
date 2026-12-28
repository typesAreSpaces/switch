import AppKit
import SwiftUI
import Combine

@MainActor
final class SwitchPreferences: ObservableObject {
    static let shared = SwitchPreferences()
    nonisolated static let defaultThumbnailHeight = 130.0
    nonisolated static let defaultAppIconSize = 32.0
    nonisolated static let defaultGridColumns = 4

    enum AccentChoice: String, CaseIterable, Identifiable {
        case system, rose, blue, mint, peach, lavender, monochrome
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: return "System"
            case .rose: return "Rose"
            case .blue: return "Blue"
            case .mint: return "Mint"
            case .peach: return "Peach"
            case .lavender: return "Lavender"
            case .monochrome: return "Mono"
            }
        }
        var color: Color {
            switch self {
            case .system: return Color.accentColor
            case .rose: return Color(red: 0.741, green: 0.514, blue: 0.467)
            case .blue: return Color(red: 0.40, green: 0.62, blue: 0.92)
            case .mint: return Color(red: 0.42, green: 0.80, blue: 0.69)
            case .peach: return Color(red: 0.98, green: 0.69, blue: 0.49)
            case .lavender: return Color(red: 0.66, green: 0.58, blue: 0.86)
            case .monochrome: return Color(white: 0.86)
            }
        }
    }

    @Published var accent: AccentChoice {
        didSet { ConfigurationFile.shared.set(accent.rawValue, forKey: accentKey) }
    }

    @Published var showCrossSpace: Bool {
        didSet { ConfigurationFile.shared.set(showCrossSpace, forKey: crossSpaceKey) }
    }

    @Published var currentDisplayOnly: Bool {
        didSet { ConfigurationFile.shared.set(currentDisplayOnly, forKey: SwitchPreferences.currentDisplayOnlyKey) }
    }

    @Published var stickyMode: Bool {
        didSet { ConfigurationFile.shared.set(stickyMode, forKey: SwitchPreferences.stickyModeKey) }
    }

    @Published var disableMouse: Bool {
        didSet { ConfigurationFile.shared.set(disableMouse, forKey: disableMouseKey) }
    }

    @Published var verticalList: Bool {
        didSet { ConfigurationFile.shared.set(verticalList, forKey: SwitchPreferences.verticalListKey) }
    }

    @Published var blacklist: Set<String> {
        didSet { ConfigurationFile.shared.set(Array(blacklist), forKey: SwitchPreferences.blacklistKey) }
    }

    @Published var mruMixSpaces: Bool {
        didSet { ConfigurationFile.shared.set(mruMixSpaces, forKey: mruMixSpacesKey) }
    }

    @Published var staticOrder: Bool {
        didSet { ConfigurationFile.shared.set(staticOrder, forKey: SwitchPreferences.staticOrderKey) }
    }

    @Published var appOrder: [String] {
        didSet { ConfigurationFile.shared.set(appOrder, forKey: SwitchPreferences.appOrderKey) }
    }

    @Published var includeWindowlessApps: Bool {
        didSet { ConfigurationFile.shared.set(includeWindowlessApps, forKey: SwitchPreferences.includeWindowlessKey) }
    }

    @Published var hideMenuBarIcon: Bool {
        didSet { ConfigurationFile.shared.set(hideMenuBarIcon, forKey: SwitchPreferences.hideMenuBarIconKey) }
    }

    @Published var showThumbnails: Bool {
        didSet { ConfigurationFile.shared.set(showThumbnails, forKey: SwitchPreferences.showThumbnailsKey) }
    }

    @Published var showStoplights: Bool {
        didSet { ConfigurationFile.shared.set(showStoplights, forKey: SwitchPreferences.showStoplightsKey) }
    }

    @Published var verticalShowStoplights: Bool {
        didSet { ConfigurationFile.shared.set(verticalShowStoplights, forKey: SwitchPreferences.verticalShowStoplightsKey) }
    }

    @Published var verticalShowPreview: Bool {
        didSet { ConfigurationFile.shared.set(verticalShowPreview, forKey: SwitchPreferences.verticalShowPreviewKey) }
    }

    @Published var verticalShowHeader: Bool {
        didSet { ConfigurationFile.shared.set(verticalShowHeader, forKey: SwitchPreferences.verticalShowHeaderKey) }
    }

    @Published var showHintStrip: Bool {
        didSet { ConfigurationFile.shared.set(showHintStrip, forKey: SwitchPreferences.showHintStripKey) }
    }

    @Published var typeToFilter: Bool {
        didSet { ConfigurationFile.shared.set(typeToFilter, forKey: SwitchPreferences.typeToFilterKey) }
    }

    @Published var thumbnailHeight: Double {
        didSet { ConfigurationFile.shared.set(thumbnailHeight, forKey: SwitchPreferences.thumbnailHeightKey) }
    }

    @Published var appIconSize: Double {
        didSet { ConfigurationFile.shared.set(appIconSize, forKey: SwitchPreferences.appIconSizeKey) }
    }

    @Published var gridColumns: Int {
        didSet { ConfigurationFile.shared.set(gridColumns, forKey: SwitchPreferences.gridColumnsKey) }
    }

    @Published var pinnedBundleIDs: Set<String> {
        didSet { ConfigurationFile.shared.set(Array(pinnedBundleIDs), forKey: SwitchPreferences.pinnedBundleIDsKey) }
    }

    private let accentKey = "switch.accent"
    private let crossSpaceKey = "switch.showCrossSpace"
    nonisolated static let stickyModeKey = "switch.stickyMode"
    nonisolated static let currentDisplayOnlyKey = "switch.currentDisplayOnly"
    private let disableMouseKey = "switch.disableMouse"
    nonisolated static let verticalListKey = "switch.verticalList"
    nonisolated static let blacklistKey = "switch.blacklist"
    private let mruMixSpacesKey = "switch.mruMixSpaces"
    nonisolated static let staticOrderKey = "switch.staticOrder"
    nonisolated static let appOrderKey = "switch.appOrder"
    nonisolated static let includeWindowlessKey = "switch.includeWindowlessApps"
    nonisolated static let hideMenuBarIconKey = "switch.hideMenuBarIcon"
    nonisolated static let showThumbnailsKey = "switch.showThumbnails"
    nonisolated static let showStoplightsKey = "switch.showStoplights"
    nonisolated static let verticalShowStoplightsKey = "switch.verticalShowStoplights"
    nonisolated static let verticalShowPreviewKey = "switch.verticalShowPreview"
    nonisolated static let verticalShowHeaderKey = "switch.verticalShowHeader"
    nonisolated static let showHintStripKey = "switch.showHintStrip"
    nonisolated static let typeToFilterKey = "switch.typeToFilter"
    nonisolated static let thumbnailHeightKey = "switch.thumbnailHeight"
    nonisolated static let appIconSizeKey = "switch.appIconSize"
    nonisolated static let gridColumnsKey = "switch.gridColumns"
    nonisolated static let pinnedBundleIDsKey = "switch.pinnedBundleIDs"

    private init() {
        accent = AccentChoice(rawValue: UserDefaults.standard.string(forKey: accentKey) ?? "") ?? .system
        showCrossSpace = (UserDefaults.standard.object(forKey: crossSpaceKey) as? Bool) ?? true
        currentDisplayOnly = UserDefaults.standard.bool(forKey: SwitchPreferences.currentDisplayOnlyKey)
        stickyMode = UserDefaults.standard.bool(forKey: SwitchPreferences.stickyModeKey)
        disableMouse = UserDefaults.standard.bool(forKey: "switch.disableMouse")
        verticalList = UserDefaults.standard.bool(forKey: SwitchPreferences.verticalListKey)
        blacklist = Set(UserDefaults.standard.stringArray(forKey: SwitchPreferences.blacklistKey) ?? [])
        mruMixSpaces = (UserDefaults.standard.object(forKey: "switch.mruMixSpaces") as? Bool) ?? true
        staticOrder = UserDefaults.standard.bool(forKey: SwitchPreferences.staticOrderKey)
        appOrder = UserDefaults.standard.stringArray(forKey: SwitchPreferences.appOrderKey) ?? []
        includeWindowlessApps = UserDefaults.standard.bool(forKey: SwitchPreferences.includeWindowlessKey)
        hideMenuBarIcon = UserDefaults.standard.bool(forKey: SwitchPreferences.hideMenuBarIconKey)
        showThumbnails = (UserDefaults.standard.object(forKey: SwitchPreferences.showThumbnailsKey) as? Bool) ?? true
        showStoplights = (UserDefaults.standard.object(forKey: SwitchPreferences.showStoplightsKey) as? Bool) ?? true
        verticalShowStoplights = (UserDefaults.standard.object(forKey: SwitchPreferences.verticalShowStoplightsKey) as? Bool) ?? true
        verticalShowPreview = (UserDefaults.standard.object(forKey: SwitchPreferences.verticalShowPreviewKey) as? Bool) ?? true
        verticalShowHeader = (UserDefaults.standard.object(forKey: SwitchPreferences.verticalShowHeaderKey) as? Bool) ?? true
        showHintStrip = (UserDefaults.standard.object(forKey: SwitchPreferences.showHintStripKey) as? Bool) ?? true
        typeToFilter = (UserDefaults.standard.object(forKey: SwitchPreferences.typeToFilterKey) as? Bool) ?? true
        thumbnailHeight = (UserDefaults.standard.object(forKey: SwitchPreferences.thumbnailHeightKey) as? Double) ?? Self.defaultThumbnailHeight
        appIconSize = (UserDefaults.standard.object(forKey: SwitchPreferences.appIconSizeKey) as? Double) ?? Self.defaultAppIconSize
        gridColumns = (UserDefaults.standard.object(forKey: SwitchPreferences.gridColumnsKey) as? Int) ?? Self.defaultGridColumns
        pinnedBundleIDs = Set(UserDefaults.standard.stringArray(forKey: SwitchPreferences.pinnedBundleIDsKey) ?? [])
    }
}
