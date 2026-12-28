import SwiftUI

/// Иконка Алисы — ассет `iconAlisa` (макет `3411:36989`), один на поле поиска и строку
/// статуса ленты. Контур стоит в середине холста с полями, поэтому место в раскладке
/// задаёт вызывающий, а холст выходит за него оверлеем. Fill/Five — на 20 % светлее лупы
/// и макета: в их Fill/Subtitle иконка была бледной (правка пользователя 2026-12-25).
struct AlisaIcon: View {
    /// Сторона холста ассета; в поле поиска — 46
    let canvas: CGFloat

    var body: some View {
        Image("iconAlisa")
            .renderingMode(.template)
            .resizable()
            .frame(width: canvas, height: canvas)
            .foregroundStyle(Color.fillFive)
    }
}
