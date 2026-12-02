import SwiftUI

/// Поиск: поле, сетка результатов, карточка фильма и плеер.
///
/// Открывается поверх главной во всю ширину, поэтому сайдбара здесь нет:
/// при нём в 1080p влезало бы четыре постера вместо шести. Возврат — Menu
/// (push снимается штатно) и кнопка «На главную» в углу, на месте лупы (#35).
struct SearchView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [Movie] = []
    @State private var details: Movie?
    @State private var status = ""
    /// Постер под фокусом: его полное название печатается над сеткой.
    @FocusState private var focusedID: String?

    /// Источники приходят из `config/sources.json` (плюс правки в настройках).
    @ObservedObject private var store = ConfigStore.shared
    /// Отметки «просмотрено» — те же, что ставит страница фильма.
    @ObservedObject private var watched = WatchedStore.shared
    private var sources: [VideoSource] { SourceRegistry.make(store) }

    /// 6 постеров 260×390 в ряд: 6·260 + 5·32 = 1720 — влезает в 1800, которые
    /// остаются от 1080p минус поля контента. Сетка, а не List: на телевизоре
    /// постеры читаются рядами, как в Plex.
    private let columns = Array(
        repeating: GridItem(.fixed(PosterButton.width), spacing: Theme.Metrics.cardSpacing, alignment: .top),
        count: 6
    )

    var body: some View {
        content
    }

    private var content: some View {
        VStack(spacing: 16) {
            header

            if !status.isEmpty {
                Text(status)
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
            } else if !results.isEmpty {
                // Длинное название обрезается в ячейке — полностью видно здесь.
                // Строка: полное название и страна производства, без сайта-источника.
                // Строка есть всегда, чтобы сетка не прыгала при появлении фокуса.
                Text(focused.map(caption) ?? " ")
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }

            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Metrics.rowSpacing) {
                    ForEach(results) { movie in
                        PosterButton(
                            movie: movie,
                            isFocused: focusedID == movie.id,
                            status: watched.status(of: movie)
                        ) {
                            details = movie
                        }
                        .focused($focusedID, equals: movie.id)
                    }
                }
                .padding(.horizontal, Theme.Metrics.contentPadding)
                .padding(.vertical, 12)
            }
            .focusSection()
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("KinotV")
        .navigationDestination(item: $details) { movie in
            DetailView(
                movie: movie,
                source: sources.first { $0.name == movie.sourceName }
            )
        }
    }

    /// Поле слева, выход из поиска справа: угол показывает, куда можно уйти.
    private var header: some View {
        HStack(spacing: 24) {
            SearchField(text: $query, onSubmit: runSearch)
                .frame(maxWidth: 700)
                .frame(height: 40)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(Theme.Palette.surface, in: Capsule())

            Spacer(minLength: 24)

            Button {
                dismiss()
            } label: {
                Label("На главную", systemImage: "house")
            }
            .buttonStyle(.bordered)
            // tvOS рисует bordered-кнопку капсулой; остальные кнопки в
            // приложении — скруглённые прямоугольники.
            .buttonBorderShape(.roundedRectangle)
            .controlSize(.large)
        }
        .padding(.horizontal, Theme.Metrics.contentPadding)
        .padding(.top, 20)
    }

    private var focused: Movie? {
        results.first { $0.id == focusedID }
    }

    /// «Матрица (1999) · США, Австралия»: полное название и страна производства.
    /// Страны нет (прямая ссылка, чужой источник) — печатаем одно название.
    private func caption(for movie: Movie) -> String {
        movie.countries.isEmpty
            ? movie.title
            : "\(movie.title) · \(movie.countries.joined(separator: ", "))"
    }

    private func runSearch() {
        Task {
            status = "Ищу…"
            results = []
            for source in sources {
                // Источник может упасть (домен умер, CF) — остальные продолжают работать
                let found = try? await source.search(query)
                results += found ?? []
            }
            status = results.isEmpty ? "Ничего не нашлось" : ""
        }
    }
}

/// Постер 260×390 и название под ним: 2 строки, дальше «…».
/// Полное название показывает SearchView в строке над сеткой.
struct PosterButton: View {
    static let width: CGFloat = 260
    static let posterHeight: CGFloat = 390

