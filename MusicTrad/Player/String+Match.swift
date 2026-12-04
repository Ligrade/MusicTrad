import Foundation

nonisolated extension String {
    /// Forme simplifiée pour comparer des titres entre Musique, LRCLIB, iTunes et Deezer :
    /// minuscules, sans accents, sans « (feat. …) », « [Remastered] » ni « - Single ».
    var normalizedForMatch: String {
        var s = lowercased().folding(options: .diacriticInsensitive, locale: nil)
        s = s.replacing(/\s*[\(\[][^\)\]]*[\)\]]/, with: "")
        s = s.replacing(/\s+-\s+.*$/, with: "")
        return s.trimmingCharacters(in: .whitespaces)
    }
}
