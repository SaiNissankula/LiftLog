import MediaPlayer
import SwiftUI

/// What Apple Music is playing, with previous / play-pause / next. iOS only lets an app see and
/// control the system Music player, not Spotify or YouTube, so the card hides unless Music has a track.
@MainActor
@Observable
final class NowPlaying {
    static let shared = NowPlaying()

    var title: String?
    var artist: String?
    var artwork: UIImage?
    var isPlaying = false
    var authorized = MPMediaLibrary.authorizationStatus() == .authorized

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var started = false

    var hasTrack: Bool { title != nil }

    /// Asks once for Music access, then follows the system player.
    func start() {
        guard !started else { return }
        started = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fakeMusic") {
            title = "Run the Rack"; artist = "Demo Artist"; isPlaying = true
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-shot") { return }
        #endif
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized:
            begin()
        case .notDetermined:
            MPMediaLibrary.requestAuthorization { status in
                Task { @MainActor in
                    self.authorized = status == .authorized
                    if status == .authorized { self.begin() }
                }
            }
        default:
            authorized = false
        }
    }

    private func begin() {
        authorized = true
        player.beginGeneratingPlaybackNotifications()
        let nc = NotificationCenter.default
        for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                     .MPMusicPlayerControllerPlaybackStateDidChange] {
            nc.addObserver(forName: name, object: player, queue: .main) { _ in
                Task { @MainActor in NowPlaying.shared.refresh() }
            }
        }
        refresh()
    }

    func refresh() {
        let item = player.nowPlayingItem
        title = item?.title
        artist = item?.artist
        artwork = item?.artwork?.image(at: CGSize(width: 160, height: 160))
        isPlaying = player.playbackState == .playing
    }

    func togglePlay() {
        if player.playbackState == .playing { player.pause() } else { player.play() }
        isPlaying.toggle()
    }

    func next() { player.skipToNextItem() }

    func previous() {
        // Like the Music app: restart the song unless it just began.
        if player.currentPlaybackTime > 3 { player.skipToBeginning() } else { player.skipToPreviousItem() }
    }
}

struct MusicCard: View {
    @State private var music = NowPlaying.shared
    var compact = false

    var body: some View {
        Group {
            if music.hasTrack {
                HStack(spacing: 12) {
                    art
                    VStack(alignment: .leading, spacing: 2) {
                        Text(music.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(music.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: compact ? 4 : 8) {
                        control("backward.fill") { music.previous() }
                        control(music.isPlaying ? "pause.fill" : "play.fill", big: true) { music.togglePlay() }
                        control("forward.fill") { music.next() }
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 16))
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.snappy(duration: 0.22), value: music.hasTrack)
    }

    private var art: some View {
        Group {
            if let img = music.artwork {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.title3).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.08))
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(.rect(cornerRadius: 8))
    }

    private func control(_ symbol: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Feedback.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(big ? .title2 : .title3)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: compact ? 48 : 56, height: compact ? 48 : 56)
                .background(big ? Color.liftGreen.opacity(0.25) : .clear, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol.hasPrefix("backward") ? "Previous" : symbol.hasPrefix("forward") ? "Next" : "Play or pause")
    }
}
