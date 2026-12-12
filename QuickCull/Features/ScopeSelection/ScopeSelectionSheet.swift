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
                Section("媒体类型") {
                    Button {
                        selectedScope = .allPhotos
                        onSelect(photoLibraryService.fetchAllPhotos())
                        dismiss()
                    } label: {
                        Label("所有照片", systemImage: "photo.on.rectangle")
                    }

                    Button {
                        selectedScope = .allVideos
                        onSelect(photoLibraryService.fetchAllVideos())
                        dismiss()
                    } label: {
                        Label("所有视频", systemImage: "video")
                    }
                }

                if !photoLibraryService.albums.isEmpty {
                    Section("相册") {
                        ForEach(photoLibraryService.albums, id: \.localIdentifier) { album in
                            Button {
                                selectedScope = .album(album.localIdentifier)
                                onSelect(photoLibraryService.fetchAssets(in: album))
                                dismiss()
                            } label: {
                                Label(album.localizedTitle ?? "未命名相册", systemImage: "rectangle.stack")
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择清理范围")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .onAppear {
            photoLibraryService.fetchAlbums()
        }
    }
}
