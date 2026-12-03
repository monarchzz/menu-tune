//
//  CustomSlider.swift
//  MenuTune
//
//  Custom slider view for playback progress scrubbing.
//

import SwiftUI

// MARK: - Custom Slider

/// Custom slider for playback progress with draggable thumb.
///
/// While dragging, the thumb follows the pointer locally and `onScrub` reports the live
/// position; `onCommit` fires once with the final value when the drag ends, so callers
/// can seek a single time per gesture instead of on every pointer move.
struct CustomSlider: View {

    // MARK: - Properties

    let value: Double
    let range: ClosedRange<Double>
    let foregroundColor: Color
    let trackColor: Color
    /// Live position while dragging; `nil` when the drag ends.
    var onScrub: ((Double?) -> Void)? = nil
    /// Final position when the drag ends.
    let onCommit: (Double) -> Void

    @State private var dragValue: Double?
    @State private var isHovering = false

    private var isDragging: Bool { dragValue != nil }

    /// The value shown: the drag position while scrubbing, otherwise the bound value.
    private var displayedValue: Double { dragValue ?? value }

    private let height: CGFloat = 4
    private let thumbSize: CGFloat = 20

    // MARK: - Body

    var body: some View {
        GeometryReader { geometry in
            let availableWidth = geometry.size.width - thumbSize

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color.gray.opacity(0.3))
                    .frame(height: height)
                    .frame(maxHeight: .infinity, alignment: .center)

                // Progress track (filled portion)
                Capsule()
                    .fill(trackColor)
                    .frame(
                        width: progressWidth(in: availableWidth),
                        height: height
                    )
                    .frame(maxHeight: .infinity, alignment: .center)

                // Draggable thumb
                Circle()
                    .fill(foregroundColor)
                    .frame(width: thumbSize, height: thumbSize)
                    .scaleEffect(isDragging ? 1.2 : (isHovering ? 1.1 : 1.0))
                    .shadow(
                        color: .black.opacity(isDragging ? 0.3 : 0.2), radius: isDragging ? 4 : 2,
                        x: 0, y: 1
                    )
                    .offset(x: thumbOffset(in: availableWidth))
                    .frame(maxHeight: .infinity, alignment: .center)
                    .animation(
                        isDragging ? nil : .spring(duration: 0.3, bounce: 0.3),
                        value: displayedValue)
                    .animation(.spring(duration: 0.2, bounce: 0.2), value: isDragging)
                    .animation(.spring(duration: 0.2, bounce: 0.2), value: isHovering)
            }
            .frame(height: thumbSize)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovering = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let newValue = mappedValue(atX: drag.location.x, in: availableWidth)
                        dragValue = newValue
                        onScrub?(newValue)
                    }
                    .onEnded { drag in
                        let finalValue = mappedValue(atX: drag.location.x, in: availableWidth)
                        dragValue = nil
                        onScrub?(nil)
                        onCommit(finalValue)
                    }
            )
            .sensoryFeedback(.selection, trigger: isDragging)
        }
        .frame(height: thumbSize)
    }

    // MARK: - Private Methods

    /// Maps a horizontal pointer location to a value in `range`.
    private func mappedValue(atX locationX: CGFloat, in availableWidth: CGFloat) -> Double {
        guard availableWidth > 0 else { return range.lowerBound }
        let clampedX = min(max(0, locationX - thumbSize / 2), availableWidth)
        let relative = Double(clampedX / availableWidth)
        return range.lowerBound + (range.upperBound - range.lowerBound) * relative
    }

    private func progressWidth(in availableWidth: CGFloat) -> CGFloat {
        guard range.upperBound > range.lowerBound else { return thumbSize / 2 }
        let clampedValue = max(range.lowerBound, min(range.upperBound, displayedValue))
        let percent = (clampedValue - range.lowerBound) / (range.upperBound - range.lowerBound)
        return CGFloat(percent) * availableWidth + thumbSize / 2
    }

    private func thumbOffset(in availableWidth: CGFloat) -> CGFloat {
        progressWidth(in: availableWidth) - thumbSize / 2
    }
}

// MARK: - Preview

#Preview("Default Slider") {
    @Previewable @State var value = 50.0

    CustomSlider(
        value: value,
        range: 0...100,
        foregroundColor: .white,
        trackColor: .blue,
        onCommit: { value = $0 }
    )
    .padding()
    .background(.gray)
}
