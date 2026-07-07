import SwiftUI
import PhotosUI

/// 外観設定シート。背景・ノードの形・リンク線の見た目を切り替える。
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
                    edgeSection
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
        Button {
            if style == .image && settings.backgroundImage == nil {
                // 画像未設定なら選択だけさせて、写真を選んだ時点で切り替わる
                settings.backgroundStyle = .image
            } else {
                settings.backgroundStyle = style
            }
        } label: {
            VStack(spacing: 6) {
                preview()
                    .frame(height: 56)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                settings.backgroundStyle == style ? Theme.accent : Color.primary.opacity(0.12),
                                lineWidth: settings.backgroundStyle == style ? 2 : 1
                            )
                    }
                Text(style.label)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(settings.backgroundStyle == style ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("背景 \(style.label)")
        .accessibilityAddTraits(settings.backgroundStyle == style ? .isSelected : [])
    }

    // MARK: - ノードの形

    private var nodeShapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("ノードの形")
            HStack(spacing: 10) {
                ForEach(AppSettings.NodeShape.allCases) { shape in
                    Button {
                        settings.nodeShape = shape
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: shape.icon)
                                .font(.system(size: shape == .wide ? 16 : 20))
                                .foregroundStyle(settings.nodeShape == shape ? Theme.accent : .secondary)
                                .frame(height: 26)
                            Text(shape.label)
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .foregroundStyle(settings.nodeShape == shape ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(
                                    settings.nodeShape == shape ? Theme.accent : .clear,
                                    lineWidth: 2
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ノードの形 \(shape.label)")
                    .accessibilityAddTraits(settings.nodeShape == shape ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - リンク線

    private var edgeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("リンク線")
            Toggle(isOn: $settings.taperedEdges) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("親側を太くする")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    Text("線が親フォルダ側で太く、子側で細くなり、つながりの向きが分かります")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            .padding(14)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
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
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}
