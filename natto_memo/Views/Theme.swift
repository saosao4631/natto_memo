import SwiftUI
import UIKit

/// Obsidian のグラフビューを参考にしたダークテーマ
enum Theme {
    static let background = Color(red: 0.055, green: 0.06, blue: 0.09)
    static let backgroundGlow = Color(red: 0.10, green: 0.11, blue: 0.18)
    static let backgroundLight = Color(red: 0.94, green: 0.94, blue: 0.96)
    static let accent = Color(red: 0.55, green: 0.47, blue: 0.95)

    /// ノードのカラーパレット(colorIndex で参照)
    static let palette: [Color] = [
        Color(red: 0.55, green: 0.47, blue: 0.95), // violet
        Color(red: 0.35, green: 0.78, blue: 0.98), // sky
        Color(red: 0.98, green: 0.60, blue: 0.55), // coral
        Color(red: 0.45, green: 0.85, blue: 0.62), // mint
        Color(red: 0.98, green: 0.80, blue: 0.45), // amber
        Color(red: 0.90, green: 0.55, blue: 0.85), // pink
    ]

    /// VoiceOver 用のカラー名(palette と同順)
    static let paletteNames = ["バイオレット", "スカイ", "コーラル", "ミント", "アンバー", "ピンク"]

    /// ノード内ラベル用の文字色(palette と同順。明るい色には黒、暗い色には白)
    private static let onNodeLabels: [Color] = [
        .white,                    // violet
        Color.black.opacity(0.75), // sky
        Color.black.opacity(0.75), // coral
        Color.black.opacity(0.75), // mint
        Color.black.opacity(0.75), // amber
        Color.black.opacity(0.75), // pink
    ]

    static func labelOnNode(_ index: Int) -> Color {
        onNodeLabels[((index % onNodeLabels.count) + onNodeLabels.count) % onNodeLabels.count]
    }

    static func nodeColor(_ index: Int) -> Color {
        palette[((index % palette.count) + palette.count) % palette.count]
    }
}

/// 操作フィードバック用ハプティクス(シミュレータでは無音で無害)
enum Haptics {
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func rigid() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
}
