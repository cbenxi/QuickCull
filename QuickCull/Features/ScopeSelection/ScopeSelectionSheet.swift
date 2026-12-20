import SwiftUI
import Photos

/// Picks what to clean up: the sort order at the top, then the scopes themselves in four groups
/// (PRD section 16.9).
///
/// The sort control sits above the list rather than inside it. It answers a different question —
/// "in what order", not "which photos" — and unlike a scope change it keeps every mark, so mixing
/// it in with options that need confirmation would misrepresent what it does.
struct ScopeSelectionSheet: View {
    let photoLibraryService: PhotoLibraryService
    let catalogStore: ScopeCatalogStore
    /// Which page opened the sheet. Decides the media type everything is counted and fetched in.
    let sessionKind: CullSessionKind
    /// The scope in effect, so it can be ticked and scrolled to. nil before the page has loaded.
    let currentScope: CullScope?
    let currentSortOrder: CullSortOrder
    /// Reports the chosen fetch result and the scope it came from, then the sheet dismisses itself.
    /// The scope travels with the fetch result so it can be rebuilt after a cold start.
    let onSelectScope: (PHFetchResult<PHAsset>, CullScope) -> Void
    /// Reports a new sort order. Takes effect at once and does not dismiss the sheet: re-ordering
    /// keeps every mark, and picking a scope straight afterwards is the common move.
    let onSelectSortOrder: (CullSortOrder) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var catalog: ScopeCatalog = .empty
    @State private var isSystemAlbumsExpanded = false
    @State private var hasLoaded = false

    /// Identifies a row, for the tick and for scrolling to it.
    private enum RowID: Hashable {
        case allPhotos
        case allVideos
        case year(Int)
        case album(String)
    }

    private var mediaType: PHAssetMediaType {
        sessionKind == .videos ? .video : .image
    }

    private var selectedRowID: RowID? {
        guard let scope = currentScope else { return nil }
        switch scope.kind {
        case .allPhotos: return .allPhotos
        case .allVideos: return .allVideos
        case .year: return scope.year.map { RowID.year($0) }
        case .album: return scope.albumIdentifier.map { RowID.album($0) }
        }
    }

