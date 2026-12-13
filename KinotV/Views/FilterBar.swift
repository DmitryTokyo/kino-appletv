import SwiftUI

/// Строка фильтров над сеткой раздела: по чипу на группу и «Сбросить».
///
/// Чипы не меню: на tvOS список из 86 подборок в `Menu` не помещается и
/// прокручивается вслепую, поэтому чип открывает панель (`FilterSheet`), где
/// видно все значения сразу. Ширина — по названию группы, чтобы строка не
/// прыгала при выборе.
struct FilterBar: View {
    let groups: [FilterGroup]
    /// Выбранные значения группы; пусто — фильтр не выбран.
    let selection: (String) -> Set<Int>
    let hasFilter: Bool
    var focus: FocusState<String?>.Binding
    let onEdit: (FilterGroup) -> Void
    let onReset: () -> Void
    /// Вверх с чипов — на поиск: он в правом верхнем углу, движок фокуса сам
    /// туда не ходит.
    let onUp: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(groups) { group in
                    chip(group)
                }

                if hasFilter {
                    reset
                }
            }
            .padding(.horizontal, Theme.Metrics.contentPadding)
            .padding(.vertical, 4)
        }
        .focusSection()
    }

    private func chip(_ group: FilterGroup) -> some View {
        let ids = selection(group.key)
        let isFocused = focus.wrappedValue == group.key

        return Button {
            onEdit(group)
        } label: {
            HStack(spacing: 10) {
                Text(label(for: group, ids: ids))
                    .font(Theme.Text.label)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(Theme.Text.caption.weight(.semibold))
                    .foregroundStyle(ids.isEmpty ? Theme.Palette.icon : Theme.Palette.textPrimary)
            }
            .foregroundStyle(ids.isEmpty ? Theme.Palette.textSecondary : Theme.Palette.textPrimary)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(
                ids.isEmpty ? Theme.Palette.surface : Theme.Palette.accent.opacity(0.35),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        isFocused ? Theme.Palette.focusRing : .clear,
                        lineWidth: isFocused ? Theme.Metrics.focusRing : 0
                    )
            }
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .focused(focus, equals: group.key)
        .onMoveCommand { direction in
            if direction == .up { onUp() }
        }
        .accessibilityLabel("Фильтр: \(group.title)")
    }

    private var reset: some View {
        Button(action: onReset) {
            Text("Сбросить")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Theme.Palette.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
    }

    /// «Год», «Год: 2026», «Год: 3» — сколько выбрано, без перечисления
    /// длинного списка стран.
    private func label(for group: FilterGroup, ids: Set<Int>) -> String {
        if ids.isEmpty {
            return group.title
        }
        if ids.count == 1, let id = ids.first, let value = group.value(for: id) {
            return "\(group.title): \(value.title)"
        }
        return "\(group.title): \(ids.count)"
    }
}
