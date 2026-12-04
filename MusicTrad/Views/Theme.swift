import SwiftUI

/// Couleurs de la bulle. Elle est toujours sombre : l'encre est blanche, l'accent est le rouge de l'icône.
enum LyricsPalette {
    /// Rouge de l'icône : langue étrangère, actions principales, favoris.
    static let original = Color(red: 1.0, green: 0.27, blue: 0.36)
    /// Encre du français et du texte courant.
    static let translation = Color.white
    /// Fond uni (réglage « Noir ») : un noir à peine bleuté plutôt qu'un noir pur.
    static let background = Color(red: 0.035, green: 0.035, blue: 0.045)
    /// Voile des boutons au repos et au survol.
    static let fill = Color.white.opacity(0.10)
    static let fillHover = Color.white.opacity(0.17)
}

/// Bouton rond à icône seule (en-tête, barre du bas) : encre secondaire, voile au survol.
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 30
    var active = false
    /// Voile visible même au repos (boutons de l'en-tête).
    var resting = false
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.47, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(tint ?? (active ? Color.black : Color.white))
                .frame(width: size, height: size)
        }
        .buttonStyle(CircleHoverStyle(active: active, resting: resting))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Cercle qui apparaît au survol, plein (blanc) quand le bouton est actif, léger enfoncement au clic.
struct CircleHoverStyle: ButtonStyle {
    var active = false
    var resting = false
    func makeBody(configuration: Configuration) -> some View {
        CircleHoverBody(configuration: configuration, active: active, resting: resting)
    }
}

private struct CircleHoverBody: View {
    let configuration: ButtonStyleConfiguration
    let active: Bool
    let resting: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        configuration.label
            .opacity(isEnabled ? (active || hovering || resting ? 1 : 0.78) : 0.3)
            .background {
                Circle().fill(active ? Color.white
                              : hovering && isEnabled ? LyricsPalette.fillHover
                              : resting ? LyricsPalette.fill : .clear)
            }
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .animation(.snappy(duration: 0.2), value: active)
    }
}

/// Bouton en capsule des états vides (« Ouvrir Musique », « Ma station », « Mes likes »).
/// Plein rouge pour l'action principale, voile blanc pour l'action secondaire.
struct StartButton: View {
    let title: String
    var symbol: String? = nil
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .bold)) }
                Text(title)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 36)
        }
        .buttonStyle(CapsuleStyle(fill: prominent ? LyricsPalette.original : LyricsPalette.fill))
    }
}

/// Capsule pleine : survol plus clair, clic légèrement enfoncé.
struct CapsuleStyle: ButtonStyle {
    let fill: Color
    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(configuration: configuration, fill: fill)
    }
}

private struct CapsuleBody: View {
    let configuration: ButtonStyleConfiguration
    let fill: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        configuration.label
            .background(Capsule().fill(fill))
            .overlay(Capsule().fill(Color.white.opacity(hovering && isEnabled ? 0.08 : 0)))
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Message plein cadre (Musique fermée, rien en lecture, pas de paroles…) : composé comme une page,
/// un titre net et une phrase, sans boîte autour.
struct BubbleMessage<Actions: View>: View {
    var symbol: String? = nil
    var showsAppIcon = false
    let title: String
    var detail: String? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            if showsAppIcon {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 76, height: 76)
                    .accessibilityHidden(true)
                    .padding(.bottom, 18)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white.opacity(0.55))
                    .accessibilityHidden(true)
                    .padding(.bottom, 16)
            }
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(maxWidth: 330)
                    .padding(.top, 8)
            }
            actions.padding(.top, 22)
        }
        .foregroundStyle(.white)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension BubbleMessage where Actions == EmptyView {
    init(symbol: String? = nil, showsAppIcon: Bool = false, title: String, detail: String? = nil) {
        self.init(symbol: symbol, showsAppIcon: showsAppIcon, title: title, detail: detail) { EmptyView() }
    }
}

extension View {
    /// Fond progressif en haut et en bas d'une zone qui défile : le texte s'efface sous l'en-tête
    /// et les commandes au lieu d'être coupé net par un trait.
    func edgeFade(top: CGFloat = 28, bottom: CGFloat = 36) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: top)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: bottom)
            }
        }
    }
}
