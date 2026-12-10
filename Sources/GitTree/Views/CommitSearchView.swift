import SwiftUI
import GitTreeCore

struct CommitSearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var author = ""
    @State private var path = ""
    @State private var hasSearched = false
    @FocusState private var queryFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            content
        }
        .background(Color.appPanel)
        .onAppear {
            query = model.logFilters.search
            author = model.logFilters.author
            path = model.logFilters.path
            hasSearched = !query.isEmpty || !author.isEmpty || !path.isEmpty
            focusQuery()
        }
        .onChange(of: model.focusSearchToken) { _, _ in
            focusQuery()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.appAccent)
            Text("搜索提交")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.appText)
            if hasSearched {
                Text("\(model.log.count) 条结果")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    private var searchBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                TextField("提交说明、哈希…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($queryFocused)
                    .onSubmit { performSearch() }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
                Button("搜索") { performSearch() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(searchDisabled)
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8))

            HStack(spacing: 8) {
                SearchField(icon: "person", placeholder: "作者", text: $author, onSubmit: performSearch)
                SearchField(icon: "doc.text", placeholder: "路径", text: $path, onSubmit: performSearch)
                if hasSearched {
                    Button("清除过滤") {
                        query = ""
                        author = ""
                        path = ""
                        hasSearched = false
                        Task { await model.setLogFilters { $0.search = ""; $0.author = ""; $0.path = "" } }
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appSecondary)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var content: some View {
        if !hasSearched {
            VStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Color.appTertiary)
                Text("输入关键词搜索提交")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.appSecondary)
                Text("可以按提交说明/哈希、作者或路径过滤。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.logLoading {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.log.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Color.appTertiary)
                Text("没有匹配的提交")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.appSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.log) { commit in
                        Button {
                            Task { await model.selectCommit(commit.hash) }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appTertiary)
                                    .frame(width: 14)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(commit.subject.isEmpty ? "(无提交说明)" : commit.subject)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Color.appText)
                                        .lineLimit(1)
                                    HStack(spacing: 8) {
                                        Text(String(commit.hash.prefix(8)))
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(Color.appTertiary)
                                        Text(commit.author.name)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(Color.appTertiary)
                                        Text(Format.date(commit.author.date))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(Color.appTertiary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(model.selectedCommitHash == commit.hash ? Color.appSelection : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.appBorder.opacity(0.4)).frame(height: 0.5)
                        }
                    }
                }
            }
        }
    }

    private var searchDisabled: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func performSearch() {
        guard !searchDisabled else { return }
        hasSearched = true
        Task {
            await model.setLogFilters { filters in
                filters.search = query.trimmingCharacters(in: .whitespacesAndNewlines)
                filters.author = author.trimmingCharacters(in: .whitespacesAndNewlines)
                filters.path = path.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    private func focusQuery() {
        DispatchQueue.main.async {
            queryFocused = true
        }
    }
}

private struct SearchField: View {
    var icon: String
    var placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 10.5))
                .onSubmit(onSubmit)
        }
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(Color.appSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
    }
}