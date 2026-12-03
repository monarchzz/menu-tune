//
//  Image+PlayerIcon.swift
//  MenuTune
//
//  Image for a player's icon, shared by the status item and the popover.
//

import SwiftUI

extension Image {
    /// The image for `icon`. Assets are template images, so they take the foreground
    /// color like the SF Symbols do.
    init(_ icon: PlayerIcon) {
        switch icon {
        case .asset(let name): self = Image(name).renderingMode(.template)
        case .symbol(let name): self = Image(systemName: name)
        }
    }
}
