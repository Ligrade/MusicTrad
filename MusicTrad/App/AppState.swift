import AppKit
import Foundation
import Observation
import OSLog

/// Coordonne lecteur → paroles → traduction.
/// Le travail lui-même est ailleurs : horloge de lecture (PlaybackClock), paroles (LyricsStore),
/// traductions (TranslationStore). AppState garde l'état affiché et décide quoi charger et quand.
///
/// Tout ne tourne que bulle ouverte : à la fermeture, plus de lecture de Musique, d'horloge,
/// de requête réseau ni de chargement. L'app ne consomme alors rien.
@Observable
final class AppState {
    private(set) var playback: PlaybackState = .musicNotRunning
    private(set) var lyricsStatus: LyricsStatus = .idle
    private(set) var translationStatus: TranslationStatus = .idle
    private(set) var sourceLanguage: Locale.Language?
    private(set) var artwork: NSImage? {
        didSet { artworkBackdrop = artwork.flatMap(ArtworkBackdrop.make(from:)) }
    }
    /// Pochette réduite et floutée pour les fonds « couleur de l'album » (voir ArtworkBackdrop).
    private(set) var artworkBackdrop: NSImage?
    /// Morceau auquel appartient la pochette affichée : la pochette ne change (et ne s'anime)
    /// qu'une fois la nouvelle chargée, pour qu'elle prenne directement la place de l'ancienne.
    private(set) var artworkID: String?
    /// Sens de l'animation de la pochette : vrai après ⏮ (arrive par la gauche).
    private(set) var artworkFromLeading = false
    /// Valeur affichée tout de suite après un clic, en attendant que Musique la confirme.
    private var favoriteOverride: (id: String, value: Bool)?
    private(set) var favoriteError: String?

    private let monitor = MusicPlayerMonitor()
    private let lyricsStore = LyricsStore()
    private let translationStore = TranslationStore()
    private var currentTrackID: String?
    private var loadTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private let artworkService: ArtworkService
    @ObservationIgnored private var protectionSignature: String?
    /// Dernier nettoyage du cache (fait à l'ouverture de la bulle, au plus une fois par jour).
    @ObservationIgnored private var lastPrune: Date?
    private static let log = Logger(subsystem: "fr.dynamicagence.MusicTrad", category: "app")

    var track: TrackInfo? { playback.track }

    var lyrics: Lyrics? {
        if case .loaded(let l) = lyricsStatus { return l }
        return nil
    }

    var translations: [String]? {
        switch translationStatus {
        case .done(let t), .partial(let t): return t
        default: return nil
        }
    }

    init() {
        artworkService = ArtworkService(runner: monitor.runner)
        monitor.onUpdate = { [weak self] state in self?.handle(state) }
        Self.removeObsoleteDefaults()
    }

    // MARK: Bulle ouverte / fermée

    /// La bulle est à l'écran : Musique est suivie. Fermée : rien ne tourne.
    private(set) var isOnScreen = false

    /// Ouverture de la bulle : lecture immédiate de Musique, puis toutes les 0,5 s.
    func viewAppeared() {
        guard !isOnScreen else { return }
        isOnScreen = true
        Self.log.notice("Bulle ouverte : suivi de Musique démarré")
        monitor.start()
        startTicker()
        pruneCacheIfDue()
    }

    /// Fermeture de la bulle : tout s'arrête (lecture de Musique, horloge, chargements, traduction).
    func viewDisappeared() {
        guard isOnScreen else { return }
        isOnScreen = false
        monitor.stop()
        ticker?.cancel(); ticker = nil
        loadTask?.cancel(); loadTask = nil
        artworkTask?.cancel(); artworkTask = nil
        versionTask?.cancel(); versionTask = nil
        searchingVersion = false
        artworkFromLeading = false
        clock = PlaybackClock()
        resetTranslationChoice()
        // Traduction finie : gardée pour la réouverture. Traduction en route : coupée, à redemander.
        if case .done = translationStatus {} else { translationStatus = .idle }
        calibrating = false
        libraryOpen = false   // à la réouverture : directement les paroles en direct
        Self.log.notice("Bulle fermée : suivi de Musique arrêté")
    }

