import SwiftUI

struct HGHomeWeatherSummary: View {
    let weather: HomeWeather
    let isCompact: Bool
    let refreshWarningText: String?

    /// 날씨 그림이 화면 끝까지 퍼지도록 바깥으로 넓힌 만큼이다.
    static let bleedInset: CGFloat = 12
    /// 글자와 박스를 아래 "데이터 기록" 제목·카드와 같은 왼쪽 선에 맞춘다.
    static let contentInset: CGFloat = bleedInset
    static let illustrationScale: CGFloat = 1.2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// '동작 줄이기'가 켜져 있으면 기존처럼 물방울·눈송이가 그려진 멈춘 그림을 보여준다.
    private var animatedPrecipitation: HGWeatherPrecipitationKind? {
        reduceMotion ? nil : HGWeatherPrecipitationKind(skyStatus: weather.skyStatus)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        HomeWeatherLevelBadges(
                            heatLevelTitle: weather.heatLevelTitle,
                            coldWaveWarning: weather.coldWaveWarning
                        )
                        .padding(.leading, Self.contentInset)

                        Text(weather.measurementTitle)
                            .font(HGFont.medium(isCompact ? 11 : 12, relativeTo: .caption))
                            .padding(.leading, Self.contentInset)
                            .padding(.top, 16)

                        HStack(alignment: .center, spacing: isCompact ? 6 : 8) {
                            Text(weather.temperatureText)
                                .font(HGFont.bold(isCompact ? 32 : 40, relativeTo: .largeTitle))
                                .fixedSize(horizontal: true, vertical: false)
                            if let deltaText = weather.temperatureDeltaBadgeText {
                                Text(deltaText)
                                    .font(HGFont.bold(9, relativeTo: .caption2))
                                    .foregroundStyle(HGColor.error)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(width: isCompact ? 48 : 54, height: 20)
                                    .background(HGColor.homeBaselineBackground, in: Capsule())
                                    .accessibilityLabel(weather.temperatureDeltaText ?? deltaText)
                            }
                        }
                        .padding(.leading, Self.contentInset)

                        Text("습도 \(weather.humidityText) · 체감온도 \(weather.apparentTemperatureText)")
                            .font(HGFont.regular(12, relativeTo: .caption))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.leading, Self.contentInset)
                            .padding(.top, isCompact ? 6 : 8)
                    }
                    // 남은 폭을 Spacer와 나누지 않고 먼저 받아야 배지가 한 줄에 들어간다.
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    Group {
                        if let precipitation = animatedPrecipitation {
                            // 움직이는 비·눈과 겹치지 않게 물방울·눈송이가 그려지지 않은 구름 그림만 쓴다.
                            Image("WeatherCloudy")
                                .resizable()
                                .scaledToFit()
                                .brightness(precipitation == .rain ? -0.1 : -0.03)
                                .colorMultiply(precipitation == .rain ? Color(red: 0.86, green: 0.91, blue: 1) : .white)
                        } else if let assetName = weather.skyIllustrationAssetName(at: timeline.date) {
                            Image(assetName)
                                .resizable()
                                .scaledToFit()
                                .brightness(assetName == "WeatherCloudy" ? -0.07 : 0)
                                .contrast(assetName == "WeatherCloudy" ? 1.04 : 1)
                        } else {
                            Image(systemName: weather.skySymbol(at: timeline.date))
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(weatherSymbolColor(for: weather.skyStatus))
                        }
                    }
                    .frame(width: isCompact ? 82 : 159, height: isCompact ? 90 : 121)
                    // 구름 뒤에서 내리기 시작해 구름 아래로 빠져나오게 그림 뒤에 둔다.
                    .background(alignment: .top) {
                        if let precipitation = animatedPrecipitation {
                            HGWeatherPrecipitationOverlay(kind: precipitation)
                        }
                    }
                    // 왼쪽 온도·배지 칸 폭은 그대로 두고 그림만 오른쪽 기준으로 크게 보이게 한다.
                    .scaleEffect(isCompact ? 1 : Self.illustrationScale, anchor: .trailing)
                    .offset(y: -2)
                    // 온도가 길어 그림과 겹쳐도 글자·배지가 구름 위에 보이게 그림을 뒤로 보낸다.
                    .zIndex(-1)
                }

                if weather.observationTimeText != nil || weather.observationStatusText != nil {
                    let observationDescription = [
                        weather.observationStatusText,
                        weather.observationTimeText
                    ]
                    .compactMap { $0 }
                    .joined(separator: " · ")
                    Text(observationDescription)
                        .font(HGFont.regular(10, relativeTo: .caption2))
                        .foregroundStyle(weather.observationStatusIsWarning ? Color.orange : HGColor.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.leading, Self.contentInset)
                        .padding(.top, isCompact ? 2 : 4)
                        .accessibilityLabel("날씨 측정 상태: \(observationDescription)")
                }

                HStack(spacing: 0) {
                    HomeMetric(
                        icon: "HomeHumidity",
                        title: "습도",
                        value: weather.humidityText,
                        isCompact: isCompact
                    )
                    Divider().frame(height: 24).padding(.horizontal, 8)
                    HomeMetric(
                        icon: "HomeFeelsLike",
                        title: "체감온도",
                        value: weather.apparentTemperatureText,
                        isCompact: isCompact
                    )
                    Divider().frame(height: 24).padding(.horizontal, 8)
                    HomeMetric(
                        symbol: weather.skySymbol(at: timeline.date),
                        symbolColor: weatherSymbolColor(for: weather.skyStatus),
                        title: nil,
                        value: weather.weatherStatusText,
                        isCompact: isCompact
                    )
                }
                .padding(.horizontal, 18)
                .frame(height: isCompact ? 88 : 78)
                .background(HGColor.surface, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.06), radius: 8, y: 4)
                .padding(.horizontal, Self.contentInset)
                .padding(.top, isCompact ? 10 : 17)

                if refreshWarningText == nil {
                    HomeColdWaveUnavailableMessage(
                        warning: weather.coldWaveWarning,
                        isCompact: isCompact
                    )
                }

                if let refreshWarningText {
                    Text(refreshWarningText)
                        .font(HGFont.regular(11, relativeTo: .caption))
                        .foregroundStyle(HGColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Self.contentInset)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("home.weatherRefreshWarning")
                }
            }
            .padding(.horizontal, -Self.bleedInset)
            .foregroundStyle(HGColor.primaryText)
        }
    }

    private func weatherSymbolColor(for skyStatus: String?) -> Color {
        switch skyStatus {
        case "CLEAR": Color(red: 1, green: 0.67, blue: 0.12)
        case "PARTLY_CLOUDY": Color(red: 0.96, green: 0.65, blue: 0.20)
        case "CLOUDY": Color(red: 0.48, green: 0.55, blue: 0.66)
        case "RAIN": Color(red: 0.20, green: 0.52, blue: 0.88)
        case "SNOW": Color(red: 0.36, green: 0.69, blue: 0.91)
        default: Color(red: 1, green: 0.67, blue: 0.12)
        }
    }
}

