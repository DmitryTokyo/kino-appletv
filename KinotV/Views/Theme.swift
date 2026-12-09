import SwiftUI

/// Палитра, типографика и метрики интерфейса.
///
/// Единственное место, где живут hex-цвета и размеры шрифтов: во вьюхах нет ни
/// `Color(red:)`, ни `Color(hex:)`. Нужен новый оттенок — новая роль здесь.
/// Источник истины — issue #25. Светлой темы нет: `UIUserInterfaceStyle: Dark`
/// в `project.yml`.
enum Theme {
    /// Поверхности, текст и акцент. Порядок — как в палитре.
    enum Palette {
        /// Фон контента: главная, «Просмотрено», настройки, диагностика.
        static let background = Color(hex: 0x101114)
        /// Колонка сайдбара и всплывающая панель поверх контента.
        static let sidebar = Color(hex: 0x181A1E)

        /// Основной текст: заголовки, названия, описания.
        static let textPrimary = Color(hex: 0xE8EAED)
        /// Мета, подписи, статусы.
        static let textSecondary = textPrimary.opacity(0.65)
        /// Жанры, кредиты, счётчики: третий уровень, дальше не мельчим.
        static let textTertiary = textPrimary.opacity(0.45)
        /// Текст на светлой плашке активного пункта меню (#9).
        static let textOnActive = Color(hex: 0x101114)

        /// Иконки: шевроны, пункты меню.
        static let icon = Color(hex: 0xB4B8C0)
        /// Плашки: рейтинги, триггер сезона, карточка серии, блоки настроек.
        static let surface = Color(hex: 0x303238)
        /// Плашка под фокусом: на шаг светлее.
        static let surfaceFocused = Color(hex: 0x3E4149)
        /// Рамки постеров и разделители.
        static let hairline = textPrimary.opacity(0.12)
        /// Затемнение под раскрытым списком сезонов.
        static let scrim = Color.black.opacity(0.6)
        /// Тень под карточками: мягкая, без свечения.
        static let shadow = Color.black.opacity(0.65)

        /// Обводка сфокусированной карточки.
        static let focusRing = Color.white
        /// Акцент: заливка выбранных кнопок, логотип, закладка «Хочу посмотреть».
        static let accent = Color(hex: 0x7B6CF6)
    }

    /// Шрифты. Рядовые размеры из палитры: заголовок ряда 32–36, название на
    /// карточке 24–28, подпись 18–20, пункт меню 24, логотип 28.
    enum Text {
        /// Название фильма на карточке.
        static let hero = Font.system(size: 62, weight: .bold)
        /// «Настройки», имя источника на диагностике.
        static let screenTitle = Font.system(size: 44, weight: .bold)
        /// Заголовок ряда на главной (#9).
        static let sectionTitle = Font.system(size: 34, weight: .semibold)
        /// Название серии, «Сезон N» в меню.
        static let title = Font.system(size: 28, weight: .semibold)
        /// Название на постере и подписью под ним: две строки.
        static let cardTitle = Font.system(size: 26, weight: .semibold)
        /// Абзац описания и мета-строка.
        static let body = Font.system(size: 25)
        /// Пункт меню и заголовок плашки. Размер отдельным числом: по нему
        /// `MenuPlate` считает ширину плашки.
        static let menuItemPointSize: CGFloat = 24
        static let menuItem = Font.system(size: menuItemPointSize)
        /// Заголовок группы, подпись, имя шага диагностики.
        static let heading = Font.system(size: 22, weight: .semibold)
        /// Подпись, статус, жанры.
        static let label = Font.system(size: 22)
        /// Поле поиска: UIKit-поле не принимает SwiftUI `Font`, размер ему
        /// передаётся числом — тот же, что у `body`.
        static let fieldPointSize: CGFloat = 25
        /// Длительность, процент, счётчик.
        static let caption = Font.system(size: 20)
        /// Адрес, шаблон: всё, что читают посимвольно.
        static let mono = Font.system(size: 20, design: .monospaced)
        /// Логотип «CINEMA» (#9).
        static let logo = Font.system(size: 28, weight: .bold)
        /// Номер серии на заглушке.
        static let number = Font.system(size: 56, weight: .bold)
    }

    /// Радиусы, поля и фокус.
    enum Metrics {
        /// Ширина постоянного сайдбара: 300 pt из 1920 (#9).
        static let sidebarWidth: CGFloat = 300
        /// Поля контента слева и справа.
        static let contentPadding: CGFloat = 60
        /// Между карточками в ряду.
        static let cardSpacing: CGFloat = 32
        /// Между рядами.
        static let rowSpacing: CGFloat = 44
        /// Постеры и карточки серий.
        static let radiusCard: CGFloat = 10
        /// Постер на карточке фильма, плашки настроек.
        static let radiusPanel: CGFloat = 12
        /// Всплывающая панель сезонов.
        static let radiusSheet: CGFloat = 18
        /// Обводка фокуса и её толщина.
        static let focusRing: CGFloat = 3
        static let focusScale: CGFloat = 1.04
    }

    /// Состояния: в палитре их нет, это системные смысловые цвета.
    enum Status {
        static let success = Color.green
        static let inProgress = Color.yellow
        static let error = Color.red
    }
}

private extension Color {
    /// Цвет из 0xRRGGBB: значение читается как в палитре, без строк и разбора.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
