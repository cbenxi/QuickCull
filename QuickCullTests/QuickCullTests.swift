import Testing
@testable import QuickCull

/// Smoke coverage that the types the app wires together at launch can be constructed.
struct AppSmokeTests {

    @Test func launchDependenciesInitialize() {
        let permissionManager = PhotoPermissionManager()
        let photoLibraryService = PhotoLibraryService()
        let session = CullSession()

        #expect(session.totalCount == 0)
        #expect(session.canUndo == false)
        #expect(permissionManager.hasAccess == permissionManager.hasFullAccess || permissionManager.hasLimitedAccess)
        #expect(photoLibraryService.allPhotos == nil)
    }
}
