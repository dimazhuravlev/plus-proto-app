import SwiftUI

/// Кто живёт в поле поиска action bar — выбор дебаг-меню «Поле поиска» (задача
/// пользователя 2026-12-24; прежде — тумблер «Люмен в поиске», 2026-10-16).
/// Хранится в `UserDefaults`: бар живёт в нескольких копиях, `@AppStorage` подхватывает
/// значение во всех; на один запуск его подменяет аргумент `-searchFieldMode alisa`
/// (docs/DEBUG.md).
enum SearchFieldMode: String, CaseIterable, Identifiable {
    /// Лупа и фразы по сервисам (макет `8414:4803`)
    case plain
    /// Голова Люмена вместо лупы, синее свечение и разговор с ним (макет `2777:32103`);
    /// из навигации «Главной» голова уходит
    case lumen
    /// Иконка Алисы вместо лупы и фразы о её умениях, без свечения
    /// (макет `3411:36977`)
    case alisa

    static let storageKey = "searchFieldMode"
    /// Прежний тумблер «Люмен в поиске»: пока режим не выбирали, у кого он был включён,
    /// Люмен остаётся в поле.
    private static let legacyLumenKey = "lumenInSearch"

    static var defaultMode: SearchFieldMode {
        UserDefaults.standard.bool(forKey: legacyLumenKey) ? .lumen : .plain
    }

    /// Выбранный режим — тем, кто не вью и `@AppStorage` не держит (`SearchState`).
    static var current: SearchFieldMode {
        UserDefaults.standard.string(forKey: storageKey).flatMap(SearchFieldMode.init(rawValue:)) ?? defaultMode
    }

    /// Агентский поиск включается вместе с полем «Алиса» (решение пользователя 2026-12-25,
    /// docs/AGENT_SEARCH.md): один выбор в дебаг-меню — и вид поля, и лента чата на месте выдачи.
    var isAgent: Bool { self == .alisa }

    var id: Self { self }

    var title: String {
        switch self {
        case .plain: "Обычный"
        case .lumen: "Люмен"
        case .alisa: "Алиса"
        }
    }
}
