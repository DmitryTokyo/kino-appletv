import SwiftUI

/// Значок состояния рядом с названием фильма в выдаче.
///
/// Просмотрено — зелёная галочка в круге. Начато — жёлтое кольцо,
/// заполненное на долю просмотра. Не начато — значка нет вовсе.
struct WatchBadge: View {
    let status: WatchStatus

    private let size: CGFloat = 24

    var body: some View {
        switch status {
        case .unstarted:
            EmptyView()
        case .watched:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: size))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Theme.Palette.textPrimary, Theme.Status.success)
        case let .inProgress(progress):
            ZStack {
                Circle()
                    .strokeBorder(Theme.Palette.textTertiary, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: max(progress, 0.05))
                    .stroke(
                        Theme.Status.inProgress,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    // Кольцо растёт от двенадцати часов, а не от трёх.
                    .rotationEffect(.degrees(-90))
            }
            .padding(1.5)
            .frame(width: size, height: size)
        }
    }
}
