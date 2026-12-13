import Foundation
import SwiftUI

/// Панель значений одной группы фильтра: отметить несколько, применить,
/// отменить.
///
/// Панель, а не меню: у подборок 86 значений, у стран 40 — `Menu` на tvOS
/// прокручивается вслепую и не показывает выбранное. Здесь значения лежат
/// сеткой, видны сразу и отмечаются галочкой.
struct FilterSheet: View {
    let group: FilterGroup
    let onApply: (Set<Int>, Bool) -> Void
    let onClose: () -> Void

    @State private var draft: Set<Int>
    @State private var and: Bool
    @FocusState private var focusedValue: Int?

    init(
        group: FilterGroup,
        initial: Set<Int>,
        combined: Bool,
        onApply: @escaping (Set<Int>, Bool) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.group = group
        self.onApply = onApply
        self.onClose = onClose
        _draft = State(initialValue: initial)
        _and = State(initialValue: combined)
    }

    private let columns = [
        GridItem(.adaptive(minimum: 290), spacing: 12, alignment: .leading),
    ]

    var body: some View {
        ZStack {
            Theme.Palette.scrim
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                header

                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(group.values) { value in
                            valueButton(value)
                        }
                    }
                    .padding(.vertical, 6)
                }

                actions
            }
            .padding(32)
            .frame(width: 1000, height: 760)
            .background(Theme.Palette.sidebar, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusSheet))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Metrics.radiusSheet)
                    .strokeBorder(Theme.Palette.hairline, lineWidth: 1)
            }
        }
        .defaultFocus($focusedValue, group.values.first?.id)
        // `defaultFocus` не перебивает уже стоящий фокус (чип фильтра за
        // панелью), поэтому ставим его явно на первое значение.
        .onAppear {
            guard let first = group.values.first?.id else { return }
            DispatchQueue.main.async { focusedValue = first }
        }
        .onExitCommand(perform: onClose)
        .transition(.opacity)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.title)
                .font(Theme.Text.screenTitle)

            Spacer(minLength: 24)

            Text(draft.isEmpty ? "Ничего не выбрано" : "Выбрано: \(draft.count)")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private func valueButton(_ value: FilterValue) -> some View {
        let selected = draft.contains(value.id)
        let focused = focusedValue == value.id

        return Button {
            if selected {
                draft.remove(value.id)
            } else {
                draft.insert(value.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(Theme.Text.title)
                    .foregroundStyle(selected ? Theme.Palette.accent : Theme.Palette.textTertiary)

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
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actions: some View {
        HStack(spacing: 16) {
            if group.combineSelect {
                Button(and ? "Сочетание: И" : "Сочетание: ИЛИ") {
                    and.toggle()
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle)
                .accessibilityHint(
                    and
                        ? "Выбранные значения ищутся вместе"
                        : "Хватит любого из выбранных значений"
                )
            }

            if !draft.isEmpty {
                Button("Очистить") {
                    draft = []
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle)
            }

            Spacer(minLength: 0)

            Button("Отмена", action: onClose)
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle)

            Button("Применить") {
                onApply(draft, and)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle)
            .tint(Theme.Palette.accent)
        }
    }
}