    /// Ligne chantée, recalculée 20 fois par seconde à partir d'une horloge locale
    /// (Musique n'est interrogée que toutes les 0,5 s). Légère avance réglable.
    private(set) var currentLineIndex: Int?

    /// Position de lecture estimée entre deux lectures de Musique.
    @ObservationIgnored private var clock = PlaybackClock()
    @ObservationIgnored private var ticker: Task<Void, Never>?

    /// Position estimée maintenant : dernière position lue + temps écoulé depuis.
    private var livePosition: TimeInterval { clock.position }

    /// Avancement (0 → 1) du passage instrumental en cours, pour l'animation ♪♪♪.
    private(set) var breakProgress: Double = 0

    private func refreshCurrentLine() {
        // Synchro à la main : les repères sont notés sans le décalage du morceau.
        let shown = tapPreview ?? lyrics
        let position = livePosition + Preferences.syncOffset + (tapSyncActive ? 0 : songOffset)
        let index = shown?.lineIndex(at: position)
        if index != currentLineIndex { currentLineIndex = index }
        if let index, let lines = shown?.lines, lines[index].isBlank, let start = lines[index].time,
           index + 1 < lines.count, let end = lines[index + 1].time, end > start {
            let p = min(max((position - start) / (end - start), 0), 1)
            if abs(p - breakProgress) >= 0.01 { breakProgress = p }
        } else if breakProgress != 0 {
            breakProgress = 0
        }
    }

