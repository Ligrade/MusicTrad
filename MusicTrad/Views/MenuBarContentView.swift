import SwiftUI

extension EnvironmentValues {
    /// Vrai dans la bulle de la barre des menus (pour la refermer avant d'ouvrir les Réglages).
    @Entry var inMenuBubble = false
}

/// La bulle : une seule feuille teintée par la pochette. En-tête en haut, paroles au centre
/// (elles s'effacent en fondu sous l'en-tête et les commandes, sans trait de séparation), commandes en bas.
/// Son apparition démarre le suivi de Musique, sa fermeture arrête tout (voir AppState).
struct MenuBarContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            TrackHeader(showsAppButtons: true)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 6)
            LyricsView()
                .frame(height: 620)
            PlaybackControls()
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 14)
        }
        .frame(width: 560)
        .foregroundStyle(.white)
        .tint(LyricsPalette.original)
        .environment(\.inMenuBubble, true)
        .background { LyricsBackground() }
        .preferredColorScheme(.dark)
        .onAppear { app.viewAppeared() }
        .onDisappear { app.viewDisappeared() }
    }
}
