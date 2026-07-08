import SwiftUI
import UIKit

/// 外観設定(背景・ノード形状・リンク線)。UserDefaults と画像ファイルで永続化する。
@MainActor
final class AppSettings: ObservableObject {
    enum BackgroundStyle: String, CaseIterable, Identifiable {
        case dark
        case light
        case image

        var id: String { rawValue }

        var label: String {
            switch self {
            case .dark: return "ダーク"
            case .light: return "ライト"
            case .image: return "画像"
            }
        }
    }

    enum NodeShape: String, CaseIterable, Identifiable {
        case circle
        case square
        case wide

        var id: String { rawValue }

        var label: String {
            switch self {
            case .circle: return "丸"
            case .square: return "四角"
            case .wide: return "横長"
            }
        }

        var icon: String {
            switch self {
            case .circle: return "circle.fill"
            case .square: return "square.fill"
            case .wide: return "rectangle.fill"
            }
        }
    }

    enum LabelStyle: String, CaseIterable, Identifiable {
        case below
        case inside

        var id: String { rawValue }

        var label: String {
            switch self {
            case .below: return "ノードの下"
            case .inside: return "ノードの中"
            }
        }
    }

    @Published var backgroundStyle: BackgroundStyle {
        didSet { defaults.set(backgroundStyle.rawValue, forKey: Keys.backgroundStyle) }
    }
    @Published var nodeShape: NodeShape {
        didSet { defaults.set(nodeShape.rawValue, forKey: Keys.nodeShape) }
    }
    /// リンク線を親側が太い「粘りのある糸」にして親→子の向きを見せる
    @Published var taperedEdges: Bool {
        didSet { defaults.set(taperedEdges, forKey: Keys.taperedEdges) }
    }
    /// フォルダ名の表示位置(ノードの下 / ノードの中)
    @Published var labelStyle: LabelStyle {
        didSet { defaults.set(labelStyle.rawValue, forKey: Keys.labelStyle) }
    }
    /// ノードのグロー(発光)表示
    @Published var nodeGlow: Bool {
        didSet { defaults.set(nodeGlow, forKey: Keys.nodeGlow) }
    }
    /// リンクしたノード同士が引き合う力。1.0 が標準(0.4=ゆるい 〜 2.0=強い)
    @Published var attraction: Double {
        didSet { defaults.set(attraction, forKey: Keys.attraction) }
    }
    @Published private(set) var backgroundImage: UIImage?

    private enum Keys {
        static let backgroundStyle = "settings.backgroundStyle"
        static let nodeShape = "settings.nodeShape"
        static let taperedEdges = "settings.taperedEdges"
        static let labelStyle = "settings.labelStyle"
        static let nodeGlow = "settings.nodeGlow"
        static let attraction = "settings.attraction"
    }

    private let defaults: UserDefaults
    private let imageURL: URL

    init(defaults: UserDefaults = .standard, imageDirectory: URL? = nil) {
        self.defaults = defaults
        self.imageURL = (imageDirectory ?? FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0])
            .appendingPathComponent("background_image.dat")

        backgroundStyle = BackgroundStyle(rawValue: defaults.string(forKey: Keys.backgroundStyle) ?? "") ?? .dark
        nodeShape = NodeShape(rawValue: defaults.string(forKey: Keys.nodeShape) ?? "") ?? .circle
        taperedEdges = defaults.bool(forKey: Keys.taperedEdges)
        labelStyle = LabelStyle(rawValue: defaults.string(forKey: Keys.labelStyle) ?? "") ?? .below
        // 未設定なら ON(bool(forKey:) は未設定を false にしてしまうため object で判定)
        nodeGlow = defaults.object(forKey: Keys.nodeGlow) as? Bool ?? true
        // 未設定(0)なら標準の 1.0
        let storedAttraction = defaults.double(forKey: Keys.attraction)
        attraction = storedAttraction == 0 ? 1.0 : min(max(storedAttraction, 0.4), 2.0)

        if let data = try? Data(contentsOf: imageURL) {
            backgroundImage = UIImage(data: data)
        }
        // 画像設定なのに画像がない(消えた等)ならダークに戻す
        if backgroundStyle == .image && backgroundImage == nil {
            backgroundStyle = .dark
        }
    }

    /// 選んだ写真を保存して背景に設定する
    func setBackgroundImage(_ data: Data) {
        guard let image = UIImage(data: data) else { return }
        try? data.write(to: imageURL, options: .atomic)
        backgroundImage = image
        backgroundStyle = .image
    }

    func removeBackgroundImage() {
        try? FileManager.default.removeItem(at: imageURL)
        backgroundImage = nil
        if backgroundStyle == .image {
            backgroundStyle = .dark
        }
    }

    /// キャンバスの線・ラベルを暗色で描くべきか(ライト背景のとき)
    var usesDarkInk: Bool {
        backgroundStyle == .light
    }

    /// UI 全体のカラースキーム(画像背景は暗い前提でダーク扱い)
    var colorScheme: ColorScheme {
        backgroundStyle == .light ? .light : .dark
    }
}
