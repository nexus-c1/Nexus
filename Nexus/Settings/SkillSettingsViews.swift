import SwiftUI
import SwiftData

enum WorkshopSkillSortOrder: String, CaseIterable, Identifiable {
    case alphabeticalAscending
    case alphabeticalDescending

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .alphabeticalAscending:
            AppLocalization.string("A to Z", default: "A to Z")
        case .alphabeticalDescending:
            AppLocalization.string("Z to A", default: "Z to A")
        }
    }
}

enum SkillWorkshopInstallState {
    case notInstalled
    case installed
    case edited
    case updateAvailable

    var label: String {
        switch self {
        case .notInstalled:
            AppLocalization.string("Get", default: "Get")
        case .installed:
            AppLocalization.string("Installed", default: "Installed")
        case .edited:
            AppLocalization.string("Edited", default: "Edited")
        case .updateAvailable:
            AppLocalization.string("Update Available", default: "Update Available")
        }
    }
}

#if os(macOS)
struct SkillWorkshopWindowView: View {
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        NavigationStack {
            SkillWorkshopBrowserPage(baseURL: resolvedWorkshopBaseURL)
        }
    }

    private var resolvedWorkshopBaseURL: String {
        let settings = records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
        return WorkshopSkillService().normalizedBaseURL(settings?.workshopBaseURL ?? "")
    }
}
#endif
