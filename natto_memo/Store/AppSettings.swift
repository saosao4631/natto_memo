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

    @Published var backgroundStyle: BackgroundStyle {
        didSet { defaults.set(backgroundStyle.rawValue, forKey: Keys.backgroundStyle) }
    }
    @Published var nodeShape: NodeShape {
        didSet { defaults.set(nodeShape.rawValue, forKey: Keys.nodeShape) }
    }
    /// リンク線の親側を太くして親→子の向きを見せる
    @Published var taperedEdges: Bool {
        didSet { defaults.set(taperedEdges, forKey: Keys.taperedEdges) }
    }
    @Published private(set) var backgroundImage: UIImage?

    private enum Keys {
        static let backgroundStyle = "settings.backgroundStyle"
        static let nodeShape = "settings.nodeShape"
        static let taperedEdges = "settings.taperedEdges"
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
