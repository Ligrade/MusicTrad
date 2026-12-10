import SwiftUI
import Translation

/// Paroles avec traduction, ligne en cours mise en avant et défilement automatique.
struct LyricsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKey.fontSize) private var fontSize = SettingsDefault.fontSize
    @AppStorage(SettingsKey.showOriginal) private var showOriginal = true
    @AppStorage(SettingsKey.translationScale) private var translationScale = SettingsDefault.translationScale
    @AppStorage(SettingsKey.blurInactive) private var blurInactive = true

    var body: some View {
        Group {
            if app.libraryOpen {
                LibraryView().transition(.opacity)
            } else {
                content.transition(.opacity)
            }
        }
            .animation(.easeInOut(duration: 0.25), value: app.libraryOpen)
            .animation(.easeInOut(duration: 0.25), value: app.track?.id)
            .animation(.easeInOut(duration: 0.35), value: app.lyricsStatus)
    }

    @ViewBuilder
    private var content: some View {
        switch app.playback {
        case .musicNotRunning:
            BubbleMessage(showsAppIcon: true, title: "Musique est fermée",
                          detail: "Ouvre Musique et lance un morceau : ses paroles s'afficheront ici.") {
                StartButton(title: "Ouvrir Musique", symbol: "arrow.up.forward") { app.openMusic() }
            }
        case .stopped:
            BubbleMessage(symbol: "music.note", title: "Rien en lecture",
                          detail: app.myStationLink == nil
                            ? "Ajoute le lien de ta station dans Réglages › Général pour la lancer d'ici."
                            : nil) {
                HStack(spacing: 10) {
                    if app.myStationLink != nil {
                        StartButton(title: "Ma station", symbol: "dot.radiowaves.left.and.right") { app.openMyStation() }
                        StartButton(title: "Mes likes", symbol: "heart.fill", prominent: false) { app.playFavorites() }
                    } else {
                        StartButton(title: "Mes likes", symbol: "heart.fill") { app.playFavorites() }
                        SettingsLink {
                            Text("Ajouter Ma station")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .frame(height: 36)
                        }
                        .buttonStyle(CapsuleStyle(fill: LyricsPalette.fill))
                    }
                }
            }
        case .notAuthorized:
            BubbleMessage(symbol: "lock", title: "Accès à Musique refusé",
                          detail: "Autorise MusicTrad dans Réglages Système › Confidentialité et sécurité › Automatisation.") {
                StartButton(title: "Ouvrir les réglages", prominent: false) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                }
            }
        case .error(let msg):
            BubbleMessage(symbol: "exclamationmark.triangle", title: "Musique ne répond pas", detail: msg)
        case .playing, .paused:
            lyricsContent
        }
    }

    @ViewBuilder
    private var lyricsContent: some View {
        switch app.lyricsStatus {
        case .idle, .loading:
            LoadingLyrics()
        case .notFound:
            BubbleMessage(symbol: "text.page.slash", title: "Pas de paroles",
                          detail: app.pasteError
                            ?? "Aucune source n'a de paroles pour ce morceau. Copie-les ailleurs, puis colle-les ici.") {
                StartButton(title: "Coller les paroles", symbol: "doc.on.clipboard") { app.pasteLyrics() }
            }
        case .failed(let msg):
            BubbleMessage(symbol: "wifi.exclamationmark", title: "Paroles indisponibles", detail: msg)
        case .loaded(let lyrics) where lyrics.isInstrumental:
            BubbleMessage(symbol: "pianokeys", title: "Instrumental", detail: "Pas de paroles sur ce morceau.")
        case .loaded(let lyrics):
            lines(app.tapPreview ?? lyrics)   // synchro à la main : défile en direct
                .overlay(alignment: .top) { TranslationBanner().padding(.top, 4) }
                .id(app.track?.id)
                .transition(.opacity)
        }
    }

    private func lines(_ lyrics: Lyrics) -> some View {
        let current = app.currentLineIndex
        let translations = app.tapSyncActive ? nil : app.translations   // synchro à la main : paroles seules
        let onlyTranslation = !showOriginal && translations != nil

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: fontSize * 0.78) {
                    ForEach(lyrics.lines) { line in
                        LineRow(
                            original: line.text,
                            translation: translations?[safe: line.id],
                            isCurrent: line.id == current,
                            isPast: lyrics.isSynced && current.map { line.id < $0 } == true,
                            dimmed: lyrics.isSynced && current != nil,
                            distance: current.map { abs(line.id - $0) } ?? 0,
                            onlyTranslation: onlyTranslation,
                            fontSize: fontSize,
                            translationScale: translationScale,
                            blurInactive: blurInactive,
                            sourceIsFrench: app.sourceLanguage?.isFrench == true,
                            onTap: line.time == nil ? nil : { app.seek(to: line) }
                        )
                        .id(line.id)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 56)
                .padding(.bottom, 220)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .edgeFade(top: 60, bottom: 64)
            .onChange(of: current) { _, new in
                guard let new else { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.75, dampingFraction: 0.92)) {
                    proxy.scrollTo(new, anchor: UnitPoint(x: 0, y: 0.32))
                }
            }
            .onAppear {
                if let current { proxy.scrollTo(current, anchor: UnitPoint(x: 0, y: 0.32)) }
            }
        }
    }
}

