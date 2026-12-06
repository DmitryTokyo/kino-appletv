import SwiftUI

/// Настройки источников: зеркала сайта, домены плеера, пути.
///
/// Правки хранятся в `UserDefaults` и перекрывают `config/sources.json` из
/// бандла — домен можно сменить прямо на приставке, без пересборки.
/// «Сбросить» возвращает значения из конфига.
struct SettingsView: View {
    @ObservedObject private var store = ConfigStore.shared

    @State private var draft: SourcesConfig = .empty
    @State private var newBaseURL = ""
    @State private var loaded = false
    @State private var saved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Настройки").font(Theme.Text.screenTitle)
                Text("Значения по умолчанию — config/sources.json в бандле")
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)

                if let error = store.loadError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.Status.error)
                }

                if draft.sources.isEmpty {
                    Text("В конфиге нет источников. Проверь config/sources.json.")
                        .foregroundStyle(Theme.Palette.textSecondary)
                }

                ForEach($draft.sources) { $source in
                    section($source)
                }

                HStack(spacing: 24) {
                    Button("Сохранить") {
                        store.update(draft)
                        saved = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.Palette.accent)

                    Button("Сбросить") {
                        store.reset()
                        draft = store.config
                        saved = false
                    }

                    if saved {
                        Text("Сохранено").foregroundStyle(Theme.Status.success)
                    }
                }
                .padding(.top, 8)

                // Что за сборка стоит на приставке: штамп ставит tools/deploy.sh.
                Text("Сборка \(BuildStamp.text(Bundle.main.infoDictionary ?? [:]))")
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(Theme.Metrics.contentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("Настройки")
        .onAppear {
            guard !loaded else { return }
            draft = store.config
            loaded = true
        }
    }

    @ViewBuilder
    private func section(_ source: Binding<SourceConfig>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 20) {
                TextField("Название", text: source.name).frame(maxWidth: 420)
                Toggle("Включён", isOn: source.enabled)
                    .frame(maxWidth: 300)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Зеркала сайта").font(Theme.Text.heading)
                ForEach(Array(source.wrappedValue.baseURLs.enumerated()), id: \.offset) { index, url in
                    HStack(spacing: 20) {
                        Text(index == 0 ? "основной" : "зеркало")
                            .font(Theme.Text.caption)
                            .foregroundStyle(index == 0 ? Theme.Status.success : Theme.Palette.textSecondary)
                            .frame(width: 110, alignment: .leading)
                        Text(url)
                            .font(Theme.Text.mono)
                        Spacer()
                        if index > 0 {
                            Button("Сделать основным") {
                                source.wrappedValue.baseURLs.moveToFront(index)
                                newBaseURL = ""
                            }
                        }
                        if source.wrappedValue.baseURLs.count > 1 {
                            Button("Удалить") {
                                source.wrappedValue.baseURLs.remove(at: index)
                            }
                        }
                    }
                }
                HStack(spacing: 20) {
                    TextField("Новый адрес", text: $newBaseURL)
                        .frame(maxWidth: 560)
                    Button("Добавить") {
                        let value = newBaseURL.trimmingCharacters(in: .whitespaces)
                        guard !value.isEmpty else { return }
                        source.wrappedValue.baseURLs.append(value)
                        newBaseURL = ""
                    }
                }
            }

            TextField(
                "Домены плеера через запятую",
                text: Binding(
                    get: { source.wrappedValue.playerHosts.joined(separator: ", ") },
                    set: { text in
                        source.wrappedValue.playerHosts = text.split(separator: ",")
                            .map { String($0).trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                    }
                )
            )
            .frame(maxWidth: 700)

            VStack(alignment: .leading, spacing: 12) {
                Text("Пути и шаблоны").font(Theme.Text.heading)
                TextField(
                    "Шаблон поиска, {query} — запрос",
                    text: Binding(
                        get: { source.wrappedValue.search ?? "" },
                        set: { source.wrappedValue.search = $0 }
                    )
                )
                .frame(maxWidth: 700)
                TextField(
                    "Путь API плейлиста",
                    text: Binding(
                        get: { source.wrappedValue.playlistAPI ?? "" },
                        set: { source.wrappedValue.playlistAPI = $0 }
                    )
                )
                .frame(maxWidth: 700)
            }

            if let base = store.baseURLs(for: source.wrappedValue).first {
                NavigationLink {
                    DiagnosticsView(config: source.wrappedValue, baseURL: base)
                } label: {
                    Label("Проверить источник", systemImage: "stethoscope")
                }
            } else {
                Text("Нет ни одного адреса — источник не работает")
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Status.error)
            }
        }
        .padding(24)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel))
    }
}

private extension Array {
    /// Выбранное зеркало встаёт первым — порядок и есть предпочтение.
    mutating func moveToFront(_ index: Int) {
        guard indices.contains(index) else { return }
        let value = remove(at: index)
        insert(value, at: 0)
    }
}
