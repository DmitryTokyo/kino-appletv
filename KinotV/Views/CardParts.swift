import SwiftUI

/// Кусочки карточки, общие для фильма и серии: постер, размытый фон и бейджи
/// рейтингов. Экран серии — та же карточка кино, поэтому одинаковые части
/// живут здесь, а не копией в двух файлах.

/// Постер карточки: полноразмерный из JSON-LD (360×540) или миниатюра из выдачи.
/// Имя отличается от `PosterImage` в поиске: там своя заглушка под светлый фон.
struct CardPoster: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                default:
                    Theme.Palette.surface
                }
            }
        } else {
            Theme.Palette.surface
        }
    }
}

/// Постер во весь экран, размытый: даёт каждому фильму свой цвет фона.
struct BackdropImage: View {
    let url: URL?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.Palette.background
                if let url {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .blur(radius: 70)
                                .opacity(0.55)
                        }
                    }
                }
                LinearGradient(
                    colors: [
                        Theme.Palette.background.opacity(0.15),
                        Theme.Palette.background.opacity(0.92),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

struct RatingBadge: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 7) {
            Text(label).bold()
            Text(value)
        }
        .font(Theme.Text.heading)
        .foregroundStyle(Theme.Palette.textPrimary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.Palette.surface, in: Capsule())
    }
}

/// Меню озвучек: одна плашка с выбранной, остальные открываются списком.
///
/// Озвучек бывает 10+, и каждая отдельной кнопкой раздувала страницу.
/// Плашку вокруг `Menu` tvOS рисует сама, вместе с фокусом: своя заливка
/// внутри давала вторую капсулу.
struct TrackMenu: View {
    let tracks: [Track]
    @Binding var selection: Track?
    /// Пункт «ничего не выбрано». nil — меню без него (озвучка всегда какая-то).
    var emptyTitle: String? = nil
    var accessibilityLabel: String = "Озвучка"

    var body: some View {
        Menu {
            if let emptyTitle {
                Button {
                    selection = nil
                } label: {
                    if selection == nil {
                        Label(emptyTitle, systemImage: "checkmark")
                    } else {
                        Text(emptyTitle)
                    }
                }
            }

            ForEach(tracks) { track in
                Button {
                    selection = track
                } label: {
                    if track == selection {
                        Label(track.title, systemImage: "checkmark")
                    } else {
                        Text(track.title)
                    }
                }
            }
        } label: {
            // Без `frame(maxWidth:)`: иначе плашка растягивается на всю ширину
            // и висит пустотой после короткого названия.
            HStack(spacing: 12) {
                Text(selection?.title ?? emptyTitle ?? "Выбрать")
                    .font(Theme.Text.menuItem)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(Theme.Text.caption.weight(.semibold))
                    .foregroundStyle(Theme.Palette.icon)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Меню плеера источника: «Авто» и имена из конфига.
///
/// Один и тот же фильм отдают разные плееры с разным качеством и разной
/// живучестью: у cinemar 1080, у datavex 720. Выбор хранится на фильм, как
/// озвучка, и переживает перезапуск.
struct PlayerMenu: View {
    let players: [String]
    @Binding var selection: String?

    var body: some View {
        Menu {
            Button {
                selection = nil
            } label: {
                if selection == nil {
                    Label("Авто", systemImage: "checkmark")
                } else {
                    Text("Авто")
                }
            }

            ForEach(players, id: \.self) { name in
                Button {
                    selection = name
                } label: {
                    if name == selection {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
        } label: {
            HStack(spacing: 12) {
                Text(selection ?? "Авто")
                    .font(Theme.Text.menuItem)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(Theme.Text.caption.weight(.semibold))
                    .foregroundStyle(Theme.Palette.icon)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Плеер")
    }
}
