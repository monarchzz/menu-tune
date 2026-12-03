//
//  StatusItemView.swift
//  MenuTune
//
//  SwiftUI view for the status bar item displaying player icon and track info.
//

import SwiftUI

// MARK: - Status Item View

/// SwiftUI view displayed in the menu bar status item.
///
/// Laid out under `.fixedSize()`, so every part is drawn at its ideal width and SwiftUI
/// never truncates: the text is truncated up front to the width `StatusItemLayout`
/// leaves for it, which keeps the whole item within Max Width in both layouts.
struct StatusItemView: View {

    var statusModel: StatusItemModel
    @ObservedObject var preferences: PreferencesModel

    /// Reports the status item's length (the content width, capped at Max Width) so the
    /// status item can size itself to fit.
    var onWidthChange: ((CGFloat) -> Void)?

    // MARK: - Body

    var body: some View {
        // Computed once per render: building the text measures and truncates it, with the
        // same fonts the text is drawn with below.
        let displayOptions = statusModel.computeDisplayOptions(preferences: preferences)
        let compact = preferences.compactView
        let textWidthBudget = StatusItemLayout.textWidthBudget(
            maxWidth: displayOptions.maxWidth,
            showIcon: displayOptions.showIcon,
            musicNoteWidth: displayOptions.showMusicIcon ? StatusItemLayout.musicNoteWidth : nil,
            compact: compact)

        let textWeight = preferences.fontWeightNormal.nsWeight
        let textFont = NSFont.menuBarText(weight: textWeight)
        let compactTopFont = StatusItemLayout.compactTopFont(
            weight: preferences.fontWeightCompactTop.nsWeight)
        let compactBottomFont = StatusItemLayout.compactBottomFont(
            weight: preferences.fontWeightCompactBottom.nsWeight)

        let displayText =
            displayOptions.showText && !compact
            ? statusModel.buildText(
                displayOptions: displayOptions, preferences: preferences, font: textFont,
                maxWidth: textWidthBudget)
            : ""
        let compactLines =
            displayOptions.showText && compact
            ? statusModel.buildCompactLines(
                displayOptions: displayOptions, topFont: compactTopFont,
                bottomFont: compactBottomFont, maxWidth: textWidthBudget)
            : (artist: "", title: "")

        HStack(spacing: StatusItemLayout.spacing) {
            // Player app icon
            if displayOptions.showIcon {
                let icon = statusModel.playerIcon
                let image = Image(icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: StatusItemLayout.iconSize, height: StatusItemLayout.iconSize)
                if case .asset = icon {
                    image.clipShape(Circle())
                } else {
                    image
                }
            }

            // Music note when playing
            if displayOptions.showMusicIcon {
                Text(StatusItemLayout.musicNote)
                    .font(Font(StatusItemLayout.musicNoteFont as CTFont))
            }

            // Artist - Title text (empty lines are left out, so they take no spacing)
            if compact {
                if !compactLines.artist.isEmpty || !compactLines.title.isEmpty {
                    VStack(alignment: .leading, spacing: -2) {
                        if !compactLines.artist.isEmpty {
                            Text(compactLines.artist)
                                .lineLimit(1)
                                .font(Font(compactTopFont as CTFont))
                        }
                        if !compactLines.title.isEmpty {
                            Text(compactLines.title)
                                .lineLimit(1)
                                .font(Font(compactBottomFont as CTFont))
                        }
                    }
                }
            } else if !displayText.isEmpty {
                Text(displayText)
                    .font(.menuBarText(weight: textWeight))
                    .lineLimit(1)
                    .padding(.horizontal, StatusItemLayout.textPadding)
                    .contentTransition(.interpolate)
                    .animation(.spring(duration: 0.3), value: displayText)
            }
        }
        .frame(height: 22)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            onWidthChange?(
                StatusItemLayout.itemLength(contentWidth: width, maxWidth: displayOptions.maxWidth))
        }
    }
}
