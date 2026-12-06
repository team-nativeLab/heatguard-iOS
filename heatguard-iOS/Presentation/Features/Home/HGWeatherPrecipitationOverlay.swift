import SwiftUI

/// 홈 날씨 그림 위에 내리는 비·눈 효과의 종류.
enum HGWeatherPrecipitationKind: Equatable {
    case rain
    case snow

    init?(skyStatus: String?) {
        switch skyStatus {
        case "RAIN": self = .rain
        case "SNOW": self = .snow
        default: return nil
        }
    }
}

/// 구름 그림 뒤에서 비·눈이 내리게 한다. '동작 줄이기'가 켜져 있으면 그리지 않는다.
/// 그림 아래로 `extraFallHeight`만큼 더 내려와 사라지며, 레이아웃 크기에는 영향을 주지 않는다.
struct HGWeatherPrecipitationOverlay: View {
    let kind: HGWeatherPrecipitationKind
    var extraFallHeight: CGFloat = 36

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            GeometryReader { geometry in
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    HGWeatherPrecipitationCanvas(
                        kind: kind,
                        time: context.date.timeIntervalSinceReferenceDate
                    )
                }
                .frame(width: geometry.size.width, height: geometry.size.height + extraFallHeight)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// 주어진 시각의 한 장면을 그린다. 시각만으로 위치가 정해져 미리보기·테스트에서도 같은 장면을 만들 수 있다.
struct HGWeatherPrecipitationCanvas: View {
    let kind: HGWeatherPrecipitationKind
    let time: TimeInterval

    var body: some View {
        Canvas { context, size in
            switch kind {
            case .rain:
                drawRain(in: &context, size: size, layer: .far)
                drawRain(in: &context, size: size, layer: .near)
            case .snow:
                // 흰 눈이 밝은 배경에 묻히지 않게 연한 그림자를 깔아 윤곽을 살린다.
                context.drawLayer { layer in
                    layer.addFilter(.shadow(color: Self.snowShadowColor, radius: 1.4, x: 0, y: 0.6))
                    drawSnow(in: &layer, size: size, layer: .far)
                    drawSnow(in: &layer, size: size, layer: .near)
                }
            }
        }
    }

    /// 멀리 있는 입자는 작고 흐리고 느리게, 가까운 입자는 크고 진하고 빠르게 그려 깊이감을 준다.
    private enum Layer {
        case far
        case near

        var salt: Int { self == .far ? 10 : 20 }
    }

    // 구름 그림이 반투명해 뒤가 비치므로 구름 아랫부분에서 시작해 빠져나오는 것처럼 보이게 한다.
    private static let emitTopRatio: CGFloat = 0.66
    private static let bottomFadeLength: CGFloat = 22
    private static let rainColor = Color(red: 0.27, green: 0.48, blue: 0.9)
    private static let snowColor = Color.white
    private static let snowShadowColor = Color(red: 0.25, green: 0.38, blue: 0.62).opacity(0.55)

    // MARK: - 비

    private func drawRain(in context: inout GraphicsContext, size: CGSize, layer: Layer) {
        let top = size.height * Self.emitTopRatio
        let fallDistance = size.height - top
        let isNear = layer == .near
        let count = isNear ? 16 : 20
        let wind: CGFloat = 0.2

        for index in 0 ..< count {
            let seed = index + layer.salt
            let period = isNear
                ? 0.42 + Self.unit(seed, 1) * 0.16
                : 0.7 + Self.unit(seed, 1) * 0.25
            let cycleTime = time / period + Self.unit(seed, 2)
            let cycle = floor(cycleTime)
            let progress = cycleTime - cycle
            // 떨어질 때마다 가로 위치를 바꿔 같은 무늬가 반복되지 않게 한다.
            let startX = size.width * (0.12 + Self.unit(seed, 3, cycle: cycle) * 0.8)
            let length = isNear ? 15 + Self.unit(seed, 4) * 7 : 8 + Self.unit(seed, 4) * 5
            let headY = top + progress * (fallDistance + length)
            let head = CGPoint(x: startX - (headY - top) * wind, y: headY)
            let tail = CGPoint(x: head.x + length * wind, y: headY - length)

            let opacity = (isNear ? 1 : 0.6) * Self.edgeFade(position: headY, top: top, bottom: size.height)
            guard opacity > 0.01 else { continue }

            var path = Path()
            path.move(to: tail)
            path.addLine(to: head)
            context.stroke(
                path,
                with: .linearGradient(
                    Gradient(colors: [Self.rainColor.opacity(0), Self.rainColor.opacity(opacity)]),
                    startPoint: tail,
                    endPoint: head
                ),
                style: StrokeStyle(lineWidth: isNear ? 2.1 : 1.3, lineCap: .round)
            )
        }
    }

