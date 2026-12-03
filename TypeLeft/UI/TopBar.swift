import SwiftUI

/// 左上角的返回箭头（打开目录）和右上角的字数。
struct TopBar: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .center) {
            Button {
                model.isLibraryOpen.toggle()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 19, weight: .light))
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(TextButtonStyle())
            .help("目录")
            .accessibilityLabel("目录")

            Spacer()

            CounterButton(model: model)
        }
        .foregroundStyle(Theme.chrome)
        .padding(.horizontal, 30 - TextButtonStyle.inset)
        .padding(.top, 14)
    }
}

/// 本章字数。点开看全书的统计。
private struct CounterButton: View {
    let model: AppModel
    @State private var isShowingStats = false

    var body: some View {
        Button {
            isShowingStats = true
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(model.count.formatted())
                    .font(Fonts.mono(16))
                    .monospacedDigit()
                // 只是单位：英文分单复数，系统要求单复数的写法里带上数字，所以拆成两条
                Text(model.count == 1 ? "unit.word.one" : "字" as LocalizedStringKey)
                    .font(Fonts.label(14))
                    .opacity(0.7)
            }
        }
        .buttonStyle(TextButtonStyle())
        .help("本章字数")
        .popover(isPresented: $isShowingStats, arrowEdge: .bottom) {
            StatsPopover(model: model)
        }
    }
}

private struct StatsPopover: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatRow(label: "本章", value: String(localized: "\(model.count) 字"))
            StatRow(label: "全书", value: String(localized: "\(bookTotal) 字"))
            StatRow(label: "章节", value: String(localized: "\(model.currentBook?.chapters.count ?? 1) 章"))
        }
        .padding(16)
        .frame(width: 200)
    }

    /// 全书字数：其他各章用已保存的数，当前章用实时的数。
    private var bookTotal: Int {
        guard let book = model.currentBook else { return model.count }
        let others = book.chapters.filter { $0.id != model.currentChapterID }.reduce(0) { $0 + $1.count }
        return others + model.count
    }
}

private struct StatRow: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(Fonts.label(13))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(Fonts.mono(14))
                .monospacedDigit()
        }
    }
}
