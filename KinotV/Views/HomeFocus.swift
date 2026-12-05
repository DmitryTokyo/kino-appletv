import SwiftUI

/// Точки фокуса главной, к которым ведут стрелки помимо геометрии.
enum HomeFocus: Hashable {
    /// Первая карточка верхнего ряда.
    case firstCard
    /// Иконка поиска.
    case search
}