    // MARK: - 눈

    private func drawSnow(in context: inout GraphicsContext, size: CGSize, layer: Layer) {
        let top = size.height * Self.emitTopRatio
        let fallDistance = size.height - top
        let isNear = layer == .near
        let count = isNear ? 10 : 14

        for index in 0 ..< count {
            let seed = index + layer.salt
            let period = isNear
                ? 4.2 + Self.unit(seed, 1) * 2.2
                : 6.5 + Self.unit(seed, 1) * 3
            let cycleTime = time / period + Self.unit(seed, 2)
            let cycle = floor(cycleTime)
            let progress = cycleTime - cycle
            let baseX = size.width * (0.12 + Self.unit(seed, 3, cycle: cycle) * 0.8)
            let swayAmount: CGFloat = isNear ? 7 : 4
            let sway = sin(time * (0.7 + Self.unit(seed, 5) * 0.6) + Self.unit(seed, 6) * .pi * 2) * swayAmount
            let center = CGPoint(x: baseX + sway, y: top + progress * fallDistance)

            let opacity = (isNear ? 1 : 0.8) * Self.edgeFade(position: center.y, top: top, bottom: size.height)
            guard opacity > 0.01 else { continue }
            let color = Self.snowColor.opacity(opacity)

            if isNear {
                let radius = 4.4 + Self.unit(seed, 4) * 2.8
                let direction: Double = Self.unit(seed, 7) > 0.5 ? 1 : -1
                let rotation = time * (0.35 + Self.unit(seed, 8) * 0.4) * direction
                context.stroke(
                    Self.crystalPath(center: center, radius: radius, rotation: rotation),
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                )
            } else {
                let radius = 1.3 + Self.unit(seed, 4) * 1.1
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
    }

    /// 여섯 갈래 가지마다 작은 곁가지가 붙은 눈 결정 모양.
    private static func crystalPath(center: CGPoint, radius: CGFloat, rotation: Double) -> Path {
        var path = Path()
        for arm in 0 ..< 6 {
            let angle = rotation + Double(arm) * .pi / 3
            let tip = point(from: center, angle: angle, distance: radius)
            path.move(to: center)
            path.addLine(to: tip)

            let branchBase = point(from: center, angle: angle, distance: radius * 0.58)
            for side in [-1.0, 1.0] {
                path.move(to: branchBase)
                path.addLine(to: point(from: branchBase, angle: angle + side * .pi / 3, distance: radius * 0.34))
            }
        }
        return path
    }

    private static func point(from origin: CGPoint, angle: Double, distance: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance)
    }

    /// 구름에서 막 나올 때와 바닥에 닿기 전에 서서히 나타나고 사라지게 한다.
    private static func edgeFade(position: CGFloat, top: CGFloat, bottom: CGFloat) -> Double {
        let fadeIn = min(1, max(0, (position - top) / 14))
        let fadeOut = min(1, max(0, (bottom - position) / bottomFadeLength))
        return Double(fadeIn * fadeOut)
    }

    /// 입자마다 고정된 0~1 값을 만든다. `cycle`을 넣으면 한 번 떨어질 때마다 다른 값이 나온다.
    private static func unit(_ index: Int, _ salt: Int, cycle: Double = 0) -> Double {
        let seed = Double(index) * 12.9898 + Double(salt) * 78.233 + cycle.truncatingRemainder(dividingBy: 1_000) * 37.719
        let value = sin(seed) * 43_758.5453
        return value - floor(value)
    }
}

#Preview("비") {
    Image("WeatherCloudy")
        .resizable()
        .scaledToFit()
        .frame(width: 159, height: 121)
        .background(alignment: .top) { HGWeatherPrecipitationOverlay(kind: .rain) }
        .padding(40)
        .background(HGColor.appBackground)
}

#Preview("눈") {
    Image("WeatherCloudy")
        .resizable()
        .scaledToFit()
        .frame(width: 159, height: 121)
        .background(alignment: .top) { HGWeatherPrecipitationOverlay(kind: .snow) }
        .padding(40)
        .background(HGColor.appBackground)
}
