import SwiftUI
import Photos

struct ScopeSelectionSheet: View {
    let photoLibraryService: PhotoLibraryService
    let onSelect: (PHFetchResult<PHAsset>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedScope: ScopeType = .allPhotos

    enum ScopeType: Hashable {
        case allPhotos
        case allVideos
        case album(String) // localIdentifier
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Media Type") {
                    Button {
                        selectedScope = .allPhotos
                        let result = photoLibraryService.fetchAllPhotos()
                        onSelect(result)
                        dismiss()
                    } label: {
                        Label("All Photos", systemImage: "photo.on.rectangle")
                    }

                    Button {
                        selectedScope = .allVideos
                        let result = photoLibraryService.fetchAllVideos()
                        onSelect(result)
                        dismiss()
                    } label: {
                        Label("All Videos", systemImage: "video")
                    }
                }

                if !photoLibraryService.albums.isEmpty {
                    Section("Albums") {
                        ForEach(photoLibraryService.albums, id: \.localIdentifier) { album in
                            Button {
                                let result = photoLibraryService.fetchAssets(in: album)
                                onSelect(result)
                                dismiss()
                            } label: {
                                Label(album.localizedTitle ?? "Untitled", systemImage: "rectangle.stack")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Select Scope")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear {
            photoLibraryService.fetchAlbums()
        }
    }
}
