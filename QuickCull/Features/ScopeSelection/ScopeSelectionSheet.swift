import SwiftUI
import Photos

struct ScopeSelectionSheet: View {
    let photoLibraryService: PhotoLibraryService
    /// Video page: offer only videos, so the video player never receives a photo.
    var videoOnly = false
    /// Reports the chosen fetch result and its display name, then the sheet dismisses itself.
    let onSelect: (PHFetchResult<PHAsset>, String) -> Void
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
                    if !videoOnly {
                        Button {
                            selectedScope = .allPhotos
                            onSelect(photoLibraryService.fetchAllPhotos(), "所有照片")
                            dismiss()
                        } label: {
                            Label("所有照片", systemImage: "photo.on.rectangle")
                        }
                    }

                    Button {
                        selectedScope = .allVideos
                        onSelect(photoLibraryService.fetchAllVideos(), "所有视频")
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
                                let title = album.localizedTitle ?? "未命名相册"
                                let mediaType: PHAssetMediaType? = videoOnly ? .video : nil
                                onSelect(photoLibraryService.fetchAssets(in: album, mediaType: mediaType), title)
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
