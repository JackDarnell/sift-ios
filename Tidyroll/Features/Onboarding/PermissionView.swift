import Photos
import SwiftUI

/// Shown until the app has full access to the photo library.
struct PermissionView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "photo.stack")
        } description: {
            Text(message)
        } actions: {
            if library.status == .notDetermined {
                Button("Allow Photo Access") {
                    Task { await library.requestAccess() }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            } else {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            }
        }
    }

    private var title: String {
        switch library.status {
        case .notDetermined: "Tidy Your Camera Roll"
        case .limited: "Full Access Needed"
        default: "Photo Access Is Off"
        }
    }

    private var message: String {
        switch library.status {
        case .notDetermined:
            "Swipe right to keep, left to delete. Nothing is removed until you review and confirm, and nothing ever leaves your device."
        case .limited:
            "Tidyroll can only see the photos you selected. To sort months, find duplicates and browse places, choose Full Access in Settings."
        default:
            "Tidyroll needs access to your photo library to help you sort it. You can turn it on in Settings."
        }
    }
}
