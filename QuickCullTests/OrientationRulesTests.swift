import UIKit
import Testing
@testable import QuickCull

@Suite("Orientation rules")
@MainActor
struct OrientationRulesTests {

    // MARK: - Allowed orientation mask

    @Test func videoTabWithAccessAllowsRotationExceptUpsideDown() {
        #expect(OrientationManager.mask(hasAccess: true, isVideoTab: true) == .allButUpsideDown)
    }

    @Test func photoTabWithAccessStaysPortrait() {
        #expect(OrientationManager.mask(hasAccess: true, isVideoTab: false) == .portrait)
    }

    @Test func videoTabWithoutAccessStaysPortrait() {
        #expect(OrientationManager.mask(hasAccess: false, isVideoTab: true) == .portrait)
    }

    @Test func photoTabWithoutAccessStaysPortrait() {
        #expect(OrientationManager.mask(hasAccess: false, isVideoTab: false) == .portrait)
    }

    // MARK: - Video chrome (with videos)

    @Test func portraitShowsAllControls() {
        let chrome = VideoChrome.resolve(isFullscreen: false, isCompactHeight: false, hasVideos: true)
        #expect(chrome == VideoChrome(showsNavigationBar: true,
                                      showsProgressAndBottomBar: true,
                                      showsTabBar: true))
    }

    @Test func portraitFullscreenHidesAllControls() {
        let chrome = VideoChrome.resolve(isFullscreen: true, isCompactHeight: false, hasVideos: true)
        #expect(chrome == VideoChrome(showsNavigationBar: false,
                                      showsProgressAndBottomBar: false,
                                      showsTabBar: false))
    }

    @Test func landscapeShowsOnlyNavigationBar() {
        let chrome = VideoChrome.resolve(isFullscreen: false, isCompactHeight: true, hasVideos: true)
        #expect(chrome == VideoChrome(showsNavigationBar: true,
                                      showsProgressAndBottomBar: false,
                                      showsTabBar: false))
    }

    @Test func landscapeFullscreenHidesAllControls() {
        let chrome = VideoChrome.resolve(isFullscreen: true, isCompactHeight: true, hasVideos: true)
        #expect(chrome == VideoChrome(showsNavigationBar: false,
                                      showsProgressAndBottomBar: false,
                                      showsTabBar: false))
    }

    // MARK: - Video chrome (empty state)

    @Test func landscapeEmptyStateKeepsBottomBarAndTabBar() {
        let chrome = VideoChrome.resolve(isFullscreen: false, isCompactHeight: true, hasVideos: false)
        #expect(chrome == VideoChrome(showsNavigationBar: true,
                                      showsProgressAndBottomBar: true,
                                      showsTabBar: true))
    }

    @Test func landscapeFullscreenEmptyStateHidesNavigationBarOnly() {
        let chrome = VideoChrome.resolve(isFullscreen: true, isCompactHeight: true, hasVideos: false)
        #expect(chrome == VideoChrome(showsNavigationBar: false,
                                      showsProgressAndBottomBar: true,
                                      showsTabBar: true))
    }
}
