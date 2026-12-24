import SwiftUI

/// Fond « couleur de l'album » derrière les paroles : la pochette floutée (exposition déjà réglée
/// pour la lisibilité, voir ArtworkBackdrop), en fondu d'un morceau à l'autre.
/// Un léger assombrissement en haut et en bas porte l'en-tête et la barre du bas.
struct AlbumBackdrop: View {
    @Environment(AppState.self) private var app
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            LyricsPalette.background
            Color.clear.overlay {
                if let image = app.artworkBackdrop {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fill)
                        .id(app.artworkID)
                        .transition(.opacity)
                }
            }
            .clipped()
            // Contraste accru : fond nettement plus sombre.
            if contrast == .increased { Color.black.opacity(0.45) }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.42), location: 0),
                .init(color: .black.opacity(0), location: 0.22),
                .init(color: .black.opacity(0), location: 0.8),
                .init(color: .black.opacity(0.5), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.9), value: app.artworkID)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Fond de la bulle, selon le réglage (noir ou couleur de l'album).
struct LyricsBackground: View {
    @AppStorage(SettingsKey.albumBackground) private var albumBackground = true

    var body: some View {
        if albumBackground { AlbumBackdrop() } else { LyricsPalette.background }
    }
}
