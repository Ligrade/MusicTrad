import SwiftUI

/// En-tête : pochette, titre, artiste ; à droite, Traduire, la bibliothèque et le menu (Réglages, Quitter).
/// Rien ne glisse quand le morceau change : seules la pochette et les textes se fondent.
struct TrackHeader: View {
    @Environment(AppState.self) private var app
    var artworkSize: CGFloat = 56
    /// Menu Réglages / Quitter en haut à droite (bulle de la barre des menus).
    var showsAppButtons = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 14) {
                if let t = app.track {
                    artwork
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title)
                            .font(.system(size: 17, weight: .semibold))
                            .lineLimit(1)
                            .help(t.title)
                        ArtistLink(name: t.artist) {
                            if showsAppButtons { dismiss() }
                            app.openArtist()
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    TranslateButton(language: app.track == nil ? nil : app.sourceLanguage)
                    LibraryButton()
                    if showsAppButtons { AppMenu() }
                }
            }
            .frame(height: artworkSize)
            if let error = app.favoriteError {
                Text(error).font(.callout).foregroundStyle(.orange)
            }
        }
        .transaction { $0.animation = nil }   // pas d'animation de mise en page héritée
    }

    /// La nouvelle pochette pousse l'ancienne hors du cadre (⏭ par la droite, ⏮ par la gauche) ;
    /// en pause, elle grise et recule légèrement, comme dans Musique.
    private var artwork: some View {
        let playing = app.playback.isPlaying
        return Button {
            if showsAppButtons { dismiss() }   // referme la bulle
            app.openAlbum()
        } label: {
            ZStack {
                ArtworkView(image: app.artwork, size: artworkSize)
                    .id(app.artworkID)
                    .transition(reduceMotion ? .opacity : .push(from: app.artworkFromLeading ? .leading : .trailing))
            }
            .frame(width: artworkSize, height: artworkSize)
            .clipShape(.rect(cornerRadius: artworkSize * 0.16))
            .shadow(color: .black.opacity(playing ? 0.45 : 0.2), radius: 10, y: 4)
            .saturation(playing ? 1 : 0)
            .brightness(playing ? 0 : -0.1)
            .scaleEffect(playing || reduceMotion ? 1 : 0.9)
            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: playing)
            .animation(.spring(response: 0.5, dampingFraction: 0.86), value: app.artworkID)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help("Ouvrir l'album dans Musique")
        .accessibilityLabel("Pochette, ouvrir l'album dans Musique")
    }
}

/// Nom de l'artiste : souligné au survol, ouvre sa page dans Musique.
private struct ArtistLink: View {
    let name: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.62))
                .underline(hovering)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .pointerStyle(.link)
        .help("Ouvrir la page de l'artiste dans Musique")
        .accessibilityLabel(name)
        .accessibilityHint("Ouvre la page de l'artiste dans Musique")
    }
}

/// Le bouton Traduire. Rien n'est traduit avant ce clic ; un second clic masque la traduction.
/// Trois états : au repos (voile), en cours (petite roue), actif (plein rouge). Absent pour une chanson en français.
private struct TranslateButton: View {
    @Environment(AppState.self) private var app
    let language: Locale.Language?

    private var translating: Bool {
        switch app.translationStatus {
        case .translating, .partial: true
        default: false
        }
    }

    var body: some View {
        if let language, language.isFrench {
            EmptyView()
        } else {
            let on = app.translationShown
            let code = language?.pillCode ?? "EN"
            Button { app.languagePillTapped() } label: {
                HStack(spacing: 6) {
                    ZStack {
                        if translating && app.isOnScreen {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: on ? "checkmark" : "translate")
                                .font(.system(size: 12, weight: .bold))
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 14)
                    Text(translating ? "Traduction" : on ? "Traduit" : "Traduire")
                        .font(.system(size: 13, weight: .semibold))
                    Text(code)
                        .font(.system(size: 10, weight: .bold).width(.expanded))
                        .opacity(0.7)
                }
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.leading, 11)
                .padding(.trailing, 12)
                .frame(height: 30)
            }
            .buttonStyle(CapsuleStyle(fill: on && !translating ? LyricsPalette.original : LyricsPalette.fill))
            .disabled(language == nil)
            .opacity(language == nil ? 0 : 1)
            .accessibilityHidden(language == nil)
            .help(on ? "Masquer la traduction" : "Traduire \(language.map { "de l'\($0.displayName.lowercased())" } ?? "") en français")
            .accessibilityLabel(translating ? "Traduction en cours" : "Traduire en français")
            .accessibilityValue(on ? "Activé" : "Désactivé")
            .accessibilityAddTraits(.isToggle)
            .animation(.snappy(duration: 0.25), value: on)
            .animation(.easeInOut(duration: 0.25), value: language == nil)
        }
    }
}

/// Ouvre / ferme la bibliothèque des sons déjà traduits.
private struct LibraryButton: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let active = app.libraryOpen
        IconButton(symbol: active ? "books.vertical.fill" : "books.vertical",
                   label: active ? "Revenir aux paroles en cours" : "Sons déjà traduits",
                   active: active, resting: true) {
            app.libraryOpen.toggle()
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Réglages et Quitter, dans un menu.
struct AppMenu: View {
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Menu {
            Button("Réglages…") {
                dismiss()            // referme la bulle pour qu'elle ne cache pas les Réglages
                openSettings()
                NSApp.activate()
            }
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button("Quitter MusicTrad") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(LyricsPalette.fill))
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Réglages, Quitter")
        .accessibilityLabel("Plus")
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.16).fill(Color.white.opacity(0.08))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.16))
        .accessibilityHidden(true)
    }
}
