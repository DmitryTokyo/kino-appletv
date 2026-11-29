import SwiftUI

/// Кусочки карточки, общие для фильма и серии: постер, размытый фон и бейджи
/// рейтингов. Экран серии — та же карточка кино, поэтому одинаковые части
/// живут здесь, а не копией в двух файлах.

/// Постер карточки: полноразмерный из JSON-LD (360×540) или миниатюра из выдачи.
/// Имя отличается от `PosterImage` на главной: там своя заглушка под светлый фон.
struct CardPoster: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                default:
                    Color.white.opacity(0.06)
                }
            }
        } else {
            Color.white.opacity(0.06)
        }
    }
}

/// Постер во весь экран, размытый: даёт каждому фильму свой цвет фона.
struct BackdropImage: View {
    let url: URL?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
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
                    colors: [.black.opacity(0.15), .black.opacity(0.8)],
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
        .font(.system(size: 21, weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.white.opacity(0.12), in: Capsule())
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

    var body: some View {
        Menu {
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
                Text(selection?.title ?? "Выбрать")
                    .font(.system(size: 24))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Озвучка")
    }
}
