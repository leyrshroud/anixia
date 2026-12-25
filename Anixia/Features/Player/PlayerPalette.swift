import SwiftUI

/// Player colours. Everything over the video is white on dark glass: the app's lilac accent
/// clashes with the picture, so only the enhancement switch keeps it.
struct PlayerPalette {
    let accentSolid = Color.white
    let accentOnSolid = Color.black
    /// The colour iOS uses for an active AirPlay route.
    let airPlayActive = Color(hex: "#0A84FF")
    let videoTrack = Color.white.opacity(0.24)
    let videoBuffer = Color.white.opacity(0.36)
    let imageVeil = Color.black.opacity(0.55)
    let onImage = Color.white
    let coverButton = Color.black.opacity(0.45)
    let text = Color.white
    let textSecondary = Color.white.opacity(0.6)
    let card = Color.white.opacity(0.08)
    let cardSelected = Color.white.opacity(0.1)
    let divider = Color.white.opacity(0.1)
    let warningText = AnixColors.favoriteGold
}

extension View {
    /// Common background of everything that floats over the video.
    func playerGlass<S: Shape>(in shape: S, dim: Double = 0.28) -> some View {
        background(Color.black.opacity(dim), in: shape)
            .background(.ultraThinMaterial, in: shape)
    }
}
