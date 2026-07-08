import SwiftUI
import PhotosUI

/// 外観設定シート。背景・ノードの形・ラベル位置・レイアウト・効果を切り替える。
struct SettingsSheet: View {
    @ObservedObject var settings: AppSettings

    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var showGuide = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    backgroundSection
                    nodeShapeSection
                    labelSection
                    layoutSection
                    effectSection
                    guideSection
                }
                .padding(20)
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
        .sheet(isPresented: $showGuide) {
            GestureGuideSheet()
                .preferredColorScheme(settings.colorScheme)
        }
        .onChange(of: pickerItem) {
            guard let item = pickerItem else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    settings.setBackgroundImage(data)
                }
                pickerItem = nil
            }
        }
    }

    // MARK: - 背景

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("背景")
            HStack(spacing: 10) {
                backgroundOption(.dark) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(red: 0.055, green: 0.06, blue: 0.09))
                }
                backgroundOption(.light) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(red: 0.96, green: 0.96, blue: 0.97))
                }
                backgroundOption(.image) {
                    if let image = settings.backgroundImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.primary.opacity(0.06))
                            .overlay {
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
            }

            if settings.backgroundStyle == .image || settings.backgroundImage != nil {
                HStack(spacing: 12) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(settings.backgroundImage == nil ? "写真を選ぶ" : "写真を変更", systemImage: "photo.on.rectangle")
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                    }
                    .tint(Theme.accent)
                    if settings.backgroundImage != nil {
                        Button(role: .destructive) {
                            settings.removeBackgroundImage()
                        } label: {
                            Label("画像を削除", systemImage: "trash")
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func backgroundOption(_ style: AppSettings.BackgroundStyle, @ViewBuilder preview: () -> some View) -> some View {
        let isSelected = settings.backgroundStyle == style
        return Button {
            // 画像未設定でも「画像」を選べる(写真を選んだ時点で反映される)
            settings.backgroundStyle = style
        } label: {
            VStack(spacing: 6) {
                preview()
                    .frame(height: 56)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                isSelected ? Theme.accent : Color.primary.opacity(0.12),
                                lineWidth: isSelected ? 2 : 1
                            )
                    }
                Text(style.label)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("背景 \(style.label)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - ノードの形

    private var nodeShapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("ノードの形")
            HStack(spacing: 10) {
                ForEach(AppSettings.NodeShape.allCases) { shape in
                    choiceButton(
                        isSelected: settings.nodeShape == shape,
                        accessibilityLabel: "ノードの形 \(shape.label)",
                        action: { settings.nodeShape = shape }
                    ) {
                        VStack(spacing: 6) {
                            Image(systemName: shape.icon)
                                .font(.system(size: shape == .wide ? 16 : 20))
                                .foregroundStyle(settings.nodeShape == shape ? Theme.accent : .secondary)
                                .frame(height: 26)
                            Text(shape.label)
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .foregroundStyle(settings.nodeShape == shape ? .primary : .secondary)
                        }
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    // MARK: - ラベル位置

    private var labelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("フォルダ名の表示")
            HStack(spacing: 10) {
                ForEach(AppSettings.LabelStyle.allCases) { style in
                    choiceButton(
                        isSelected: settings.labelStyle == style,
                        accessibilityLabel: "フォルダ名を\(style.label)に表示",
                        action: { settings.labelStyle = style }
                    ) {
                        Text(style.label)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(settings.labelStyle == style ? .primary : .secondary)
                            .padding(.vertical, 12)
                    }
                }
            }
            Text("「ノードの中」では文字が収まるようにノードが少し大きくなります")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - レイアウト

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("レイアウト")
            VStack(alignment: .leading, spacing: 8) {
                Text("ノードの引き合う力")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $settings.attraction, in: 0.4...2.0)
                        .tint(Theme.accent)
                        .accessibilityLabel("ノードの引き合う力")
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("強くするほど、つながったフォルダ同士が近くに寄り集まります")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - 見た目の効果

    private var effectSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("効果")
            settingToggle(
                "ノードを発光させる",
                description: "OFFにするとグローが消え、すっきりした見た目になります",
                isOn: $settings.nodeGlow
            )
            settingToggle(
                "リンク線を粘りのある糸にする",
                description: "納豆の糸のように親側が太く、中央がくびれて子側へ細く伸びます",
                isOn: $settings.taperedEdges
            )
        }
    }

    // MARK: - その他

    private var guideSection: some View {
        Button {
            showGuide = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle")
                    .foregroundStyle(Theme.accent)
                Text("操作ガイドを見る")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 共通部品

    private var cardBackground: some ShapeStyle {
        Color.primary.opacity(0.05)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    /// 横並びの選択肢ボタン(選択中はアクセント枠)
    private func choiceButton(
        isSelected: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> some View
    ) -> some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity)
                .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// タイトル+説明つきのトグルカード
    private func settingToggle(_ title: String, description: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                Text(description)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .tint(Theme.accent)
        .padding(14)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
    }
}
