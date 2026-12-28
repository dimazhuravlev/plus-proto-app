#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;

// Круговая волна по иконке (`ChatStatusLine` в `SearchChatView.swift`): горб обходит
// центр по кругу, и там, где он сейчас, рисунок выпячивается наружу, а с обратной
// стороны слегка поджимается — контур «перетекает» по кругу. Только геометрия: цвет
// пикселей не меняется (правка пользователя 2026-12-25 — «цветом иконку не менять»).
//
// Смещение растёт от центра, поэтому в самом центре, где угол не определён, оно нулевое.

[[ stitchable ]] float2 orbitMorph(float2 position, float2 center,
                                   float angle, float amplitude, float spread) {
    float2 delta = position - center;
    float phi = atan2(delta.y, delta.x);

    // Угловое расстояние до горба, в (−π, π].
    float d = phi - angle;
    d = d - 2.0 * M_PI_F * round(d / (2.0 * M_PI_F));

    float bump = exp(-(d * d) / (spread * spread));
    // Напротив горба — пологая впадина вдвое слабее.
    float far = M_PI_F - abs(d);
    float dent = exp(-(far * far) / (spread * spread));

    // Выборка ближе к центру — рисунок на этом направлении стоит дальше от него.
    return center + delta / (1.0 + amplitude * (bump - 0.5 * dent));
}
