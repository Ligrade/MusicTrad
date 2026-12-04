import SwiftUI

/// Bibliothèque des sons déjà traduits : la liste, puis les paroles du son choisi.
struct LibraryView: View {
    @Environment(AppState.self) private var app
    @State private var entries: [LibraryEntry]?
    @State private var query = ""
    @State private var selected: LibraryEntry?
    @State private var usedBytes: Int64?

    var body: some View {
        ZStack {
            if let selected {
                LibraryDetail(entry: selected) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { self.selected = nil }
                } onDelete: {
                    Task {
                        await app.deleteLibraryTranslation(selected)
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                            entries?.removeAll { $0.id == selected.id }
                            self.selected = nil
                        }
                        usedBytes = await CacheManager.shared.stats().bytes
                    }
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                list
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .clipped()
        .task {
            // Liste lue dans l'index de la bibliothèque (file dédiée, hors du fil principal).
            let loaded = await LibraryIndex.shared.entries()
            withAnimation(.easeOut(duration: 0.2)) { entries = loaded }
            app.refreshLibraryProtection(loaded)
            usedBytes = await CacheManager.shared.stats().bytes
        }
    }

    private var filtered: [LibraryEntry] {
        // Favoris en tête, puis les plus récemment écoutés.
        let all = (entries ?? []).sorted { a, b in
            let fa = app.libraryFavorites.contains(a.id), fb = app.libraryFavorites.contains(b.id)
            return fa != fb ? fa : a.lastUsed > b.lastUsed
        }
        let q = query.trimmingCharacters(in: .whitespaces).normalizedForMatch
        guard !q.isEmpty else { return all }
        return all.filter { "\($0.title) \($0.artist)".normalizedForMatch.contains(q) }
    }

    @ViewBuilder
    private var list: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Sons traduits")
                        .font(.system(size: 26, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    if let entries {
                        Text("\(entries.count)")
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.5))
                            .accessibilityLabel("\(entries.count) sons")
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .accessibilityHidden(true)
                    TextField("Titre ou artiste", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.5))
                            .accessibilityLabel("Effacer la recherche")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.09)))
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 8)

            if entries == nil {
                ProgressView().controlSize(.small).tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                if query.isEmpty {
                    BubbleMessage(symbol: "books.vertical", title: "Rien de traduit pour l'instant",
                                  detail: "Clique sur Traduire pendant un son : il sera gardé ici pour le relire.")
                } else {
                    BubbleMessage(symbol: "magnifyingglass", title: "Aucun résultat",
                                  detail: "Aucun son traduit ne correspond à « \(query) ».")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { entry in
                            LibraryRow(entry: entry, isPlaying: isPlaying(entry),
                                       isFavorite: app.libraryFavorites.contains(entry.id)) {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { selected = entry }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.never)
                .edgeFade(top: 10, bottom: 24)
            }
            StorageInfo(usedBytes: usedBytes)
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 8)
        }
    }

    private func isPlaying(_ entry: LibraryEntry) -> Bool {
        guard let t = app.track else { return false }
        return "\(t.artist) – \(t.title)" == entry.id
    }
}

private struct LibraryRow: View {
    let entry: LibraryEntry
    let isPlaying: Bool
    let isFavorite: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                LibraryArtwork(entry: entry, size: 44)
                    .overlay {
                        if isPlaying {
                            // Son en cours d'écoute.
                            RoundedRectangle(cornerRadius: 44 * 0.18).fill(.black.opacity(0.55))
                            Image(systemName: "waveform")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isPlaying ? LyricsPalette.original : .white)
                        .lineLimit(1)
                    Text(entry.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(LyricsPalette.original)
                }
                Text(entry.pair)
                    .font(.system(size: 10, weight: .bold).width(.expanded))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(hovering ? 0.08 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.title), \(entry.artist)\(isFavorite ? ", favori" : "")\(isPlaying ? ", en lecture" : "")")
        .accessibilityHint("Ouvre les paroles et leur traduction")
        .accessibilityAddTraits(.isButton)
    }
}

/// Paroles et traduction d'un son de la bibliothèque, à relire tranquillement.
private struct LibraryDetail: View {
    let entry: LibraryEntry
    let back: () -> Void
    let onDelete: () -> Void
    @State private var confirmDelete = false
    /// Paroles et traduction, lues dans le cache à l'ouverture du son.
    @State private var content: LibraryContent?
    @State private var missing = false
    @AppStorage(SettingsKey.fontSize) private var fontSize = SettingsDefault.fontSize
    @AppStorage(SettingsKey.showOriginal) private var showOriginal = true
    @AppStorage(SettingsKey.translationScale) private var translationScale = SettingsDefault.translationScale

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackButton(action: back)
                Spacer()
                Text(entry.pair)
                    .font(.system(size: 10, weight: .bold).width(.expanded))
                    .foregroundStyle(.white.opacity(0.45))
                IconButton(symbol: "trash", label: "Supprimer cette traduction", size: 30, resting: true) {
                    confirmDelete = true
                }
                .confirmationDialog("Supprimer la traduction de « \(entry.title) » ?", isPresented: $confirmDelete) {
                    Button("Supprimer", role: .destructive, action: onDelete)
                } message: {
                    Text("Elle disparaît de la liste et sera refaite à la prochaine demande.")
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 24)
            .padding(.top, 10)