    /// Horloge locale des paroles (bulle ouverte seulement) : 50 ms en lecture synchronisée, 500 ms sinon.
    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.refreshCurrentLine()
                if self.tapComplete, let t = self.track, t.duration > 0,
                   self.livePosition >= t.duration - 0.5 { self.validateTapSync() }
                let fast = self.playback.isPlaying && (self.lyrics?.isSynced == true || self.tapSyncActive)
                try? await Task.sleep(for: .milliseconds(fast ? 50 : 500))
            }
        }
    }

    /// Nettoyage du cache à l'ouverture de la bulle, au plus une fois par jour (aucune tâche de fond).
    private func pruneCacheIfDue() {
        if let lastPrune, Date.now.timeIntervalSince(lastPrune) < 24 * 3600 { return }
        lastPrune = .now
        Task {
            _ = await CacheManager.shared.prune(limitMB: Preferences.cacheLimitMB,
                                                maxAgeDays: Preferences.cacheMaxAgeDays)
        }
    }

    /// Réglages des versions précédentes (mini lecteur, mode éco, traduction auto…) : effacés.
    private static func removeObsoleteDefaults() {
        let keys = ["ecoMode", "ecoAtLaunch", "autoEcoMinutes", "bubbleCompact", "autoTranslate",
                    "prefetchNext", "onboardingSeen", "animatedArtwork", "floatingWindowEnabled",
                    "openWindowAtLaunch", "translationHidden", "frenchToEnglish"]
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
    }

    // MARK: AirPlay

    private(set) var airPlayDevices: [AirPlayDevice] = []
    /// Vrai si le son part ailleurs que sur le Mac (icône AirPlay colorée).
    var airPlayActive: Bool { airPlayDevices.contains { $0.selected && !$0.isComputer } }

    func refreshAirPlay() {
        Task { airPlayDevices = await monitor.runner.airPlayDevices() }
    }

    /// Clic sur une sortie : elle seule. Avec `addToGroup`, on l'ajoute ou la retire du groupe.
    func selectAirPlay(_ device: AirPlayDevice, addToGroup: Bool = false) {
        Task {
            if addToGroup {
                // On garde toujours au moins une sortie.
                if device.selected, airPlayDevices.filter(\.selected).count <= 1 { return }
                await monitor.runner.selectAirPlay(device.name, exclusive: false, selected: !device.selected)
            } else {
                await monitor.runner.selectAirPlay(device.name, exclusive: true)
            }
            airPlayDevices = await monitor.runner.airPlayDevices()
        }
    }

    // MARK: Lancer Musique

    /// Musique fermée : bouton « Ouvrir Musique ».
    func openMusic() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Music.app"),
                                           configuration: NSWorkspace.OpenConfiguration())
    }

    /// Lien de « Ma station » collé dans les Réglages (Musique ne permet pas de la lancer par script).
    var myStationLink: URL? {
        guard let raw = UserDefaults.standard.string(forKey: SettingsKey.myStationURL)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              raw.contains("music.apple.com"), raw.contains("/station/") else { return nil }
        return URL(string: raw.replacingOccurrences(of: "https://", with: "music://"))
    }

    /// Rien en lecture : ouvre « Ma station » grâce au lien enregistré dans les Réglages
    /// (Musique ne donne aucun autre moyen d'atteindre la station personnelle).
    func openMyStation() {
        guard let link = myStationLink else { return }
        NSWorkspace.shared.open(link)
    }

    /// Rien en lecture : lance les morceaux likés.
    func playFavorites() {
        Task { await monitor.runner.playFavorites() }
    }

    // MARK: Bibliothèque

    /// Bibliothèque des sons déjà traduits (pilule disque dur) : remplace les paroles par la liste.
    var libraryOpen = false

    /// Paroles favorites de la bibliothèque (« Artiste – Titre ») : jamais supprimées par le nettoyage du cache.
    private(set) var libraryFavorites = Set(UserDefaults.standard.stringArray(forKey: SettingsKey.libraryFavorites) ?? [])

    private func saveLibraryFavorites() {
        UserDefaults.standard.set(Array(libraryFavorites).sorted(), forKey: SettingsKey.libraryFavorites)
    }

    func toggleLibraryFavorite(_ entry: LibraryEntry) {
        let on = !libraryFavorites.contains(entry.id)
        if on { libraryFavorites.insert(entry.id) } else { libraryFavorites.remove(entry.id) }
        saveLibraryFavorites()
        CacheManager.shared.setProtected(on, song: "library|\(entry.id)", files: entry.files)
    }

    /// Son en cours dans les paroles favorites (cœur à côté de l'étoile) ?
    var currentLyricsFavorited: Bool {
        guard let track else { return false }
        return libraryFavorites.contains("\(track.artist) – \(track.title)")
    }

    /// Cœur : garde pour toujours les paroles, la traduction et la pochette du son en cours.
    func toggleCurrentLyricsFavorite() {
        guard let track, let lyrics, !lyrics.isInstrumental else { return }
        let id = "\(track.artist) – \(track.title)"
        let on = !libraryFavorites.contains(id)
        if on { libraryFavorites.insert(id) } else { libraryFavorites.remove(id) }
        saveLibraryFavorites()
        let keys = [LyricsStore.key(for: track), TranslationStore.key(track, lyrics, engine),
                    "\(track.artist)|\(track.album)", "library|\(track.artist)|\(track.title)"]
        CacheManager.shared.setProtected(on, song: "library|\(id)", files: keys.map(DiskCache.fileName(for:)))
    }

    /// Poubelle de la bibliothèque : supprime la traduction de ce son (et le retire des favoris).
    /// Elle sera refaite à la prochaine demande.
    func deleteLibraryTranslation(_ entry: LibraryEntry) async {
        if libraryFavorites.remove(entry.id) != nil {
            saveLibraryFavorites()
            CacheManager.shared.setProtected(false, song: "library|\(entry.id)", files: [])
        }
        await CacheManager.shared.removeTranslations(entry.translationFiles)
    }

    /// Remet à jour la protection des favoris (les fichiers changent si un son est retraduit).
    func refreshLibraryProtection(_ entries: [LibraryEntry]) {
        for entry in entries where libraryFavorites.contains(entry.id) {
            CacheManager.shared.setProtected(true, song: "library|\(entry.id)", files: entry.files)
        }
    }

    /// Pochette d'un son de la bibliothèque des traductions.
    func libraryArtwork(_ entry: LibraryEntry) async -> NSImage? {
        await artworkService.libraryArtwork(artist: entry.artist, title: entry.title, album: entry.album).flatMap(NSImage.init(data:))
    }

    /// Bibliothèque : lance le son tout de suite et revient aux paroles en direct.
    /// S'il n'est pas dans la bibliothèque Musique, ouvre sa page Apple Music.
    func playFromLibrary(_ entry: LibraryEntry) {
        libraryOpen = false   // retour immédiat aux paroles en direct
        Task {
            if await monitor.runner.play(title: entry.title, artist: entry.artist) {
                return
            } else if let url = await artworkService.songURL(artist: entry.artist, title: entry.title) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: Liens vers Musique

    /// Clic sur l'artiste : ouvre sa page dans Musique.
    func openArtist() {
        guard let track else { return }
        Task {
            if let url = await artworkService.artistURL(for: track), NSWorkspace.shared.open(url) { return }
            await monitor.runner.revealCurrentTrack()
        }
    }

    /// Clic sur la pochette : ouvre l'album dans Musique.
    func openAlbum() {
        guard let track else { return }
        Task {
            if let url = await artworkService.albumURL(for: track), NSWorkspace.shared.open(url) { return }
            await monitor.runner.revealCurrentTrack()
        }
    }

    // MARK: Lecture

    func send(_ command: PlayerCommand) {
        // Le sens est fixé AVANT le changement de pochette : l'ancienne pochette doit déjà
        // porter la bonne transition au moment où elle sort.
        if command == .previous { artworkFromLeading = true }
        if command == .next { artworkFromLeading = false }
        monitor.send(command)
    }

    /// Mode « recaler » : le prochain clic sur une ligne indique ce qu'on entend en ce moment.
    private(set) var calibrating = false

    func startCalibration() { calibrating = true }
    func cancelCalibration() { calibrating = false }

    /// Clic sur une ligne : Musique repart au début de ce passage
    /// (ou, en mode recalage, la ligne devient celle chantée maintenant).
    func seek(to line: LyricLine) {
        guard !tapSyncActive else { return }   // synchro à la main en cours : pas de saut
        guard let time = line.time, track != nil else { return }
        if calibrating {
            calibrating = false
            setSongOffset(time - livePosition - Preferences.syncOffset + 0.05)
            refreshCurrentLine()
            return
        }
        let target = max(0, time - songOffset)
        clock.jump(to: target)
        refreshCurrentLine()
        monitor.seek(to: target)
    }

    // MARK: Favoris de Musique

    /// Les titres favoris gardent paroles, traduction et pochette même quand le cache est plein.
    private func updateFavoriteProtection() {
        guard let track, let lyrics else { return }
        let favorite = isFavorited
        let translationKey = TranslationStore.key(track, lyrics, engine)
        let lyricsKey = LyricsStore.key(for: track)
        let signature = "\(track.id)|\(favorite)|\(translationKey)|\(translations != nil)"
        guard signature != protectionSignature else { return }
        protectionSignature = signature
        CacheManager.shared.setProtected(favorite, song: lyricsKey,
                                         cacheKeys: [lyricsKey, translationKey, "\(track.artist)|\(track.album)"])
    }

    var isFavorited: Bool {
        guard let track else { return false }
        if let o = favoriteOverride, o.id == track.id { return o.value }
        return track.isFavorited
    }

    func toggleFavorite() {
        guard let track else { return }
        let newValue = !isFavorited
        favoriteOverride = (track.id, newValue)
        favoriteError = nil
        Task {
            if let error = await monitor.runner.setFavorited(newValue) {
                favoriteOverride = nil
                favoriteError = "Impossible de modifier le favori : \(error)"
                try? await Task.sleep(for: .seconds(4))
                favoriteError = nil
            }
        }
    }

    // MARK: Suivi de Musique

    private func handle(_ state: PlaybackState) {
        guard isOnScreen else { return }   // lecture partie juste avant la fermeture de la bulle
        clock.update(with: state, sameTrack: state.track?.id == currentTrackID)
        if state.withoutPosition != playback.withoutPosition { playback = state }
        if let o = favoriteOverride, state.track?.id != o.id || state.track?.isFavorited == o.value {
            favoriteOverride = nil   // Musique a confirmé (ou le morceau a changé)
        }
        defer { updateFavoriteProtection() }
        let id = state.track?.id
        guard id != currentTrackID else {
            resumeLoadsIfNeeded()
            return
        }
        validateTapSyncAtEnd()
        currentTrackID = id
        loadTask?.cancel()
        lyricsStatus = .idle
        translationStatus = .idle
        sourceLanguage = nil
        versions = []
        versionInfo = nil
        pasteError = nil
        cancelTapSync()
        calibrating = false
        resetTranslationChoice()
        songOffset = state.track.map(LyricsStore.savedOffset(for:)) ?? 0
        artworkTask?.cancel()
        if let track = state.track {
            loadTask = Task { await load(track) }
            loadArtwork(track)
        } else {
            artwork = nil
            artworkID = nil
        }
    }

    /// Bulle rouverte sur le même morceau : reprend ce que la fermeture a coupé
    /// (paroles en cours de chargement, pochette pas encore arrivée).
    private func resumeLoadsIfNeeded() {
        guard let track else { return }
        if loadTask == nil, lyricsStatus == .idle || lyricsStatus == .loading {
            loadTask = Task { await load(track) }
        }
        if artworkTask == nil, artworkID != track.id { loadArtwork(track) }
    }

    private func loadArtwork(_ track: TrackInfo) {
        artworkTask = Task {
            let data = await artworkService.artwork(for: track)
            guard !Task.isCancelled, currentTrackID == track.id else { return }
            artwork = data.flatMap(NSImage.init(data:))
            artworkID = track.id
            // Après l'animation, retour au sens normal (enchaînement auto = par la droite).
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { artworkFromLeading = false }
        }
    }

    // MARK: Paroles

    private func load(_ track: TrackInfo) async {
        if let cached = lyricsStore.cached(track) {
            lyricsStatus = .loaded(cached)
            await refreshIfDoubtful(cached, track: track)
            guard !Task.isCancelled else { return }
        } else {
            lyricsStatus = .loading
            do {
                let result = try await lyricsStore.fetch(track)
                guard !Task.isCancelled else { return }
                guard let result else { lyricsStatus = .notFound; return }
                lyricsStatus = .loaded(result)
            } catch {
                guard !Task.isCancelled else { return }
                lyricsStatus = .failed(error.localizedDescription)
                return
            }
        }
        await translate(track)
    }

    /// Paroles en cache douteuses : une fois par session, on regarde si LRCLIB a mieux
    /// et on l'affiche si le morceau est toujours celui en cours.
    private func refreshIfDoubtful(_ cached: Lyrics, track: TrackInfo) async {
        guard let fresh = await lyricsStore.betterVersionIfDoubtful(cached, track: track),
              !Task.isCancelled, currentTrackID == track.id else { return }
        lyricsStore.replace(fresh, for: track)
        lyricsStatus = .loaded(fresh)
    }

    // MARK: Vérification de la synchro

    /// Le timing des paroles colle-t-il à la durée du morceau ?
    var syncCheck: SyncCheck? {
        guard let track, let lyrics, !lyrics.isInstrumental else { return nil }
        return lyrics.syncCheck(duration: track.duration)
    }

    /// Décalage propre au morceau en cours (s'ajoute au réglage général).
    private(set) var songOffset: Double = 0
    private(set) var searchingVersion = false
    /// « version 2 sur 5 » après avoir essayé une autre version.
    private(set) var versionInfo: (index: Int, count: Int)?
    @ObservationIgnored private var versions: [Lyrics] = []
    @ObservationIgnored private var versionTask: Task<Void, Never>?

    func setSongOffset(_ value: Double) {
        guard let track else { return }
        songOffset = (value * 10).rounded() / 10
        LyricsStore.saveOffset(songOffset, for: track)
    }

    /// Passe à la version suivante des paroles sur LRCLIB (album, radio edit, live…).
    func tryOtherVersion() {
        guard let track, let current = lyrics, !searchingVersion else { return }
        searchingVersion = true
        versionTask = Task {
            defer { if !Task.isCancelled { searchingVersion = false } }
            if versions.isEmpty {
                versions = await lyricsStore.allVersions(for: track)
            }
            guard !Task.isCancelled, isOnScreen, currentTrackID == track.id, !versions.isEmpty else { return }
            let start = versions.firstIndex { $0.fullText == current.fullText } ?? -1
            let next = (start + 1) % versions.count
            let chosen = versions[next]
            versionInfo = (next + 1, versions.count)
            guard chosen.fullText != current.fullText else { return }
            lyricsStore.replace(chosen, for: track, userChosen: true)
            lyricsStatus = .loaded(chosen)
            retranslate()
        }
    }

    // MARK: Synchro ligne par ligne

    /// Repère noté pendant la synchro : début d'une ligne chantée, ou d'un passage instrumental (♪).
    struct TapMark: Equatable {
        let time: TimeInterval
        let isBreak: Bool
    }

    /// Repères notés, dans l'ordre (nil : mode inactif). Vide : morceau en pause au début, en attente du premier signal.
    private(set) var tapMarks: [TapMark]?
    /// Lignes chantées à caler (sans les passages instrumentaux), figées au lancement du mode.
    private(set) var tapLines: [String] = []
    /// Morceau en cours de synchro (playback est déjà passé au suivant quand on valide en fin de morceau).
    @ObservationIgnored private var tapTrack: TrackInfo?

    var tapSyncActive: Bool { tapMarks != nil }
    var tapWaiting: Bool { tapMarks?.isEmpty == true }
    /// Nombre de lignes chantées déjà calées.
    var tapDone: Int { tapMarks?.filter { !$0.isBreak }.count ?? 0 }

    /// Prochaine ligne à caler, ou nil si le mode est inactif.
    var tapNextLine: String? {
        guard tapSyncActive, tapDone < tapLines.count else { return nil }
        return tapLines[tapDone]
    }

    /// Remet le morceau au début, en pause : le premier signal (B ou Espace) lance la lecture.
    func startTapSync() {
        guard let lyrics, !lyrics.isInstrumental else { return }
        let lines = lyrics.lines.filter { !$0.isBlank }.map(\.text)
        guard lines.count >= 2 else { return }
        calibrating = false
        tapLines = lines
        tapTrack = track
        tapMarks = []
        if playback.isPlaying { monitor.send(.playPause) }
        clock.jump(to: 0)
        refreshCurrentLine()
        monitor.seek(to: 0)
    }

    /// Espace : la ligne suivante commence maintenant.
    func tapNext() { tap(isBreak: false) }

    /// B : passage instrumental maintenant (les ♪♪♪ jusqu'à la ligne suivante).
    func tapBreak() { tap(isBreak: true) }

    private func tap(isBreak: Bool) {
        // Toutes les lignes calées : seul B reste possible (instrumental de fin).
        guard var marks = tapMarks, tapDone < tapLines.count || isBreak else { return }
        let time: TimeInterval
        if marks.isEmpty {
            // Premier signal : la lecture part du début, ce repère est à 0.
            time = 0
            clock.jump(to: 0)
            monitor.send(.playPause)   // startTapSync a mis en pause (l'état lu peut avoir 0,5 s de retard)
        } else {
            let now = max(0, livePosition + Preferences.syncOffset)
            time = max(now, marks.last!.time + 0.1)   // toujours dans l'ordre
        }
        if isBreak, marks.last?.isBreak == true { return }   // deux pauses de suite : une suffit
        marks.append(TapMark(time: time, isBreak: isBreak))
        tapMarks = marks
        refreshCurrentLine()
    }

    /// Paroles affichées pendant la synchro : lignes déjà calées avec leur temps (elles défilent en direct),
    /// puis les lignes restantes, sans temps.
    var tapPreview: Lyrics? {
        guard let marks = tapMarks else { return nil }
        var lines: [LyricLine] = []
        var next = 0
        for mark in marks {
            let text = mark.isBreak ? "" : tapLines[next]
            if !mark.isBreak { next += 1 }
            lines.append(LyricLine(id: lines.count, time: mark.time, text: text))
        }
        for text in tapLines[next...] { lines.append(LyricLine(id: lines.count, time: nil, text: text)) }
        return Lyrics(lines: lines, isSynced: true, isInstrumental: false)
    }

    /// Recommence la synchro de zéro : repères effacés, morceau au début en pause.
    func resetTapSync() {
        guard tapSyncActive else { return }
        tapMarks = []
        if playback.isPlaying { monitor.send(.playPause) }
        clock.jump(to: 0)
        refreshCurrentLine()
        monitor.seek(to: 0)
    }

    func tapUndo() {
        guard var marks = tapMarks, marks.count > 1 else { return }   // le départ à 0 reste
        marks.removeLast()
        tapMarks = marks
        // La musique revient au début du repère précédent : on réentend la fin et on recale celui annulé.
        let target = max(0, marks.last!.time - Preferences.syncOffset)
        clock.jump(to: target)
        refreshCurrentLine()
        monitor.seek(to: target)
    }

    func cancelTapSync() {
        tapMarks = nil
        tapLines = []
        tapTrack = nil
    }

    /// Toutes les lignes sont calées (il ne reste que l'instrumental de fin éventuel).
    var tapComplete: Bool { tapSyncActive && tapDone == tapLines.count }

    /// Validation à la main (bouton), sinon automatique à la fin du morceau.
    func validateTapSync() {
        guard tapComplete, let tapTrack, let marks = tapMarks else { return }
        finishTapSync(marks, track: tapTrack)
    }

    /// Fin du morceau (dernières secondes, morceau suivant ou arrêt) : la synchro complète est validée.
    private func validateTapSyncAtEnd() {
        guard tapComplete, let tapTrack, let marks = tapMarks else { return }
        finishTapSync(marks, track: tapTrack)
    }

    /// Paroles synchronisées gardées comme version choisie à la main.
    private func finishTapSync(_ marks: [TapMark], track: TrackInfo) {
        var next = 0
        let lines = marks.enumerated().map { i, mark -> LyricLine in
            if mark.isBreak { return LyricLine(id: i, time: mark.time, text: "") }
            defer { next += 1 }
            return LyricLine(id: i, time: mark.time, text: tapLines[next])
        }
        let synced = Lyrics(lines: lines, isSynced: true, isInstrumental: false,
                            source: "synchronisées à la main", revision: Lyrics.currentRevision).withInstrumentalBreaks()
        cancelTapSync()
        LyricsStore.saveOffset(0, for: track)   // les temps notés tiennent déjà compte de ce qu'on entend
        lyricsStore.replace(synced, for: track, userChosen: true)
        guard currentTrackID == track.id else { return }   // morceau déjà fini : enregistré pour la prochaine écoute
        songOffset = 0
        lyricsStatus = .loaded(synced)
        refreshCurrentLine()
        retranslate()
    }

    // MARK: Paroles collées à la main

    /// Message après un collage refusé (presse-papiers vide ou trop court).
    private(set) var pasteError: String?

    /// Aucune source n'a de paroles : on prend celles copiées (texte simple ou LRC synchronisé),
    /// gardées comme une version choisie à la main, puis traduites comme les autres.
    func pasteLyrics() {
        guard let track else { return }
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        guard let lyrics = Self.pastedLyrics(text) else {
            pasteError = "Copie d'abord les paroles du morceau (au moins deux lignes), puis réessaie."
            return
        }
        pasteError = nil
        lyricsStore.replace(lyrics, for: track, userChosen: true)
        lyricsStatus = .loaded(lyrics)
        retranslate()
    }

    nonisolated static func pastedLyrics(_ text: String) -> Lyrics? {
        let synced = LRCParser.parse(text)
        let sung = synced.filter { !$0.isBlank }.count
        let rows = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.wholeMatch(of: /\[[a-zA-Z#]+:.*\]/) == nil }   // sans [ar:], [ti:]…
        // Lignes qui commencent par un horodatage, interludes vides « [01:10.00] » compris.
        let timedRows = rows.filter { $0.prefixMatch(of: /\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]/) != nil }.count
        // LRC dès deux lignes chantées horodatées, si au moins la moitié des lignes le sont
        // (un horodatage égaré dans un texte simple ne le rend pas synchronisé).
        if sung >= 2, timedRows * 2 >= rows.count {
            return Lyrics(lines: synced, isSynced: true, isInstrumental: false,
                          source: "collées à la main", revision: Lyrics.currentRevision).withInstrumentalBreaks()
        }
        // Texte simple : sans les repères type « [Couplet 1] » et sans blancs en trop.
        var kept: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            // Horodatages « [mm:ss.xx] » retirés : jamais affichés dans le texte.
            let line = raw.replacing(/\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]/, with: "")
                .replacing(/\s{2,}/, with: " ")
                .trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") { continue }
            if line.isEmpty, kept.last?.isEmpty ?? true { continue }
            kept.append(line)
        }
        while kept.last?.isEmpty == true { kept.removeLast() }
        guard kept.filter({ !$0.isEmpty }).count >= 2 else { return nil }
        let lines = kept.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
        return Lyrics(lines: lines, isSynced: false, isInstrumental: false,
                      source: "collées à la main", revision: Lyrics.currentRevision)
    }

    // MARK: Traduction

    var engine: TranslationEngine {
        TranslationEngine(rawValue: UserDefaults.standard.string(forKey: SettingsKey.engine) ?? "") ?? .apple
    }

    /// Son déjà traduit (en cache) : la traduction s'affiche d'office. Sinon, rien n'est traduit
    /// tant qu'on n'a pas cliqué sur « Traduire » pour ce son.
    @ObservationIgnored private var translationRequested = false
    /// Traduction masquée à la main pour le son en cours (paroles originales seules).
    @ObservationIgnored private var translationHidden = false

    /// La traduction du son en cours est-elle affichée (ou en route) ?
    var translationShown: Bool {
        switch translationStatus {
        case .translating, .partial, .done: true
        default: false
        }
    }

    /// Clic sur le bouton « Traduire » : traduit (ou réaffiche), ou masque la traduction.
    func languagePillTapped() {
        if translationShown {
            translationHidden = true
            translationRequested = false
            // Arrête une traduction en cours (seulement si les paroles sont déjà là, pour ne pas couper leur chargement).
            if lyrics != nil { loadTask?.cancel() }
            translationStatus = .idle
        } else {
            translationHidden = false
            translationRequested = true
            retranslate()
        }
    }

    /// Nouveau son ou bulle rouverte : traduction en cache affichée, pas de nouvelle traduction sans clic.
    private func resetTranslationChoice() {
        translationRequested = false
        translationHidden = false
    }

    /// Relance la traduction du morceau en cours (version changée, moteur changé, langue téléchargée…).
    func retranslate() {
        guard isOnScreen, let track, lyrics != nil else { return }
        loadTask?.cancel()
        loadTask = Task { await translate(track) }
    }

    private func translate(_ track: TrackInfo) async {
        guard let lyrics, !lyrics.isInstrumental else { return }
        sourceLanguage = LanguageDetector.detect(lyrics.fullText)
        // Chanson déjà en français, ou traduction masquée : rien à afficher.
        guard sourceLanguage?.isFrench != true, !translationHidden else {
            translationStatus = .idle
            return
        }
        let engine = self.engine
        let target = Locale.Language.french
        if let cached = translationStore.cached(track, lyrics: lyrics, engine: engine,
                                                target: target, source: sourceLanguage) {
            translationStatus = .done(cached)   // déjà traduit : affiché d'office (lu sur le disque)
            return
        }
        // Pas encore traduit : seulement après un clic sur « Traduire ».
        guard translationRequested else {
            translationStatus = .idle
            return
        }
        if sourceLanguage.map({ $0.sameLanguage(as: target) }) != true { translationStatus = .translating }

        do {
            let outcome = try await translationStore.fetch(track, lyrics: lyrics, engine: engine, target: target) { [weak self] line, text in
                self?.showPartial(trackID: track.id, line: line, text: text, count: lyrics.lines.count)
            }
            guard !Task.isCancelled, currentTrackID == track.id else { return }
            switch outcome {
            case .french: translationStatus = .alreadyFrench
            case .translated(let lines): translationStatus = .done(lines)
            }
        } catch TranslationFailure.needsDownload(let lang) {
            guard !Task.isCancelled, currentTrackID == track.id else { return }
            translationStatus = .needsDownload(lang, target)
        } catch {
            guard !Task.isCancelled else { return }
            translationStatus = .failed(error.localizedDescription)
        }
    }

    /// Affiche une ligne traduite dès qu'elle arrive.
    private func showPartial(trackID: String, line: Int, text: String, count: Int) {
        guard currentTrackID == trackID else { return }
        var lines: [String]
        switch translationStatus {
        case .translating: lines = Array(repeating: "", count: count)
        case .partial(let current): lines = current
        default: return
        }
        guard lines.indices.contains(line) else { return }
        lines[line] = text
        translationStatus = .partial(lines)
    }
}
