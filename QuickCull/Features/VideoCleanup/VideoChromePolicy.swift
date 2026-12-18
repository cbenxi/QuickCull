/// Which controls the video page shows. Landscape (compact height) is immersive by default:
/// only the navigation bar and the video remain. Tapping the video (fullscreen) hides the
/// navigation bar too. The empty state always keeps the bottom bar and tab bar so the user can
/// switch scope or tab.
struct VideoChrome: Equatable {
    let showsNavigationBar: Bool
    let showsProgressAndBottomBar: Bool
    let showsTabBar: Bool

    static func resolve(isFullscreen: Bool, isCompactHeight: Bool, hasVideos: Bool) -> VideoChrome {
        guard hasVideos else {
            return VideoChrome(showsNavigationBar: !isFullscreen,
                               showsProgressAndBottomBar: true,
                               showsTabBar: true)
        }
        let showsControls = !isFullscreen && !isCompactHeight
        return VideoChrome(showsNavigationBar: !isFullscreen,
                           showsProgressAndBottomBar: showsControls,
                           showsTabBar: showsControls)
    }
}
