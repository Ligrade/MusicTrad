import SwiftUI

/// Barre du bas : à gauche la sortie audio et l'étoile de Musique, au centre précédent / lecture / suivant,
/// à droite le cœur (garder la traduction) et le voyant de synchro. Symétrique, sans fond propre.
struct PlaybackControls: View {
    @Environment(AppState.self) private var app

    private var available: Bool { app.track != nil }

    var body: some View {
        let playing = app.playback.isPlaying
        HStack(spacing: 14) {
            TransportButton(symbol: "backward.fill", label: "Précédent", size: 44, glyph: 19) { app.send(.previous) }
            TransportButton(symbol: playing ? "pause.fill" : "play.fill",
                            label: playing ? "Pause" : "Lecture", size: 54, glyph: 28) { app.send(.playPause) }
            TransportButton(symbol: "forward.fill", label: "Suivant", size: 44, glyph: 19) { app.send(.next) }
        }
        .disabled(!available)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) {
            HStack(spacing: 2) {
                AirPlayButton()
                FavoriteButton().disabled(!available)
            }
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 2) {
                LyricsFavoriteButton()
                SyncBadge()
            }
        }
    }
}

private struct TransportButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let glyph: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
        }
        .buttonStyle(CircleHoverStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Étoile : le morceau est dans les favoris de Musique (rouge quand il l'est).
/// Elle ne s'anime qu'au clic, pas quand on passe à un morceau déjà en favori.
struct FavoriteButton: View {
    @Environment(AppState.self) private var app
    @State private var taps = 0

    var body: some View {
        let on = app.isFavorited
        Button {
            taps += 1
            withAnimation(.snappy) { app.toggleFavorite() }
        } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? LyricsPalette.original : Color.white)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: taps)
                .frame(width: 34, height: 34)
        }
        .buttonStyle(CircleHoverStyle())
        .id(app.track?.id)   // nouveau morceau = nouvelle étoile, sans transition
        .help(on ? "Retirer des titres favoris" : "Ajouter aux titres favoris")
        .accessibilityLabel("Titre favori dans Musique")
        .accessibilityValue(on ? "Oui" : "Non")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Cœur : garde la traduction de ce son pour toujours (bibliothèque, jamais supprimée).
struct LyricsFavoriteButton: View {
    @Environment(AppState.self) private var app
    @State private var taps = 0

    private var available: Bool {
        if case .loaded(let lyrics) = app.lyricsStatus { return !lyrics.isInstrumental }
        return false
    }

    var body: some View {
        let on = app.currentLyricsFavorited
        Button {
            taps += 1
            withAnimation(.snappy) { app.toggleCurrentLyricsFavorite() }
        } label: {
            Image(systemName: on ? "heart.fill" : "heart")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? LyricsPalette.original : Color.white)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: taps)
                .frame(width: 34, height: 34)
        }
        .buttonStyle(CircleHoverStyle())
        .disabled(!available)
        .id(app.track?.id)
        .help(on ? "Retirer des paroles favorites" : "Garder ces paroles et leur traduction (jamais supprimées)")
        .accessibilityLabel("Garder ces paroles")
        .accessibilityValue(on ? "Gardées" : "Non")
        .accessibilityAddTraits(.isToggle)
    }
}
