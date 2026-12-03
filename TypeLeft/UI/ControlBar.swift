import SwiftUI

/// 底部的控件：灯光、扩散、照射范围三个带刻度的滑杆，白天 / 黑夜开关，外观面板的按钮。
/// 打字时整排淡出（只改透明度，位置不动），动一下鼠标再出现。
struct ControlBar: View {
    @Bindable var model: AppModel

    var body: some View {
        let lamp = model.lamp
        HStack(alignment: .bottom, spacing: 28) {
            // 白天不开灯，三个滑杆隐去，位置留着，右边两个按钮不会跟着跳
            Group {
                SliderGroup(title: "灯光", value: lamp.levelName, index: $model.lampLevel)
                SliderGroup(title: "扩散", value: "\(Int(lamp.spread))°", index: $model.lampSpreadIndex)
                SliderGroup(title: "照射范围", value: "\(lamp.rangePercent)%", index: $model.lampRangeIndex)
            }
            .opacity(lamp.isOn ? 1 : 0)
            .allowsHitTesting(lamp.isOn)
            .accessibilityHidden(!lamp.isOn)

            HStack(spacing: 2) {
                DayNightToggle(isNight: $model.isNight)
                AppearanceButton(isOpen: $model.isAppearanceOpen, isNight: lamp.isOn)
            }
            // 让图标的中线和滑杆对齐
            .offset(y: 4)
        }
        // 白天纸面是亮的，控件换深色
        .foregroundStyle(lamp.isOn ? Theme.chrome : Theme.chromeOnLight)
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 30)
        .contentShape(Rectangle())
        .onHover { model.isPointerOverControls = $0 }
        .accessibilityElement(children: .contain)
        .opacity(model.controlsVisible ? 1 : 0)
        .allowsHitTesting(model.controlsVisible)
        .animation(.easeInOut(duration: model.controlsVisible ? 0.18 : 0.45), value: model.controlsVisible)
        .animation(.easeInOut(duration: 0.2), value: lamp.isOn)
    }
}

private struct SliderGroup: View {
    let title: LocalizedStringKey
    let value: String
    @Binding var index: Int

    var body: some View {
        VStack(spacing: 12) {
            // 数值栏定宽：数字变长变短，标题和滑杆都不动
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(title)
                    .font(Fonts.label(15))
                Spacer(minLength: 0)
                Text(value)
                    .font(Fonts.mono(14))
                    .monospacedDigit()
                    .frame(width: 52, alignment: .trailing)
                    .opacity(0.8)
            }
            NotchedSlider(index: $index, steps: LampSettings.steps)
                .accessibilityLabel(title)
        }
        .frame(width: 140)
    }
}

/// 一条带刻度的细线和一个小滑块，吸附到刻度。
private struct NotchedSlider: View {
    @Binding var index: Int
    let steps: Int

    private static let inset: CGFloat = 6
    private static let thumbSize = CGSize(width: 11, height: 24)

    var body: some View {
        GeometryReader { proxy in
            let usable = max(proxy.size.width - Self.inset * 2, 1)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let midY = size.height / 2
                    var path = Path()
                    path.move(to: CGPoint(x: Self.inset, y: midY))
                    path.addLine(to: CGPoint(x: size.width - Self.inset, y: midY))
                    for step in 0...steps {
                        let x = Self.inset + usable * CGFloat(step) / CGFloat(steps)
                        let half: CGFloat = (step == 0 || step == steps) ? 7 : 4
                        path.move(to: CGPoint(x: x, y: midY - half))
                        path.addLine(to: CGPoint(x: x, y: midY + half))
                    }
                    context.stroke(path, with: .foreground, lineWidth: 1)
                }
                .opacity(0.6)

                RoundedRectangle(cornerRadius: 3)
                    .frame(width: Self.thumbSize.width, height: Self.thumbSize.height)
                    .overlay {
                        Capsule()
                            .fill(Color.black.opacity(0.55))
                            .frame(width: 1.5, height: 12)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(
                        x: Self.inset + usable * CGFloat(index) / CGFloat(steps) - Self.thumbSize.width / 2,
                        y: (proxy.size.height - Self.thumbSize.height) / 2
                    )
                    .animation(.snappy(duration: 0.14), value: index)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let t = (drag.location.x - Self.inset) / usable
                        let snapped = min(max(Int((t * CGFloat(steps)).rounded()), 0), steps)
                        if snapped != index { index = snapped }
                    }
            )
        }
        .frame(height: 26)
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { Double(index) }, set: { index = Int($0.rounded()) }),
                in: 0...Double(steps), step: 1
            )
        }
    }
}

/// 白天 / 黑夜。图标是当前的状态：黑夜是月牙，白天是太阳。
private struct DayNightToggle: View {
    @Binding var isNight: Bool

    var body: some View {
        Button {
            isNight.toggle()
        } label: {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                if isNight {
                    let outer = Path(ellipseIn: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))
                    let bite = Path(ellipseIn: CGRect(x: center.x - 3.5, y: center.y - 12.5, width: 18, height: 18))
                    context.fill(outer.subtracting(bite), with: .foreground)
                } else {
                    var rays = Path()
                    for i in 0..<8 {
                        let angle = Double(i) * .pi / 4
                        rays.move(to: CGPoint(x: center.x + cos(angle) * 10, y: center.y + sin(angle) * 10))
                        rays.addLine(to: CGPoint(x: center.x + cos(angle) * 13.5, y: center.y + sin(angle) * 13.5))
                    }
                    context.stroke(rays, with: .foreground, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - 6.5, y: center.y - 6.5, width: 13, height: 13)),
                        with: .foreground
                    )
                }
            }
            .frame(width: 30, height: 30)
        }
        .buttonStyle(TextButtonStyle())
        .help(isNight ? Text("切换到白天") : Text("切换到黑夜"))
        .accessibilityLabel("黑夜模式")
        .accessibilityValue(isNight ? Text("开") : Text("关"))
    }
}

/// 打开灯头材质、挂饰、纸张的面板。
private struct AppearanceButton: View {
    @Binding var isOpen: Bool
    let isNight: Bool

    /// 打开时换成琥珀色；白天纸面亮，用深一点的。
    private var tint: Color {
        if isOpen { return isNight ? Theme.amberRGB.color : RGB(168, 98, 18).color }
        return isNight ? Theme.chrome : Theme.chromeOnLight
    }

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            Image(systemName: "paintpalette")
                .font(.system(size: 19, weight: .light))
                .frame(width: 30, height: 30)
                .foregroundStyle(tint)
        }
        .buttonStyle(TextButtonStyle())
        .help("外观")
        .accessibilityLabel("外观")
    }
}