/// Recherche des paroles : une petite roue et une phrase, posées là où la première ligne apparaîtra.
private struct LoadingLyrics: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(.white)
            Text("Recherche des paroles")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Une ligne de paroles. La graisse ne change jamais : la mise en avant passe par
/// l'opacité, l'échelle et le flou, qui ne modifient pas la mise en page (pas de saut de ligne).
/// Plus une ligne est loin de la ligne chantée, plus elle est floue, comme dans Musique.
struct LineRow: View {
    let original: String
    let translation: String?
    let isCurrent: Bool
    let isPast: Bool
    let dimmed: Bool
    /// Écart (en lignes) avec la ligne chantée : règle le flou.
    var distance = 0
    let onlyTranslation: Bool
    let fontSize: Double
    let translationScale: Double
    let blurInactive: Bool
    /// Chanson en français : le français reste blanc et la traduction anglaise passe en rouge.
    var sourceIsFrench = false
    /// Paroles synchronisées : un clic replace Musique au début de la ligne.
    var onTap: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    private var hasTranslation: Bool {
        guard let translation else { return false }
        return !translation.isEmpty && translation != original
    }

    private var isBreak: Bool { original.trimmingCharacters(in: .whitespaces).isEmpty }

    private var inactive: Bool { dimmed && !isCurrent }

    private var lineOpacity: Double {
        guard inactive else { return 1 }
        if hovering { return 0.8 }
        if contrast == .increased { return isPast ? 0.55 : 0.68 }
        return isPast ? 0.3 : 0.5
    }

    private var blurRadius: Double {
        guard inactive, blurInactive, !reduceMotion, contrast != .increased, !hovering else { return 0 }
        // Au-delà de 2 lignes le flou ne change plus : seules les lignes proches s'animent.
        return Double(min(distance, 2)) * 0.4
    }

    var body: some View {
        Group {
            if isBreak {
                BreakRow(isCurrent: isCurrent, fontSize: fontSize)
            } else {
                // Règle de couleur : le français en blanc, l'autre langue en rouge.
                let originalColor = sourceIsFrench ? LyricsPalette.translation : LyricsPalette.original
                let translationColor = sourceIsFrench ? LyricsPalette.original : LyricsPalette.translation
                VStack(alignment: .leading, spacing: fontSize * 0.14) {
                    if onlyTranslation, hasTranslation, let translation {
                        Text(translation)
                            .font(.system(size: fontSize, weight: .bold))
                            .foregroundStyle(translationColor)
                    } else {
                        Text(original)
                            .font(.system(size: fontSize, weight: .bold))
                            .foregroundStyle(originalColor)
                        if hasTranslation, let translation {
                            Text(translation)
                                .font(.system(size: fontSize * translationScale, weight: .semibold))
                                .foregroundStyle(translationColor.opacity(0.92))
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                        }
                    }
                }
                .lineSpacing(fontSize * 0.04)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(lineOpacity)
        .blur(radius: blurRadius)
        .scaleEffect(inactive && !reduceMotion ? 0.965 : 1, anchor: .leading)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.86), value: isCurrent)
        .animation(.easeOut(duration: 0.4), value: hasTranslation)
        .contentShape(.rect)
        .onTapGesture { onTap?() }
        .onHover { hovering = onTap != nil && inactive && $0 }
        .pointerStyle(onTap == nil ? nil : .link)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityAddTraits(onTap != nil ? .isButton : [])
        .accessibilityHint(onTap != nil ? "Reprendre la lecture à cette ligne" : "")
        .accessibilityAction { onTap?() }
        .accessibilityHidden(isBreak && !isCurrent)
    }

    private var accessibilityText: String {
        if isBreak { return "Passage instrumental" }
        if onlyTranslation, hasTranslation, let translation { return translation }
        if hasTranslation, let translation { return "\(original). Traduction : \(translation)" }
        return original
    }
}

