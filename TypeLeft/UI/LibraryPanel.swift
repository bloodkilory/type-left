import SwiftUI

/// 目录面板：默认列出当前这本书的章节，点“书架”换到书的列表。
struct LibraryPanel: View {
    let model: AppModel

    private enum Target: Equatable {
        case book(UUID)
        case chapter(UUID)
    }

    @State private var isShowingShelf = false
    @State private var renameTarget: Target?
    @State private var renameText = ""
    @State private var isRenaming = false
    @State private var deleteTarget: Target?
    @State private var isConfirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 22)
                .padding(.top, 50)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
            if isShowingShelf {
                shelfList
            } else {
                chapterList
            }
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
            footer
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
        }
        .foregroundStyle(Theme.chrome)
        .background(Theme.panel)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(width: 1)
        }
        .background {
            // Esc 收起面板
            Button("") { model.isLibraryOpen = false }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
        }
        .alert("重命名", isPresented: $isRenaming) {
            TextField("名称", text: $renameText)
            Button("好") { commitRename() }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(deleteTitle, isPresented: $isConfirmingDelete) {
            Button("移到废纸篓", role: .destructive) { commitDelete() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("文件会移到废纸篓，可以从那里找回。")
        }
    }

    // MARK: 头部

    @ViewBuilder
    private var header: some View {
        if isShowingShelf {
            VStack(alignment: .leading, spacing: 8) {
                Text("书架")
                    .font(Fonts.label(24))
                Text("\(model.books.count) 本")
                    .font(Fonts.label(13))
                    .foregroundStyle(Theme.chromeDim)
            }
        } else if let book = model.currentBook {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    isShowingShelf = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .semibold))
                        Text("书架")
                            .font(Fonts.label(13))
                    }
                    .foregroundStyle(Theme.chromeDim)
                }
                .buttonStyle(TextButtonStyle())
                .offset(x: -TextButtonStyle.inset)

                Text(book.title)
                    .font(Fonts.label(24))
                    .lineLimit(2)
                    .contextMenu {
                        Button("重命名…") { beginRename(.book(book.id), current: book.title) }
                    }
                (Text("\(book.chapters.count) 章") + Text(verbatim: " · ") + Text("\(book.totalCount) 字"))
                    .font(Fonts.label(13))
                    .foregroundStyle(Theme.chromeDim)
            }
        }
    }

    // MARK: 列表

    private var chapterList: some View {
        List {
            if let book = model.currentBook {
                ForEach(Array(book.chapters.enumerated()), id: \.element.id) { offset, chapter in
                    LibraryRow(
                        number: offset + 1, title: chapter.title,
                        detail: chapter.count.formatted(), isCurrent: chapter.id == model.currentChapterID
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectChapter(chapter.id)
                        model.isLibraryOpen = false
                    }
                    .contextMenu {
                        Button("重命名…") { beginRename(.chapter(chapter.id), current: chapter.title) }
                        Button("删除…", role: .destructive) { beginDelete(.chapter(chapter.id)) }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
                }
                .onMove { model.moveChapters(from: $0, to: $1) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var shelfList: some View {
        List {
            ForEach(Array(model.books.enumerated()), id: \.element.id) { offset, book in
                LibraryRow(
                    number: offset + 1, title: book.title,
                    detail: String(localized: "\(book.chapters.count) 章"), isCurrent: book.id == model.currentBookID
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    model.selectBook(book.id)
                    isShowingShelf = false
                }
                .contextMenu {
                    Button("重命名…") { beginRename(.book(book.id), current: book.title) }
                    Button("删除…", role: .destructive) { beginDelete(.book(book.id)) }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var footer: some View {
        Button {
            if isShowingShelf {
                model.addBook()
                isShowingShelf = false
            } else {
                model.addChapter()
                model.isLibraryOpen = false
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                Text(isShowingShelf ? "新建一本书" as LocalizedStringKey : "新建章节")
                    .font(Fonts.label(15))
            }
        }
        .buttonStyle(TextButtonStyle())
        .offset(x: -TextButtonStyle.inset)
    }

    // MARK: 重命名与删除

    private func beginRename(_ target: Target, current: String) {
        renameTarget = target
        renameText = current
        isRenaming = true
    }

    private func commitRename() {
        switch renameTarget {
        case .book(let id): model.renameBook(id, to: renameText)
        case .chapter(let id): model.renameChapter(id, to: renameText)
        case nil: break
        }
        renameTarget = nil
    }

    private func beginDelete(_ target: Target) {
        deleteTarget = target
        isConfirmingDelete = true
    }

    private func commitDelete() {
        switch deleteTarget {
        case .book(let id): model.deleteBook(id)
        case .chapter(let id): model.deleteChapter(id)
        case nil: break
        }
        deleteTarget = nil
    }

    private var deleteTitle: String {
        switch deleteTarget {
        case .book(let id):
            String(localized: "删除《\(model.books.first { $0.id == id }?.title ?? "")》和它的全部章节？")
        case .chapter(let id):
            String(localized: "删除「\(model.currentBook?.chapters.first { $0.id == id }?.title ?? "")」？")
        case nil:
            ""
        }
    }
}

private struct LibraryRow: View {
    let number: Int
    let title: String
    let detail: String
    let isCurrent: Bool

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(String(format: "%02d", number))
                .font(Fonts.mono(13))
                .foregroundStyle(isCurrent ? Theme.amberRGB.color : Theme.chromeFaint)
            Text(title)
                .font(Fonts.label(16))
                .lineLimit(1)
                .foregroundStyle(isCurrent ? Theme.chrome : Theme.chrome.opacity(0.78))
            Spacer(minLength: 8)
            Text(detail)
                .font(Fonts.mono(13))
                .monospacedDigit()
                .foregroundStyle(Theme.chromeDim)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            Color.white.opacity(isCurrent ? 0.08 : (isHovered ? 0.045 : 0)),
            in: RoundedRectangle(cornerRadius: 7)
        )
        .onHover { isHovered = $0 }
    }
}
