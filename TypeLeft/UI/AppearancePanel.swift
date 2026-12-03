import SwiftUI

/// 外观面板：灯头材质、挂饰、纸张。从右侧滑出，和左侧的目录对称；
/// 不压暗画面，选了立刻能在纸上看到效果。
struct AppearancePanel: View {
    @Bindable var model: AppModel

    /// 可选的灯头材质，三个一行。
    private static let materialRows: [[HeadMaterial]] = stride(from: 0, to: HeadArt.availableMaterials.count, by: 3).map {
        Array(HeadArt.availableMaterials[$0..<min($0 + 3, HeadArt.availableMaterials.count)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("外观")
                .font(Fonts.label(24))
                .padding(.top, 50)
                .padding(.bottom, 20)

            PanelSection(title: "灯头", detail: model.headMaterial.title) {
                // 不用按需加载的网格：它的格子不跟着面板一起滑，会先出现在终点、浮在纸上
                Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
                    ForEach(Self.materialRows, id: \.first) { row in
                        GridRow {
                            ForEach(row) { material in
                                Tile(isSelected: model.headMaterial == material, name: material.title) {
                                    model.headMaterial = material
                                } content: {
                                    ArtImage(image: ArtThumbnails.pill(material), size: CGSize(width: 70, height: 37.5))
                                        .frame(width: 72)
                                }
                            }
                        }
                    }
                }
            }
            PanelSection(title: "挂饰", detail: model.charm.title) {
                HStack(spacing: 5) {
                    ForEach(Charm.allCases) { charm in
                        Tile(isSelected: model.charm == charm, name: charm.title) {
                            model.charm = charm
                        } content: {
                            if charm == .none {
                                NoneMark()
                                    .frame(width: 40, height: 64)
                            } else {
                                ArtImage(image: ArtThumbnails.charm(charm), size: CGSize(width: 36, height: 64))
                                    .frame(width: 40, height: 64)
                            }
                        }
                    }
                }
            }
            PanelSection(title: "纸张", detail: model.paperTone.title) {
                HStack(spacing: 5) {
                    ForEach(PaperTone.allCases) { tone in
                        Tile(isSelected: model.paperTone == tone, name: tone.title) {
                            model.paperTone = tone
                        } content: {
                            Circle()
                                .fill(tone.day.color)
                                .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                                .frame(width: 26, height: 26)
                                .frame(width: 40, height: 36)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(width: 280, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.chrome)
        .background(Theme.panel)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(width: 1)
        }
        .background {
            // Esc 收起面板
            Button("") { model.isAppearanceOpen = false }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
        }
    }
}

/// 一节：标题和当前选中项的名字在同一条基线上，下面是可选的格子。
private struct PanelSection<Content: View>: View {
    let title: LocalizedStringKey
    let detail: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(Fonts.label(15))
                Spacer()
                Text(detail)
                    .font(Fonts.label(13))
                    .foregroundStyle(Theme.chromeDim)
            }
            content
        }
        .padding(.bottom, 22)
    }
}

/// 一个可选的格子。选中的描一圈琥珀色。
private struct Tile<Content: View>: View {
    let isSelected: Bool
    let name: String
    let action: () -> Void
    @ViewBuilder let content: Content

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            content
                .padding(2)
                .background(
                    Color.white.opacity(isSelected ? 0.07 : (isHovered ? 0.05 : 0)),
                    in: RoundedRectangle(cornerRadius: 9)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Theme.amberRGB.color.opacity(isSelected ? 0.9 : 0), lineWidth: 1.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ArtImage: View {
    let image: CGImage?
    let size: CGSize

    var body: some View {
        if let image {
            Image(decorative: image, scale: 2)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
        } else {
            Color.clear
                .frame(width: size.width, height: size.height)
        }
    }
}

/// “不挂”：一个空环加一道斜杠。
private struct NoneMark: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let ring = Path(ellipseIn: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))
            context.stroke(ring, with: .foreground, lineWidth: 1.4)
            var slash = Path()
            slash.move(to: CGPoint(x: center.x - 7, y: center.y + 7))
            slash.addLine(to: CGPoint(x: center.x + 7, y: center.y - 7))
            context.stroke(slash, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        .opacity(0.45)
    }
}

/// 面板里用的小图，画一次就留着。
enum ArtThumbnails {
    /// 启动后空闲时把所有小图先画好，面板第一次打开就不用现画、滑出来不会卡。每画一张让一下主线程。
    static func warmUp() async {
        try? await Task.sleep(for: .seconds(1.5))
        for material in HeadArt.availableMaterials {
            _ = pill(material)
            await Task.yield()
        }
        for charm in Charm.allCases where charm != .none {
            _ = self.charm(charm)
            await Task.yield()
        }
    }

    private static var pills: [HeadMaterial: CGImage] = [:]
    private static var charms: [Charm: CGImage] = [:]

    static func pill(_ material: HeadMaterial) -> CGImage? {
        if let cached = pills[material] { return cached }
        let image = HeadArt.pill(material, night: false, scale: 2)
        pills[material] = image
        return image
    }

    static func charm(_ charm: Charm) -> CGImage? {
        if let cached = charms[charm] { return cached }
        let image = HeadArt.charm(charm, scale: 2)
        charms[charm] = image
        return image
    }
}
