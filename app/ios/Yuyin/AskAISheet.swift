import SwiftUI

/// 问 AI（总结页底部的浮空胶囊点开）：近 30 天的原话 + 各段判断 + 灵感里找，回答带时间戳原话；好的回答一键存进灵感库（收藏）。
/// 服务端 POST /v1/ask（约 8 秒）。
struct AskAISheet: View {
    var seed: String = ""
    var changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var turns: [Turn] = []
    @State private var busy = false
    @FocusState private var focused: Bool

    struct Turn: Identifiable { let id = UUID(); let q: String; var r: AskResult?; var err: String?; var saved = false }
    static var presets: [String] { [String(localized: "汇总我最近关于产品的零碎想法"), String(localized: "我最近什么场景最容易压力高？"), String(localized: "从近两天的话里摘 3 个适合拍视频的开头")] }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if turns.isEmpty {
                            Text("从你近 30 天说过的话里找答案，带原话和时间。").font(.system(size: 13.5)).foregroundStyle(V5.sub)
                            ForEach(Self.presets, id: \.self) { p in
                                Button { send(p) } label: {
                                    HStack { Text(p).font(.system(size: 14, weight: .medium)).foregroundStyle(V5.ink).multilineTextAlignment(.leading); Spacer(); Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundStyle(V5.accent) }
                                        .padding(13).porcelain(16)
                                }.buttonStyle(.plain)
                            }
                        }
                        ForEach($turns) { $t in turn($t).id(t.id) }
                    }.padding(16)
                }
                .onChange(of: turns.count) { _, _ in if let l = turns.last { withAnimation { proxy.scrollTo(l.id, anchor: .top) } } }
            }
            .background(V5Background())
            .safeAreaInset(edge: .bottom) { input }
            .navigationTitle("问 AI").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } } }
            .onAppear { draft = seed; focused = seed.isEmpty }
        }
    }

    private func turn(_ t: Binding<Turn>) -> some View {
        let v = t.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack { Spacer(); Text(v.q).font(.system(size: 14.5)).foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 9).background(V5.accent, in: RoundedRectangle(cornerRadius: 16)) }
            if let r = v.r {
                VStack(alignment: .leading, spacing: 10) {
                    Text(r.answer).font(.system(size: 15)).foregroundStyle(V5.ink).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if !r.quotes.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(r.quotes) { q in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("[\(q.n)]").font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(V5.accent)
                                    Text("\(q.when) \(q.who)：\(q.text)").font(.system(size: 12.5)).foregroundStyle(V5.sub).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(V5.cardSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    }
                    HStack {
                        Spacer()
                        Button { Task { await save(t) } } label: {
                            Text(v.saved ? "★ 已存进灵感库" : "☆ 存进灵感库").font(.system(size: 12.5, weight: .bold)).foregroundStyle(v.saved ? V5.green : V5.accent)
                                .padding(.horizontal, 12).padding(.vertical, 6).background(v.saved ? V5.greenSoft : V5.accentSoft, in: Capsule())
                        }.buttonStyle(.plain).disabled(v.saved)
                    }
                }.padding(14).porcelain(18)
            } else if let e = v.err {
                Text(e).font(.system(size: 13.5)).foregroundStyle(V5.amber)
            } else {
                HStack(spacing: 8) { ProgressView(); Text("在翻你的记录…").font(.system(size: 13.5)).foregroundStyle(V5.sub) }.padding(.vertical, 6)
            }
        }
    }

    private var input: some View {
        HStack(spacing: 8) {
            TextField("问点什么…", text: $draft, axis: .vertical).lineLimit(1...4).focused($focused)
                .font(.system(size: 15)).padding(.horizontal, 14).padding(.vertical, 10).porcelain(20)
            Button { send(draft) } label: {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 40)
                    .background(draft.trimmingCharacters(in: .whitespaces).isEmpty || busy ? V5.faint : V5.accent, in: Circle())
            }.disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || busy)
        }.padding(.horizontal, 14).padding(.vertical, 8).background(.ultraThinMaterial)
    }

    private func send(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        draft = ""; busy = true; focused = false
        turns.append(Turn(q: q))
        let i = turns.count - 1
        Task {
            do { turns[i].r = try await V5API.send("/v1/ask", json: ["q": q], as: AskResult.self, timeout: 160) }
            catch { turns[i].err = String(localized: "没问成：\(error.localizedDescription)") }
            busy = false
        }
    }

    private func save(_ t: Binding<Turn>) async {
        guard let r = t.wrappedValue.r else { return }
        struct R: Decodable { let ok: Bool }
        let title = r.spark ?? String(t.wrappedValue.q.prefix(30))
        if (try? await V5API.send("/v1/sparks", json: ["quote": r.answer, "title": title, "origin": "ask", "saved": true, "topic": "问 AI"], as: R.self)) != nil {
            t.wrappedValue.saved = true
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            changed()
        }
    }
}