            HStack(spacing: 16) {
                LibraryArtwork(entry: entry, size: 72)
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 5)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    Text(entry.artist)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        PlayNowButton(entry: entry)
                        FavoriteLyricsButton(entry: entry)
                    }
                    .padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 4)

            if let content {
                ScrollView {
                    VStack(alignment: .leading, spacing: fontSize * 0.7) {
                        ForEach(content.lyrics.lines) { line in
                            // Pas de « ♪ » animés ici : une pause = un simple espace.
                            if line.isBlank {
                                Color.clear.frame(height: fontSize * 0.4)
                            } else {
                                LineRow(
                                    original: line.text,
                                    translation: content.translation[safe: line.id],
                                    isCurrent: false,
                                    isPast: false,
                                    dimmed: false,
                                    onlyTranslation: !showOriginal,
                                    fontSize: fontSize,
                                    translationScale: translationScale,
                                    blurInactive: false,
                                    sourceIsFrench: entry.sourceIsFrench
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .edgeFade(top: 24, bottom: 48)
                .transition(.opacity)
            } else if missing {
                BubbleMessage(symbol: "text.page.slash", title: "Paroles introuvables",
                              detail: "Elles ont quitté le cache. Écoute le son pour les retrouver.")
            } else {
                // Lecture quasi instantanée : un espace vide plutôt qu'un indicateur qui clignote.
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: entry.id) {
            let loaded = await TranslatedLibrary.content(for: entry)
            withAnimation(.easeOut(duration: 0.15)) {
                content = loaded
                missing = loaded == nil
            }
        }
    }
}

/// Pochette d'un son de la bibliothèque, chargée à la demande (iTunes Search, puis cache disque).
private struct LibraryArtwork: View {
    @Environment(AppState.self) private var app
    let entry: LibraryEntry
    let size: CGFloat
    @State private var image: NSImage?

    /// Pochettes déjà affichées : la page d'un son s'ouvre avec sa pochette, sans clignoter.
    @MainActor static var memory: [String: NSImage] = [:]

    init(entry: LibraryEntry, size: CGFloat) {
        self.entry = entry
        self.size = size
        _image = State(initialValue: Self.memory[entry.id])
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.18).fill(Color.white.opacity(0.08))
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.18))
        .accessibilityHidden(true)
        .task(id: entry.id) {
            guard image == nil else { return }
            let loaded = await app.libraryArtwork(entry)
            if let loaded { Self.memory[entry.id] = loaded }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }
}

/// Capsule rouge « Écouter » : lance le son maintenant dans Musique.
private struct PlayNowButton: View {
    @Environment(AppState.self) private var app
    let entry: LibraryEntry

    var body: some View {
        Button { app.playFromLibrary(entry) } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                Text("Écouter").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 30)
        }
        .buttonStyle(CapsuleStyle(fill: LyricsPalette.original))
        .help("Écouter maintenant dans Musique")
    }
}

/// Retour à la liste.
private struct BackButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                Text("Sons traduits").font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(hovering ? 1 : 0.75))
            .padding(.horizontal, 8)
            .frame(height: 30)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Place restante dans le cache (limite choisie dans les Réglages) et règle de suppression.
private struct StorageInfo: View {
    let usedBytes: Int64?
    // Suivent en direct ce qui est choisi dans Réglages › Cache.
    @AppStorage(SettingsKey.cacheLimitMB) private var limitMB = CacheManager.defaultLimitMB
    @AppStorage(SettingsKey.cacheMaxAgeDays) private var days = CacheManager.defaultMaxAgeDays

    var body: some View {
        let limit = Int64(limitMB > 0 ? limitMB : CacheManager.defaultLimitMB) * 1_000_000
        let age = CacheManager.maxAgeChoices.first { $0.days == days }?.label ?? "\(days) jours"
        VStack(alignment: .leading, spacing: 7) {
            if let usedBytes {
                // Jauge fine, sans boîte : la place prise dans le cache.
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(Color.white.opacity(0.7))
                            .frame(width: max(3, geo.size.width * min(Double(usedBytes) / Double(limit), 1)))
                    }
                }
                .frame(height: 3)
                .accessibilityHidden(true)
                HStack(spacing: 4) {
                    SettingsCacheLink("\(Self.format(max(limit - usedBytes, 0))) libres sur \(Self.format(limit))")
                    Text("·").accessibilityHidden(true)
                    SettingsCacheLink(days == 0 ? "jamais supprimé pour l'âge" : "supprimé après \(age) sans écoute")
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
            }
        }
        .help("Les paroles favorites ne sont jamais supprimées.")
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Cœur à côté du titre : garde ces paroles pour toujours (jamais purgées).
private struct FavoriteLyricsButton: View {
    @Environment(AppState.self) private var app
    let entry: LibraryEntry
    @State private var taps = 0

    var body: some View {
        let on = app.libraryFavorites.contains(entry.id)
        Button {
            taps += 1
            withAnimation(.snappy) { app.toggleLibraryFavorite(entry) }
        } label: {
            Image(systemName: on ? "heart.fill" : "heart")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(on ? LyricsPalette.original : Color.white)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: taps)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(CircleHoverStyle(resting: true))
        .help(on ? "Retirer des favoris" : "Paroles favorites : jamais supprimées")
        .accessibilityLabel("Paroles favorites")
        .accessibilityValue(on ? "Oui" : "Non")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Texte souligné au survol ; un clic ouvre Réglages › Cache (et referme la bulle).
private struct SettingsCacheLink: View {
    let text: String
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inMenuBubble) private var inMenuBubble
    @State private var hovering = false

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .underline(hovering)
            .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.5))
            .onHover { hovering = $0 }
            .onTapGesture {
                UserDefaults.standard.set("cache", forKey: SettingsKey.settingsTab)
                if inMenuBubble { dismiss() }
                openSettings()
                NSApp.activate()
            }
            .pointerStyle(.link)
            .help("Modifier dans Réglages › Cache")
    }
}
