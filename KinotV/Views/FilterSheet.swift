import Foundation
import SwiftUI

/// Панель значений одной группы фильтра: выбор один, нажал — применилось.
///
/// Панель, а не меню: у подборок 86 значений, у стран 40 — `Menu` на tvOS
/// прокручивается вслепую и не показывает выбранное. Здесь значения лежат
/// сеткой, видны сразу и отмечаются галочкой.
///
/// Кнопки «Применить» нет: до неё пришлось бы прокручивать весь список стран.
/// Нажатие закрывает панель и применяет значение; повторное нажатие выбранного
/// снимает фильтр группы.
struct FilterSheet: View {
    let group: FilterGroup
    /// Выбранное значение группы до открытия панели.
    let selected: Int?
    /// `nil` — фильтр группы снят.
    let onApply: (Int?) -> Void
    let onClose: () -> Void

    @FocusState private var focusedValue: Int?

    private let columns = [
        GridItem(.adaptive(minimum: 290), spacing: 12, alignment: .leading),
    ]

    var body: some View {
        ZStack {
            Theme.Palette.scrim
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                header

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(group.values) { value in
                                valueButton(value)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    // Открываем на выбранном значении: у стран и подборок оно
                    // может быть далеко внизу, и прокручивать до него заново
                    // не нужно.
                    .onAppear {
                        guard let target = initialFocus else { return }
                        DispatchQueue.main.async {
                            proxy.scrollTo(target, anchor: .center)
                            focusedValue = target
                        }
                    }
                }
            }
            .padding(32)
            .frame(width: 1000, height: 760)
            .background(Theme.Palette.sidebar, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusSheet))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Metrics.radiusSheet)
                    .strokeBorder(Theme.Palette.hairline, lineWidth: 1)
            }
        }
        .defaultFocus($focusedValue, initialFocus)
        .onExitCommand(perform: onClose)
        .transition(.opacity)
    }

    /// Выбранное значение, если оно ещё есть в справочнике сайта; иначе первое.
    private var initialFocus: Int? {
        if let selected, group.value(for: selected) != nil {
            return selected
        }
        return group.values.first?.id
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.title)
                .font(Theme.Text.screenTitle)

            Spacer(minLength: 24)

            Text("Выбор применяется сразу")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private func valueButton(_ value: FilterValue) -> some View {
        let isSelected = selected == value.id
        let focused = focusedValue == value.id

        return Button {
            onApply(isSelected ? nil : value.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(Theme.Text.title)
                    .foregroundStyle(isSelected ? Theme.Palette.accent : Theme.Palette.textTertiary)

                Text(value.title)
                    .font(Theme.Text.label)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.Palette.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                focused ? Theme.Palette.surfaceFocused : Theme.Palette.surface,
                in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                    .strokeBorder(
                        focused ? Theme.Palette.focusRing : Theme.Palette.hairline,
                        lineWidth: focused ? Theme.Metrics.focusRing : 1
                    )
            }
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .focused($focusedValue, equals: value.id)
        .accessibilityLabel(value.title)
        .accessibilityHint(isSelected ? "Снять фильтр" : "Применить фильтр")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
