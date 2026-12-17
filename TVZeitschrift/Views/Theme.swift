import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x08090F)
    static let card = Color(hex: 0x14161F)
    static let cardHi = Color(hex: 0x1C1F2B)
    static let line = Color.white.opacity(0.08)
    static let text = Color(hex: 0xF3F4F8)
    static let dim = Color(hex: 0xC6CAD6)
    static let muted = Color(hex: 0x8B91A3)
    static let pink = Color(hex: 0xFF2D87)
    static let violet = Color(hex: 0x8B5CF6)
    static let cyan = Color(hex: 0x22D3EE)
    static let amber = Color(hex: 0xFBBF24)
    static let green = Color(hex: 0x34D399)

    static let accent = LinearGradient(colors: [pink, violet], startPoint: .leading, endPoint: .trailing)

    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// Dunkler Hintergrund mit leichtem Farbschimmer
struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(colors: [Theme.violet.opacity(0.28), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 480)
            RadialGradient(colors: [Theme.pink.opacity(0.14), .clear],
                           center: UnitPoint(x: 1, y: 0.35), startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

/// Glas-Kachel
struct GlassCard: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.09), Color.white.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04), .white.opacity(0.10)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func glass(_ radius: CGFloat = 20) -> some View { modifier(GlassCard(radius: radius)) }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.footnote.weight(.semibold))
            .tracking(1.4)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Fortschrittsbalken mit Farbverlauf
struct ProgressLine: View {
    let value: Double
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(Theme.accent)
                    .frame(width: max(height, geo.size.width * value))
            }
        }
        .frame(height: height)
    }
}

/// Auswahl-Chip
struct Chip: View {
    let title: String
    var icon: String? = nil
    var active: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.caption.weight(.bold)) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(active ? .white : Theme.dim)
            .background {
                if active { Capsule().fill(Theme.accent) }
                else { Capsule().fill(Color.white.opacity(0.07)) }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(active ? 0 : 0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Senderlogo (aus der Programmquelle) mit Text-Ersatz
struct ChannelLogo: View {
    let channel: Channel?
    var size: CGFloat = 36
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(Color.white.opacity(0.92))
            if let s = channel?.logo, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFit().padding(size * 0.12)
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
    }

    private var fallback: some View {
        Text(String((channel?.name ?? "?").prefix(4)))
            .font(.system(size: size * 0.28, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: 0x14161F))
            .minimumScaleFactor(0.5)
            .padding(2)
    }
}

/// Sendungsbild mit schönem Ersatz, falls keines vorhanden ist
struct ProgrammeImage: View {
    let programme: Programme
    let channel: Channel?
    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [programme.genre.color.opacity(0.55), Theme.card],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if let s = programme.image, let url = URL(string: s) {
                    AsyncImage(url: url) { phase in
                        if let img = phase.image {
                            img.resizable().scaledToFill()
                        } else {
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipped()
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            ChannelLogo(channel: channel, size: 40)
            Image(systemName: programme.genre.icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.7))
        }
    }
}

extension Date {
    var hm: String { formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}

enum Fmt {
    static func dayName(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Heute" }
        if cal.isDateInTomorrow(d) { return "Morgen" }
        if cal.isDateInYesterday(d) { return "Gestern" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEE, d.M."
        return f.string(from: d)
    }

    static func minutes(_ s: TimeInterval) -> String {
        let m = Int((s / 60).rounded())
        if m < 60 { return "\(m) Min." }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) Std." : "\(h) Std. \(r) Min."
    }
}
