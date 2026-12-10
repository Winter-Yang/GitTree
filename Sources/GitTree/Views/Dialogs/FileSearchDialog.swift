import SwiftUI
import AppKit
import GitTreeCore

struct FileSearchDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var caseSensitive = false
    @State private var wholeWord = false
    @State private var matches: [FileSearchMatch] = []
    @State private var searching = false
    @State private var error: String?
    @State private var viewer: FileViewerRequest?
    @State private var searchID = UUID()
    @FocusState private var queryFocused: Bool

    var body: some View {
        DialogWindow(title: "在文件中搜索", subtitle: "搜索当前工作树中已跟踪的文本文件", width: 780, height: 580) {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appTertiary)
                        TextField("搜索文本（按字面匹配）", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .focused($queryFocused)
                            .onSubmit { startSearch() }
                        if searching {
                            ProgressView().controlSize(.mini).scaleEffect(0.9)
                        }
                        Button("搜索") { startSearch() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || searching)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8))
                    HStack(spacing: 12) {
                        Toggle("区分大小写", isOn: $caseSensitive)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 10))
                        Toggle("全词匹配", isOn: $wholeWord)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 10))
                        Spacer()
                        Text("最多显示 1000 条结果")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.appTertiary)
                    }
                }
                .padding(14)
                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                if let error {
                    VStack(spacing: 0) {
                        DialogErrorBanner(message: error).padding(12)
                        Spacer()
                    }
                } else if searching && matches.isEmpty {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if matches.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(Color.appTertiary)
                        Text(query.isEmpty ? "输入文本开始搜索" : "没有匹配结果")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(matches) { match in
                                Button {
                                    viewer = FileViewerRequest(path: match.path, line: match.line)
                                } label: {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 10))
                                            .foregroundStyle(Color.appTertiary)
                                            .frame(width: 16, height: 16)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(match.path)
                                                    .font(AppFont.monoSmall)
                                                    .foregroundStyle(Color.appText)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Text("L\(match.line)")
                                                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                                                    .foregroundStyle(Color.appTertiary)
                                                Spacer()
                                            }
                                            Text(match.lineText)
                                                .font(AppFont.monoSmall)
                                                .foregroundStyle(Color.appSecondary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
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
        } footer: {
            Text(matches.isEmpty ? "" : "\(matches.count) 条结果")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            queryFocused = true
        }
        .sheet(item: $viewer) { request in
            FileViewerSheet(path: request.path, line: request.line)
                .environmentObject(model)
        }
    }

    private func startSearch() {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        let id = UUID()
        searchID = id
        searching = true
        error = nil
        Task {
            let result = await model.searchFiles(query: value, caseSensitive: caseSensitive, wholeWord: wholeWord)
            guard id == searchID else { return }
            matches = result.matches
            error = result.error
            searching = false
        }
    }
}

private struct FileViewerRequest: Identifiable {
    var id: String { "\(path):\(line)" }
    var path: String
    var line: Int
}