//
//  PlaybackView.swift
//  MenuTune
//
//  Main playback view displayed in the popover.
//

import SwiftUI

// MARK: - Playback View

/// Main playback view with album artwork and controls overlay.
struct PlaybackView: View {

    // MARK: - Constants

    private enum Layout {
        static let baseWidth: CGFloat = 300
        static let minHeight: CGFloat = 200
        static let maxHeight: CGFloat = 300
        /// Very wide artwork is cropped (`scaledToFill`) instead of widening the popover.
        static let maxWidth: CGFloat = 400
    }

    // MARK: - Properties

    var model: PlaybackModel
    @ObservedObject var preferences: PreferencesModel
    @State private var isHovering = false
    /// Slider position while the user is dragging it; `nil` otherwise.
    @State private var scrubTime: Double?
    @Environment(\.displayScale) private var displayScale

    var onOpenPreferences: (() -> Void)?
    var onResize: ((CGSize) -> Void)?

    // MARK: - Body

    var body: some View {
        content
            .frame(width: viewSize.width, height: viewSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onHover { hovering in
                withAnimation(.spring(duration: 0.25, bounce: 0.1)) {
                    isHovering = hovering
                }
            }
            .onChange(of: viewSize) { _, newSize in
                onResize?(newSize)
            }
            .onAppear {
                onResize?(viewSize)
            }
    }

    // MARK: - Computed Properties

    /// Dynamic view size based on artwork aspect ratio.
    /// - Standard: Width 300, Height = 300 / AspectRatio.
    /// - Min Height Check: If Height < 200, Width scales up to maintain AR.
    /// - Max Height Constraint: Height capped at 300.
    /// - Max Width Constraint: Width capped at 400; wider artwork is cropped.
    private var viewSize: CGSize {
        guard let image = model.image, image.size.height > 0, image.size.width > 0 else {
            return CGSize(width: Layout.baseWidth, height: Layout.maxHeight)
        }

        let aspectRatio = image.size.width / image.size.height

        // Calculate height at base width
        let heightAtBaseWidth = Layout.baseWidth / aspectRatio

        if heightAtBaseWidth < Layout.minHeight {
            // Too short (wide panoramic image), enforce min height and scale width
            // Height = Width / AR  =>  Width = Height * AR
            let newWidth = min(Layout.minHeight * aspectRatio, Layout.maxWidth)
            return CGSize(width: newWidth, height: Layout.minHeight)
        } else {
            // Sufficient height or too tall (portrait)
            // Cap height at max height
            return CGSize(width: Layout.baseWidth, height: min(heightAtBaseWidth, Layout.maxHeight))
        }
    }

    /// Blur radius based on preference.
    private var blurRadius: CGFloat {
        CGFloat(preferences.blurIntensity * 10)  // Scale 0-1 to 0-10
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        ZStack {
            // Artwork layer (blur + tint only dim real artwork behind the controls)
            artworkView
                .blur(radius: shouldDimArtwork ? blurRadius : 0)
                .overlay {
                    if shouldDimArtwork {
                        preferences.hoverTintColor.opacity(preferences.hoverTintOpacity)
                            .transition(.opacity)
                    }
                }

            // Controls overlay: on hover over artwork, always shown without artwork
            if shouldShowOverlay {
                controlsOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.1), value: isHovering)
    }

    /// Whether to show the controls overlay. With artwork it appears on hover; without
    /// artwork there is nothing to reveal, so controls stay visible and usable.
    private var shouldShowOverlay: Bool {
        isHovering || model.image == nil
    }

    /// Whether to blur and tint the artwork behind the overlay.
    private var shouldDimArtwork: Bool {
        isHovering && model.image != nil
    }

    // MARK: - Artwork View

    @ViewBuilder
    private var artworkView: some View {
        if let nsImage = model.image {
            let layout = ArtworkLayout.layout(
                pixelSize: ArtworkPixels.size(of: nsImage), in: viewSize,
                displayScale: displayScale)
            switch layout {
            case .fill:
                artworkImage(nsImage)
                    .scaledToFill()
                    .frame(width: viewSize.width, height: viewSize.height)
                    .clipped()
            case .inset(let size):
                // Too few pixels to fill the popover sharply: draw it smaller, over a
                // blurred copy that fills the popover.
                ZStack {
                    artworkImage(nsImage)
                        .scaledToFill()
                        .frame(width: viewSize.width, height: viewSize.height)
                        .blur(radius: 24, opaque: true)
                        .overlay(Color.black.opacity(0.25))
                    artworkImage(nsImage)
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                }
                .frame(width: viewSize.width, height: viewSize.height)
                .clipped()
            }
        } else {
            fallbackArtwork
        }
    }

    private func artworkImage(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
    }

    /// Background used when there is no artwork; the controls overlay is drawn on top.
    private var fallbackArtwork: some View {
        LinearGradient(
            colors: [Color.gray.opacity(0.4), Color.gray.opacity(0.2)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .frame(width: Layout.baseWidth, height: Layout.baseWidth)  // Square fallback
    }

    // MARK: - Controls Overlay

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // Top bar: App icon and settings gear
            topBar

            Spacer()

            // Center: Playback controls / indicator
            centerControls

            Spacer()

            // Bottom section: Track info and progress
            VStack(spacing: 16) {
                trackInfo
                bottomBar
            }
        }
        .padding(16)
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            // App icon button (opens music app)
            Button(action: { model.openMusicApp() }) {
                playerIconView
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)

            Spacer()

            // Settings gear button
            Button(action: { onOpenPreferences?() }) {
                Image(systemName: "gearshape.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
        }
    }

    private var playerIconView: some View {
        Image(model.playerIcon)
            .resizable()
            .scaledToFit()
            .symbolRenderingMode(.hierarchical)
    }

    // MARK: - Center Controls

    private var centerControls: some View {
        PlaybackControlsView(
            isPlaying: model.isPlaying,
            supportsControl: model.supportsControl,
            onSkipBack: { model.skipBack() },
            onPlayPause: { model.togglePlayPause() },
            onSkipForward: { model.skipForward() }
        )
    }

    // MARK: - Track Info

    private var trackInfo: some View {
        TrackInfoView(title: model.title, artist: model.artist)
    }

    // MARK: - Bottom Bar

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 8) {
            // Progress bar with times (shown only for controllable sources).
            // Redrawn every second so the position advances without polling the player.
            if model.supportsControl {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    progressRow(currentTime: model.currentTime(at: context.date))
                }
            }

            Text(sourceLabel)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))

        }
    }

    private func progressRow(currentTime: Double) -> some View {
        HStack(alignment: .center, spacing: 8) {
            // Current time (follows the thumb while scrubbing)
            let shownTime = scrubTime ?? currentTime
            Text(formatTime(shownTime, styleMatching: model.totalTime))
                .font(.body.monospacedDigit())
                .foregroundStyle(.white)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(.numericText())
                .animation(.spring(duration: 0.2), value: shownTime)

            // Progress slider: seeks once when the drag ends
            CustomSlider(
                value: currentTime,
                range: 0...max(model.totalTime, 1),
                foregroundColor: .white,
                trackColor: .white,
                onScrub: { scrubTime = $0 },
                onCommit: { model.updatePlaybackPosition(to: $0) }
            )
            .frame(maxWidth: .infinity)

            // Total time
            Text(formatTime(model.totalTime, styleMatching: model.totalTime))
                .font(.body.monospacedDigit())
                .foregroundStyle(.white)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// Label describing the playback source.
    private var sourceLabel: String {
        switch model.playerType {
        case .browser:
            return "Browser Playback"
        case .generic:
            return "External Playback"
        case .appleMusic:
            return "Apple Music"
        case .spotify:
            return "Spotify"
        case .none:
            return ""
        }
    }

    // MARK: - Time Formatting

    private func formatTime(_ seconds: Double, styleMatching total: Double) -> String {
        let s = Int(max(0, seconds))
        let t = Int(max(0, total))
        let (h, m, sec) = (s / 3600, (s % 3600) / 60, s % 60)
        let (th, tm) = (t / 3600, (t % 3600) / 60)

        if th > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        } else if tm >= 10 {
            return String(format: "%02d:%02d", m, sec)
        } else {
            return String(format: "%d:%02d", m, sec)
        }
    }
}