/// Passage instrumental : trois points qui s'allument l'un après l'autre au fil du solo
/// (comme dans Musique), respirent doucement, puis grossissent et s'effacent juste avant la reprise du chant.
private struct BreakRow: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isCurrent: Bool
    let fontSize: Double
    @State private var breathing = false

    var body: some View {
        let progress = isCurrent ? app.breakProgress : 0
        // Dernier dixième : les points grossissent puis disparaissent.
        let ending = min(max((progress - 0.9) / 0.1, 0), 1)
        let dot = fontSize * 0.36
        HStack(spacing: dot * 0.62) {
            ForEach(0..<3, id: \.self) { i in
                let fill = isCurrent ? min(max(progress * 3 - Double(i), 0), 1) : 0
                Circle()
                    .fill(Color.white)
                    .frame(width: dot, height: dot)
                    .opacity(isCurrent ? 0.28 + 0.72 * fill : 0.5)
            }
        }
        .frame(height: fontSize * 1.2, alignment: .center)
        // Respiration seulement sur le passage en cours et bulle ouverte (une animation infinie coûte du CPU).
        .scaleEffect(breathing ? 1.1 : 1, anchor: .leading)
        .animation(breathing ? .easeInOut(duration: 1.5).repeatForever() : .easeOut(duration: 0.3), value: breathing)
        .onAppear { breathing = shouldBreathe }
        .onChange(of: shouldBreathe) { _, now in breathing = now }
        .scaleEffect(1 + 0.3 * ending, anchor: .leading)
        .opacity(1 - ending)
        .animation(.easeOut(duration: 0.25), value: progress)
    }

    private var shouldBreathe: Bool { isCurrent && app.isOnScreen && !reduceMotion }
}

/// État de la traduction au-dessus des paroles (recalage, langue à télécharger, erreur), en surimpression :
/// les paroles ne bougent pas quand il apparaît. Toujours monté, pour porter la tâche de téléchargement.
private struct TranslationBanner: View {
    @Environment(AppState.self) private var app
    @State private var downloadConfig: TranslationSession.Configuration?

    var body: some View {
        Group {
            if app.tapSyncActive {
                banner {
                    if app.tapWaiting {
                        Image(systemName: "pause.fill").foregroundStyle(LyricsPalette.original)
                        Text("Au début : B si intro instrumentale, Espace si ça chante")
                    } else if let next = app.tapNextLine {
                        Text("\(app.tapDone + 1)/\(app.tapLines.count)").monospacedDigit().foregroundStyle(.white.opacity(0.6))
                        Text("« \(next) »").truncationMode(.tail).frame(maxWidth: 220, alignment: .leading)
                    } else {
                        Image(systemName: "checkmark").foregroundStyle(LyricsPalette.original)
                        Text("Fini : B si instrumental, validé à la fin du morceau")
                        Button("Valider") { app.validateTapSync() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    Button { app.tapUndo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.plain)
                        .disabled(app.tapWaiting || (app.tapMarks?.count ?? 0) <= 1)
                        .keyboardShortcut(",", modifiers: [])
                        .help(", : annuler le dernier repère et revenir en arrière")
                    Button { app.tapBreak() } label: {
                        Text("♪ B")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                    }
                    .buttonStyle(CapsuleStyle(fill: LyricsPalette.fill))
                    .keyboardShortcut("b", modifiers: [])
                    .help("B : passage instrumental à partir de maintenant")
                    Button { app.tapNext() } label: {
                        Text("Ligne ␣")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                    }
                    .buttonStyle(CapsuleStyle(fill: LyricsPalette.original))
                    .keyboardShortcut(.space, modifiers: [])
                    .help("Espace : cette ligne commence maintenant")
                    Button { app.resetTapSync() } label: { Image(systemName: "backward.end.fill") }
                        .buttonStyle(.plain)
                        .disabled(app.tapWaiting)
                        .help("Recommencer : tout effacer et revenir au début du morceau")
                    Button { app.cancelTapSync() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help("Annuler la synchro")
                }
            } else if app.calibrating {
                banner {
                    Image(systemName: "scope").foregroundStyle(LyricsPalette.original)
                    Text("Clique sur la ligne chantée en ce moment")
                    Button { app.cancelCalibration() } label: {
                        Text("Annuler")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11)
                            .frame(height: 24)
                    }
                    .buttonStyle(CapsuleStyle(fill: LyricsPalette.fill))
                }
            } else {
                switch app.translationStatus {
                case .needsDownload(let lang, let target):
                    banner {
                        Image(systemName: "arrow.down.circle")
                        Text("Langue « \(lang.displayName) » à télécharger")
                        Button("Télécharger") { downloadConfig = .init(source: lang, target: target) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                case .failed(let msg):
                    banner {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(msg)
                    }
                case .idle, .done, .alreadyFrench, .translating, .partial:   // l'avancement est sur le bouton Traduire
                    Color.clear.frame(height: 0)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.calibrating)
        .animation(.easeOut(duration: 0.2), value: app.tapSyncActive)
        .translationTask(downloadConfig) { session in
            // La session n'est utilisée qu'ici : pas de partage réel entre threads.
            nonisolated(unsafe) let session = session
            try? await session.prepareTranslation()
            downloadConfig = nil
            app.retranslate()
        }
    }

    private func banner<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 9) { content() }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(height: 34)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .transition(.opacity.combined(with: .offset(y: -6)))
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