    let movie: Movie
    let isFocused: Bool
    /// Значок рядом с названием: просмотрено, начато или ничего.
    var status: WatchStatus = .unstarted
    let action: () -> Void

    /// Подпись под постером: без фокуса второй уровень текста, в фокусе первый.
    /// Своя подмена нужна потому, что система красит текст на фокусе сама.
    private var titleColor: Color {
        isFocused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                PosterImage(url: movie.posterURL)
                    .frame(width: Self.width, height: Self.posterHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard))
                    // Кольцо фокуса по палитре: белое, 3 pt, без свечения.
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                            .strokeBorder(Theme.Palette.focusRing, lineWidth: Theme.Metrics.focusRing)
                            .opacity(isFocused ? 1 : 0)
                    }

                // Значок стоит перед названием, в начале строки — так его видно,
                // не отрывая глаз от текста, и он не закрывает постер.
                HStack(alignment: .top, spacing: 10) {
                    if status != .unstarted {
                        WatchBadge(status: status)
                            .padding(.top, 4)
                    }
                    Text(movie.title)
                        .font(Theme.Text.cardTitle)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(titleColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: Self.width, alignment: .leading)
            }
            .scaleEffect(isFocused ? Theme.Metrics.focusScale : 1, anchor: .center)
            .shadow(color: Theme.Palette.shadow, radius: isFocused ? 18 : 8, y: isFocused ? 10 : 5)
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .zIndex(isFocused ? 1 : 0)
            // tvOS 26 рисует на фокусе Liquid Glass-подсветку: светлую плашку
            // вокруг ячейки, которая залезает на подписи соседей. Гасим её на
            // всех уровнях — свой эффект фокуса только приближение и тень.
            .hoverEffectDisabled()
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .frame(width: Self.width)
    }
}

/// Постер из выдачи: `<img data-src="…/minifull/….jpg">` — 250×374, ~20–35 КБ.
/// Грузится напрямую с домена источника, без Referer (проверено 2026-11-28).
/// Полноразмерный 360×540 есть только на странице фильма — за ним отдельный запрос.
private struct PosterImage: View {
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

/// Поле поиска на UIKit.
///
/// У SwiftUI `TextField` нельзя открыть клавиатуру программно: фокус на поле
/// только подсвечивает его, а клавиатуру tvOS показывает по нажатию (#35).
/// Здесь поле само становится первым ответчиком, и человек сразу печатает.
/// Капсулу рисуем сами: UIKit-поле не повторяет системный вид tvOS-поля,
/// а палитра приложения и так тёмная.
private struct SearchField: UIViewRepresentable {
    @Binding var text: String
    let onSubmit: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        // Своя капсула снаружи: системная светлая плашка tvOS не в палитре,
        // а на белом светлый текст был бы невидим.
        field.borderStyle = .none
        field.textColor = UIColor(Theme.Palette.textPrimary)
        field.tintColor = UIColor(Theme.Palette.accent)
        field.font = .systemFont(ofSize: Theme.Text.fieldPointSize)
        field.attributedPlaceholder = NSAttributedString(
            string: "Фильм или прямая ссылка",
            attributes: [.foregroundColor: UIColor(Theme.Palette.textTertiary)]
        )
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.addTarget(
            context.coordinator,
            action: #selector(Coordinator.editingChanged(_:)),
            for: .editingChanged
        )
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        if field.text != text { field.text = text }

        // Клавиатуру открываем, когда поле уже в окне: раньше первый
        // ответчик не срабатывает, и экран открывается без клавиатуры.
        guard !context.coordinator.started, field.window != nil else { return }
        context.coordinator.started = true
        DispatchQueue.main.async { field.becomeFirstResponder() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var started = false
        private let parent: SearchField

        init(_ parent: SearchField) {
            self.parent = parent
        }

        @objc func editingChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            // Enter отдаёт фокус результатам: клавиатура закрывается, сетка
            // занимает экран.
            field.resignFirstResponder()
            parent.onSubmit()
            return true
        }
    }
}
