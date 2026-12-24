import SwiftUI

/// La bulle : une seule feuille teintée par la pochette. En-tête en haut, paroles au centre
/// (elles s'effacent en fondu sous l'en-tête et la barre du bas, sans trait de séparation), barre de boutons en bas.
/// Son apparition démarre le suivi de Musique, sa fermeture arrête tout (voir AppState).
struct MenuBarContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            TrackHeader()
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 6)
            LyricsView()
                .frame(height: 640)
            BottomBar()
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 14)
        }
        .frame(width: 560)
        .foregroundStyle(.white)
        .tint(LyricsPalette.original)
        .background { LyricsBackground() }
        .preferredColorScheme(.dark)
        .onAppear { app.viewAppeared() }
        .onDisappear { app.viewDisappeared() }
    }
}
