import SwiftUI
import Charts

struct StatGraphView: View {
    let data: [Double]
    let color: Color
    let minRange: Double
    let maxRange: Double

    var chartPoints: [(index: Int, value: Double)] {
        data.enumerated().map { ($0, $1) }
    }

    var body: some View {
        Chart {
            ForEach(chartPoints, id: \.index) { point in
                AreaMark(
                    x: .value("t", point.index),
                    y: .value("v", point.value)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [color.opacity(0.35), color.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("t", point.index),
                    y: .value("v", point.value)
                )
                .foregroundStyle(color)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: minRange...maxRange)
        .clipped()
    }
}