private struct HomeMetric: View {
    var icon: String?
    var symbol: String?
    var symbolColor: Color?
    let title: String?
    let value: String
    let isCompact: Bool

    init(
        icon: String? = nil,
        symbol: String? = nil,
        symbolColor: Color? = nil,
        title: String?,
        value: String,
        isCompact: Bool = false
    ) {
        self.icon = icon
        self.symbol = symbol
        self.symbolColor = symbolColor
        self.title = title
        self.value = value
        self.isCompact = isCompact
    }

    var body: some View {
        Group {
            if isCompact {
                VStack(spacing: 4) {
                    metricIcon
                    metricText
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 8) {
                    metricIcon
                    metricText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var metricIcon: some View {
        Group {
            if let symbol {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(symbolColor ?? HGColor.secondaryText)
            } else if let icon {
                Image(icon)
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: isCompact ? 16 : 20, height: isCompact ? 16 : 20)
        .frame(width: isCompact ? 28 : 36, height: isCompact ? 28 : 36)
        .background(HGColor.homeMetricIconBackground, in: Circle())
    }

    private var metricText: some View {
        VStack(alignment: isCompact ? .center : .leading, spacing: 2) {
            if let title {
                Text(title)
                    .font(HGFont.regular(isCompact ? 9 : 10, relativeTo: .caption2))
                    .foregroundStyle(HGColor.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Text(value)
                .font(HGFont.bold(isCompact ? 11 : 14, relativeTo: .caption))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .multilineTextAlignment(isCompact ? .center : .leading)
    }
}
