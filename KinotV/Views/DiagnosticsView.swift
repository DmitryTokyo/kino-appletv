import SwiftUI

/// Экран диагностики: проходит цепочку источника по шагам и показывает,
/// какой именно шаг сломался — «пропало описание» и «не грузится фильм»
/// выглядят здесь по-разному.
///
/// Тот же движок (`RecipeCheck`) гоняет `tools/kinogo/probe.swift` на Mac.
struct DiagnosticsView: View {
    let config: SourceConfig
    let baseURL: URL

    @State private var query = "матрица"
    @State private var report: RecipeReport?
    @State private var running = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(config.name).font(Theme.Text.screenTitle)
                Text("\(baseURL.absoluteString) · запрос «\(query)»")
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)

                if let report {
                    overall(report)
                    Divider()
                    ForEach(report.steps) { step in
                        row(step)
                    }
                } else if running {
                    ProgressView("Иду по цепочке…")
                }

                HStack(spacing: 24) {
                    TextField("Запрос для поиска", text: $query)
                        .frame(maxWidth: 520)
                    Button {
                        Task { await run() }
                    } label: {
                        Label("Проверить", systemImage: "arrow.clockwise")
                    }
                    .disabled(running)
                }
                .padding(.top, 12)
            }
            .padding(Theme.Metrics.contentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("Диагностика")
        .task { await run() }
    }

    @ViewBuilder
    private func overall(_ report: RecipeReport) -> some View {
        if report.isOk {
            Label("Цепочка проходит целиком", systemImage: "checkmark.seal.fill")
                .font(Theme.Text.heading)
                .foregroundStyle(Theme.Status.success)
        } else {
            Label(
                "Упало: \(report.failedSteps.map(\.name).joined(separator: ", "))",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(Theme.Text.heading)
            .foregroundStyle(Theme.Status.error)
        }
    }

    private func row(_ step: RecipeStep) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol(step.state))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(color(step.state))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.name).font(Theme.Text.heading)
                Text(step.detail)
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            Spacer()
            if step.millis > 0 {
                Text("\(step.millis) мс")
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Palette.textTertiary)
            }
        }
        .padding(.vertical, 6)
    }

    private func symbol(_ state: RecipeStep.State) -> String {
        switch state {
        case .ok: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        }
    }

    private func color(_ state: RecipeStep.State) -> Color {
        switch state {
        case .ok: return Theme.Status.success
        case .failed: return Theme.Status.error
        case .skipped: return Theme.Palette.textSecondary
        }
    }

    private func run() async {
        guard !running else { return }
        running = true
        report = await RecipeCheck(config: config, baseURL: baseURL).run(query: query)
        running = false
    }
}
