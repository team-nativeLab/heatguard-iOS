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

/// 날씨 그림 영역 안에서만 비·눈이 내리게 한다. '동작 줄이기'가 켜져 있으면 그리지 않는다.
struct HGWeatherPrecipitationOverlay: View {
    let kind: HGWeatherPrecipitationKind

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                HGWeatherPrecipitationCanvas(
                    kind: kind,
                    time: context.date.timeIntervalSinceReferenceDate
                )
            }
            .clipped()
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
            case .rain: drawRain(in: &context, size: size)
            case .snow: drawSnow(in: &context, size: size)
            }
        }
    }

    // 구름 그림 아래쪽부터 내리게 해 구름 앞을 가리지 않는다.
    private static let rainTopRatio: CGFloat = 0.5
    private static let snowTopRatio: CGFloat = 0.45

    private func drawRain(in context: inout GraphicsContext, size: CGSize) {
        let top = size.height * Self.rainTopRatio
        let fallDistance = size.height - top
        let color = Color(red: 0.38, green: 0.58, blue: 0.95)

        for index in 0 ..< 18 {
            let period = 0.55 + Self.unit(index, 1) * 0.35
            let progress = Self.fraction(time / period + Self.unit(index, 2))
            let length = 7 + Self.unit(index, 3) * 6
            let startX = size.width * (0.18 + Self.unit(index, 4) * 0.72)
            let dropY = top + progress * fallDistance
            // 바람에 날리듯 살짝 왼쪽 아래로 기울인다.
            let start = CGPoint(x: startX - (dropY - top) * 0.22, y: dropY)
            let end = CGPoint(x: start.x - length * 0.22, y: dropY + length)

            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            let opacity = sin(progress * .pi) * 0.75
            context.stroke(
                path,
                with: .color(color.opacity(opacity)),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
        }
    }

    private func drawSnow(in context: inout GraphicsContext, size: CGSize) {
        let top = size.height * Self.snowTopRatio
        let fallDistance = size.height - top
        let color = Color(red: 0.72, green: 0.82, blue: 0.97)

        for index in 0 ..< 16 {
            let period = 3.2 + Self.unit(index, 1) * 2.4
            let progress = Self.fraction(time / period + Self.unit(index, 2))
            let radius = 1.6 + Self.unit(index, 3) * 1.8
            let baseX = size.width * (0.15 + Self.unit(index, 4) * 0.75)
            // 좌우로 천천히 흔들리며 내려온다.
            let sway = sin(time * (0.9 + Self.unit(index, 5) * 0.8) + Self.unit(index, 6) * .pi * 2) * 5
            let center = CGPoint(x: baseX + sway, y: top + progress * fallDistance)
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            let opacity = sin(progress * .pi) * 0.9
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(opacity)))
        }
    }

    private static func fraction(_ value: Double) -> Double {
        value - floor(value)
    }

    /// 입자마다 고정된 0~1 값을 만든다. 실행할 때마다 배치가 같아야 화면이 튀지 않는다.
    private static func unit(_ index: Int, _ salt: Int) -> Double {
        fraction(sin(Double(index) * 12.9898 + Double(salt) * 78.233) * 43_758.5453)
    }
}

#Preview("비") {
    Image("WeatherRain")
        .resizable()
        .scaledToFit()
        .frame(width: 159, height: 121)
        .overlay { HGWeatherPrecipitationOverlay(kind: .rain) }
        .padding()
        .background(HGColor.appBackground)
}

#Preview("눈") {
    Image("WeatherSnow")
        .resizable()
        .scaledToFit()
        .frame(width: 159, height: 121)
        .overlay { HGWeatherPrecipitationOverlay(kind: .snow) }
        .padding()
        .background(HGColor.appBackground)
}