    /// True when the scope in effect lives in the collapsed system-album group.
    ///
    /// That group starts expanded in this case, because `scrollTo` cannot reach a row that is not
    /// in the view tree — a collapsed group would silently swallow the scroll.
    private var selectionIsInSystemAlbums: Bool {
        guard let identifier = currentScope?.albumIdentifier else { return false }
        return catalog.systemAlbums.contains { $0.identifier == identifier }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                sortPicker
                scopeList
            }
            .navigationTitle("选择清理范围")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .accessibilityIdentifier("scope.cancel")
                }
            }
        }
    }

    /// Fills in the catalog, and opens the system-album group when the scope in effect is inside it.
    ///
    /// That last part has to happen before the scroll below: `scrollTo` cannot reach a row that is
    /// not in the view tree, and a collapsed group would swallow it without a trace.
    private func load() {
        catalog = catalogStore.catalog(for: sessionKind, service: photoLibraryService)
        isSystemAlbumsExpanded = selectionIsInSystemAlbums
    }

    // MARK: - Sort

    /// Segment identifiers are deliberately absent.
    ///
    /// An `accessibilityIdentifier` on the `Picker` would collapse its segments into one element,
    /// and one on the `Text` inside the `ForEach` does not reach the segment control SwiftUI
    /// actually renders. UI tests query the segments by their label instead — the one place in this
    /// app where that is the right call rather than a shortcut.
    private var sortPicker: some View {
        Picker("排序", selection: Binding(
            get: { currentSortOrder },
            set: { onSelectSortOrder($0) }
        )) {
            ForEach(CullSortOrder.allCases, id: \.self) { order in
                Text(order.title).tag(order)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // MARK: - List

    private var scopeList: some View {
        ScrollViewReader { proxy in
            List {
                mediaTypeSection
                yearSection
                userAlbumSection
                systemAlbumSection
            }
            .onAppear {
                guard !hasLoaded else { return }
                hasLoaded = true
                load()
                scrollToSelection(proxy)
            }
            // The store drops its cache when the photo library changes. Reloading here keeps an
            // open sheet from showing counts that are already wrong, and closes the gap where the
            // sheet opened after a change but before the invalidation landed.
            .onChange(of: catalogStore.generation) { _, _ in
                load()
            }
        }
    }

    /// Scrolls to the scope in effect, one run loop turn after the catalog lands.
    ///
    /// `load()` only queues a state change; the year and album rows it adds are not in the view
    /// tree until SwiftUI applies it. Scrolling in the same turn would look only at the media-type
    /// row and silently do nothing for every other scope.
    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard let target = selectedRowID else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    private var mediaTypeSection: some View {
        Section("媒体类型") {
            if sessionKind == .videos {
                row(
                    title: "所有视频",
                    count: catalog.totalCount,
                    icon: "video",
                    id: .allVideos
                ) {
                    select(photoLibraryService.fetchAllVideos(sortOrder: currentSortOrder), .allVideos())
                }
            } else {
                row(
                    title: "所有照片",
                    count: catalog.totalCount,
                    icon: "photo.on.rectangle",
                    id: .allPhotos
                ) {
                    select(photoLibraryService.fetchAllPhotos(sortOrder: currentSortOrder), .allPhotos())
                }
            }
        }
    }

    @ViewBuilder
    private var yearSection: some View {
        if !catalog.years.isEmpty {
            Section("年份") {
                ForEach(catalog.years) { bucket in
                    row(
                        title: "\(bucket.year) 年",
                        count: bucket.count,
                        icon: "calendar",
                        id: .year(bucket.year),
                        countSuffix: " 张"
                    ) {
                        guard let assets = photoLibraryService.fetchAssets(
                            inYear: bucket.year,
                            mediaType: mediaType,
                            sortOrder: currentSortOrder
                        ) else { return }
                        select(assets, .year(bucket.year))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var userAlbumSection: some View {
        if !catalog.userAlbums.isEmpty {
            Section("我的相册") {
                ForEach(catalog.userAlbums) { entry in
                    albumRow(entry)
                }
            }
        }
    }

    /// Collapsed by default: a library can carry two dozen smart albums, and leaving them open
    /// would bury 我的相册 — the group a user actually curated — under them.
    ///
    /// The identifier goes on the disclosure's own label, not on the `DisclosureGroup`: the group
    /// wraps interactive album rows, and an identifier there would collapse them all into a single
    /// accessibility element and hide them from UI tests and VoiceOver alike.
    @ViewBuilder
    private var systemAlbumSection: some View {
        if !catalog.systemAlbums.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $isSystemAlbumsExpanded) {
                    ForEach(catalog.systemAlbums) { entry in
                        albumRow(entry)
                    }
                } label: {
                    Text("系统相册")
                        .accessibilityIdentifier("scope.systemAlbums.toggle")
                }
            }
        }
    }

    private func albumRow(_ entry: AlbumEntry) -> some View {
        row(
            title: entry.title,
            count: entry.count,
            icon: "rectangle.stack",
            id: .album(entry.identifier)
        ) {
            guard let album = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [entry.identifier],
                options: nil
            ).firstObject else { return }
            select(
                photoLibraryService.fetchAssets(
                    in: album,
                    mediaType: mediaType,
                    sortOrder: currentSortOrder
                ),
                .album(identifier: entry.identifier, title: entry.title)
            )
        }
    }

    /// One selectable scope.
    ///
    /// The identifier goes on the `Button`, which is the interactive element itself — hanging it on
    /// a wrapping stack would collapse the row into a single accessibility element and hide the
    /// button from UI tests.
    ///
    /// - Parameter countSuffix: Unit after the number. Year rows read 「2025 年（3,891 张）」, where
    ///   the bare number would be ambiguous next to the year; a named scope needs no unit.
    private func row(
        title: String,
        count: Int,
        icon: String,
        id: RowID,
        countSuffix: String = "",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Label("\(title)（\(count.formatted())\(countSuffix)）", systemImage: icon)
                Spacer()
                if selectedRowID == id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .id(id)
        .accessibilityIdentifier(accessibilityIdentifier(for: id))
        .accessibilityValue(selectedRowID == id ? "已选中" : "")
    }

    private func accessibilityIdentifier(for id: RowID) -> String {
        switch id {
        case .allPhotos: return "scope.row.allPhotos"
        case .allVideos: return "scope.row.allVideos"
        case .year(let year): return "scope.row.year.\(year)"
        case .album(let identifier): return "scope.row.album.\(identifier)"
        }
    }

    private func select(_ assets: PHFetchResult<PHAsset>, _ scope: CullScope) {
        onSelectScope(assets, scope)
        dismiss()
    }
}
