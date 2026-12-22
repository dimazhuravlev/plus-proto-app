#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;

// Станция «плывёт», пока играет (`StationFlow.swift`): по картинке без конца идут три
// пологие бегущие волны. Это не кольца от пальца, как у `liftWave`, а течение: точка
// картинки плавно ходит по своей петле, и рисунок изгибается, как водоросль в воде.
//
// Длины волн — порядка самой картинки: на ней умещается один изгиб, черты не рябят.
// Периоды некратны (`StationFlow.Wave`), поэтому движение не читается петлёй.
// При `strength = 0` пиксели исходные — вход и уход бесшовны.

namespace station_flow {
    // Волновые векторы — волн на сторону картинки, y вниз.
    // Изгиб: бежит снизу вверх, качает вбок.
    constant float2 kBend = float2(0.22, -0.85);
    // Линза: бежит по диагонали и чуть приподнимает гребень — как у `liftWave`, но мягче.
    constant float2 kLift = float2(0.72, 0.5);
    // Покачивание: длиннее картинки, поэтому почти целиком сдвигает её вверх-вниз.
    constant float2 kBob = float2(0.3, 0.1);

    // Доли общего размаха.
    constant float kBendShare = 1.0;
    constant float kLiftShare = 0.6;
    constant float kBobShare = 0.7;
}

/// `center` и `side` — середина и сторона картинки в координатах слоя, `phases` — фазы
/// трёх волн, `amplitude` — размах изгиба в пунктах, `shade` — свет на склонах линзы.
[[ stitchable ]] half4 stationFlow(float2 position, SwiftUI::Layer layer,
                                   float2 center, float side, float3 phases,
                                   float strength, float amplitude, float shade) {
    using namespace station_flow;
    if (strength <= 0.0) { return layer.sample(position); }
    float2 p = (position - center) / side;

    float bend = 2.0 * M_PI_F * dot(p, kBend) - phases.x;
    float lift = 2.0 * M_PI_F * dot(p, kLift) - phases.y;
    float bob = 2.0 * M_PI_F * dot(p, kBob) - phases.z;

    float2 offset = float2(kBendShare * sin(bend), kBobShare * sin(bob))
                  + normalize(kLift) * kLiftShare * sin(lift);
    half4 color = layer.sample(position - offset * amplitude * strength);

    // Впереди гребня светлее, позади темнее. Границы — от исходного канала, как в
    // `liftWave`: цвет палитры в P3 приходит расширенным, срезать его нельзя.
    float light = strength * shade * sin(lift);
    half3 lit = color.rgb + half(light) * color.a;
    color.rgb = clamp(lit, min(color.rgb, half3(0.0)), max(color.rgb, half3(color.a)));
    return color;
}
