import SwiftUI
import AVKit
import Photos

struct VideoPlayerView: UIViewControllerRepresentable {
    let asset: PHAsset
    @Binding var isPlaying: Bool

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = false
        loadVideo(for: controller)
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if isPlaying {
            uiViewController.player?.play()
        } else {
            uiViewController.player?.pause()
        }
    }

    private func loadVideo(for controller: AVPlayerViewController) {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic

        PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { playerItem, _ in
            DispatchQueue.main.async {
                if let playerItem {
                    let player = AVPlayer(playerItem: playerItem)
                    controller.player = player
                    if isPlaying {
                        player.play()
                    }
                }
            }
        }
    }
}
