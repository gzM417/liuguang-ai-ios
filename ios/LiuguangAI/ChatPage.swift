import SwiftUI
import UIKit

struct ChatMsg: Identifiable {
    let id = UUID()
    let user: Bool
    var text: String
    var streaming = false
}

struct ChatPage: View {
    @EnvironmentObject var model: AppModel
    @State private var messages: [ChatMsg] = []
    @State private var input = ""
    @State private var generating = false
    @State private var maxTokens = 512
    @FocusState private var inputFocused: Bool
    private let lens = [256, 512, 1024]

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 0) {
                HStack {
                    PageHeader(icon: "sparkles", title: "流光 AI", subtitle: model.llmModelName ?? "未加载对话模型")
                    Menu {
                        ForEach(lens, id: \.self) { l in
                            Button("回复长度 \(l)" + (l == maxTokens ? " ✓" : "")) { maxTokens = l }
                        }
                        Divider()
                        Button(role: .destructive) { messages.removeAll() } label: { Label("清空对话", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(Palette.sub)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 6)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            if messages.isEmpty { emptyState }
                            ForEach(messages) { m in bubble(m) }
                            if generating, let last = messages.last, last.text.isEmpty {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.8)
                                    Text("正在思考…").font(.system(size: 13)).foregroundColor(Palette.sub)
                                    Spacer()
                                }
                                .padding(.horizontal, 4)
                                .id("typing")
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 20)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: messages.count) { _ in scrollBottom(proxy) }
                    .onChange(of: messages.last?.text ?? "") { _ in
                        if generating { scrollBottom(proxy) }
                    }
                }

                inputBar
            }
        }
    }

    private func scrollBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            if let last = messages.last {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Palette.indigo.opacity(0.10)).frame(width: 84, height: 84)
                Image(systemName: "brain.head.profile").font(.system(size: 36, weight: .semibold)).foregroundColor(Palette.indigo)
            }
            Text("本地运行 · 离线可答").font(.system(size: 19, weight: .bold)).foregroundColor(Palette.ink)
            Text(model.llmModelName == nil ? "先去「模型」页下载并加载 DeepSeek 1.5B，激活后就能离线提问" : "模型已就绪，试试问它一个问题")
                .font(.system(size: 13)).foregroundColor(Palette.sub).multilineTextAlignment(.center)
            VStack(spacing: 8) {
                ForEach(["帮我讲解一道数学题", "用三句话解释什么是黑洞", "给我写一段搞笑的自我介绍"], id: \.self) { s in
                    Button(action: { input = s; send() }) { Text(s) }
                        .buttonStyle(SoftButton())
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .card(20)
    }

    private func bubble(_ m: ChatMsg) -> some View {
        HStack {
            if m.user { Spacer(minLength: 48) }
            Text(displayText(m))
                .font(.system(size: 15.5))
                .foregroundColor(m.user ? .white : Palette.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(bubbleBg(m.user))
                .textSelection(.enabled)
            if !m.user { Spacer(minLength: 48) }
        }
        .id(m.id)
    }

    @ViewBuilder
    private func bubbleBg(_ user: Bool) -> some View {
        if user {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.grad)
        } else {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 4)
        }
    }

    private func displayText(_ m: ChatMsg) -> String {
        if m.user { return m.text }
        let s = m.text
        if let r = s.range(of: "</think>") {
            return String(s[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.contains("<think>") { return "思考中…" }
        return s
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("给本地模型发消息…", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .font(.system(size: 15))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white).shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 2))
                .focused($inputFocused)
            Button(action: { if generating { stop() } else { send() } }) {
                Image(systemName: generating ? "stop.fill" : "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(generating ? AnyShapeStyle(Color.red.opacity(0.85)) : AnyShapeStyle(Palette.grad)))
            }
            .disabled(!generating && input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || generating { return }
        guard model.llmModelName != nil else {
            model.showToast("请先在「模型」页下载并加载对话模型")
            return
        }
        input = ""
        messages.append(ChatMsg(user: true, text: text))
        var placeholder = ChatMsg(user: false, text: "")
        placeholder.streaming = true
        messages.append(placeholder)
        generating = true
        let aiId = placeholder.id

        var payload: [[String: String]] = []
        for (i, m) in messages.enumerated() where i < messages.count - 1 {
            if m.user {
                payload.append(["role": "user", "content": m.text])
            } else {
                let clean = stripThink(m.text).trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { payload.append(["role": "assistant", "content": clean]) }
            }
        }

        model.generate(messages: payload, maxTokens: maxTokens, temperature: 0.6, topP: 0.95, topK: 40, seed: UInt32.random(in: 0...UInt32.max), onToken: { piece in
            if let idx = messages.firstIndex(where: { $0.id == aiId }) {
                messages[idx].text += piece
            }
        }, onDone: { err in
            if let idx = messages.firstIndex(where: { $0.id == aiId }) {
                messages[idx].streaming = false
                if let e = err, messages[idx].text.isEmpty { messages[idx].text = "（出错了：\(e)）" }
            }
            generating = false
        })
    }

    private func stop() {
        model.cancelLLM()
    }
}
