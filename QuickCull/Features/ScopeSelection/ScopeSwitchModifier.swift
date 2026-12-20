import Photos
import SwiftUI

extension View {
    /// Presents the scope sheet and, when the page holds marks, asks before applying the chosen scope.
    func scopeSwitch(
        isPresented: Binding<Bool>,
        session: CullSession,
        photoLibraryService: PhotoLibraryService,
        catalogStore: ScopeCatalogStore,
        sessionKind: CullSessionKind = .photos,
        onApply: @escaping (PHFetchResult<PHAsset>, CullScope) -> Void,
        onSortOrder: @escaping (CullSortOrder) -> Void
    ) -> some View {
        modifier(ScopeSwitchModifier(
            isPresented: isPresented,
            session: session,
            photoLibraryService: photoLibraryService,
            catalogStore: catalogStore,
            sessionKind: sessionKind,
            onApply: onApply,
            onSortOrder: onSortOrder
        ))
    }
}

/// Sheet and confirmation flow for changing the clean-up scope.
///
/// The sheet only records a scope choice. The scope is applied after the sheet has dismissed,
/// either straight away (no marks) or once the user taps 继续 in the confirmation alert.
///
/// A sort change takes the other path: it runs immediately, without confirmation and without
/// dismissing, because re-ordering keeps every mark (PRD section 16.2).
private struct ScopeSwitchModifier: ViewModifier {
    @Binding var isPresented: Bool
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let catalogStore: ScopeCatalogStore
    let sessionKind: CullSessionKind
    let onApply: (PHFetchResult<PHAsset>, CullScope) -> Void
    let onSortOrder: (CullSortOrder) -> Void

    @State private var pendingScope: PendingScope?
    @State private var showConfirmation = false

    private struct PendingScope {
        let assets: PHFetchResult<PHAsset>
        let scope: CullScope
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: handleSheetDismissed) {
                ScopeSelectionSheet(
                    photoLibraryService: photoLibraryService,
                    catalogStore: catalogStore,
                    sessionKind: sessionKind,
                    currentScope: session.scope,
                    currentSortOrder: session.sortOrder,
                    onSelectScope: { assets, scope in
                        pendingScope = PendingScope(assets: assets, scope: scope)
                    },
                    onSelectSortOrder: onSortOrder
                )
            }
            .alert(ScopeSwitchPolicy.confirmationMessage(session), isPresented: $showConfirmation) {
                Button("继续", role: .destructive) {
                    applyPendingScope()
                }
                Button("取消", role: .cancel) {
                    pendingScope = nil
                }
            }
    }

    private func handleSheetDismissed() {
        guard pendingScope != nil else { return }
        if ScopeSwitchPolicy.needsConfirmation(session) {
            showConfirmation = true
        } else {
            applyPendingScope()
        }
    }

    private func applyPendingScope() {
        guard let pending = pendingScope else { return }
        pendingScope = nil
        onApply(pending.assets, pending.scope)
    }
}
