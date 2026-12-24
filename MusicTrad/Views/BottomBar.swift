import SwiftUI

/// Barre du bas : à gauche la sortie audio et l'étoile de Musique, à droite le cœur (garder la traduction)
/// et le voyant de synchro. Pas de lecture / pause / suivant : macOS a déjà son lecteur dans la barre des menus.
struct BottomBar: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 2) {
            AirPlayButton()
            FavoriteButton().disabled(app.track == nil)
            Spacer()
            LyricsFavoriteButton()
            SyncBadge()
        }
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
