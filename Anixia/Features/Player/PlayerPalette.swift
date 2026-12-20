import SwiftUI

/// Fixed dark player colors mapped onto the official Anixart v11 tokens.
struct PlayerPalette {
    let accentSolid = AnixColors.indicatorLabel
    let accentOnSolid = AnixColors.background
    let accentText = AnixColors.indicatorLabel
    let accentSurface = AnixColors.indicator
    let accentOnSurface = AnixColors.indicatorLabel
    let videoTrack = Color.white.opacity(0.24)
    let videoBuffer = Color.white.opacity(0.42)
    let imageVeil = Color.black.opacity(0.55)
    let playerDim = Color.black.opacity(0.45)
    let onImage = Color.white
    let coverButton = Color.black.opacity(0.45)
    let text = AnixColors.textPrimary
    let textSecondary = AnixColors.textSecondary
    let surface = AnixColors.composer
    let surfaceRaised = AnixColors.surface
    let warningText = AnixColors.favoriteGold
    let successText = AnixColors.votePositive
    let dangerText = Color(hex: "#F2A7A5")
}
