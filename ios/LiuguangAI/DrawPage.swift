import SwiftUI
import UIKit

struct DrawPage: View {
    @EnvironmentObject var model: AppModel
    @State private var prompt = ""
    @State private var neg = "lowres, bad anatomy, bad hands, text, watermark, blurry, worst quality, deformed"
    @State private var steps = 20.0
    @State private var cfg = 7.0
    @State private var sizeIdx = 0
    @State private var generating = false
    @State private var progress = 0.0
    @State private var stage = ""
    @State private var result: UIImage? = nil
    @State private var polishing = false

    private let sizes: [(label: String, w: Int, h: Int)] = [("512×512", 512, 512), ("512×768", 512, 768), ("768×512", 768, 512)]
    private let styles: [(name: String, tag: String)] = [
        ("二次元", "anime style, illustration, vibrant colors, detailed"),
        ("写实摄影", "photorealistic, raw photo, dslr, 8k, natural lighting, sharp focus"),
        ("赛博朋克", "cyberpunk, neon lights, futuristic, cinematic lighting, high contrast"),
        ("水彩插画", "watercolor painting, soft pastel colors, delicate brushwork"),
        ("国风山水", "chinese ink wash painting, misty mountains, traditional art"),
        ("电影质感", "cinematic lighting, dramatic shadows, film grain, depth of field")
    ]

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(spacing: 16) {
                    PageHeader(icon: "wand.and.stars", title: "生图工坊", subtitle: model.sdModelName ?? "未加载生图模型")
                        .padding(.top, 6)
                    promptCard
                    paramCard
                    generateArea
                    if let img = result { resultCard(img) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("画面描述", systemImage: "text.alignleft")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Palette.sub)
                Spacer()
                Button(action: { polish() }) {
                    HStack(spacing: 5) {
                        if polishing { ProgressView().scaleEffect(0.7) }
                        Text(polishing ? "润色中…" : "AI 润色成英文")
                    }
                }
                .buttonStyle(SoftButton())
                .disabled(polishing || generating)
            }
            TextField("用中文或英文描述想画的画面，例如：雨夜霓虹城市里的橘猫", text: $prompt, axis: .vertical)
                .lineLimit(3...6)
                .font(.system(size: 15))
                .foregroundColor(Palette.ink)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(red: 0.965, green: 0.97, blue: 0.99)))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<styles.count, id: \.self) { i in
                        Button(action: { appendTag(styles[i].tag) }) {
                            Text(styles[i].name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(Palette.indigo)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Palette.indigo.opacity(0.08)))
                        }
                    }
                }
            }
            TextField("负面提示词（不想出现的内容）", text: $neg)
                .font(.system(size: 12))
                .foregroundColor(Palette.sub)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(red: 0.975, green: 0.975, blue: 0.99)))
        }
        .card(18)
    }

    private func appendTag(_ tag: String) {
        let cur = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt = cur.isEmpty ? tag : cur + ", " + tag
    }

    private var paramCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("画布尺寸").font(.system(size: 13, weight: .semibold)).foregroundColor(Palette.sub)
            HStack(spacing: 8) {
                ForEach(0..<sizes.count, id: \.self) { i in
                    Button(action: { sizeIdx = i }) {
                        Text(sizes[i].label)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(sizeIdx == i ? Palette.indigo : Palette.sub)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(sizeIdx == i ? Palette.indigo.opacity(0.12) : Color(red: 0.965, green: 0.97, blue: 0.99)))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("采样步数：\(Int(steps)) 步").font(.system(size: 13, weight: .semibold)).foregroundColor(Palette.sub)
                Slider(value: $steps, in: 4...40, step: 1).tint(Palette.indigo)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: "提示词贴合度 CFG：%.1f", cfg)).font(.system(size: 13, weight: .semibold)).foregroundColor(Palette.sub)
                Slider(value: $cfg, in: 2...15, step: 0.5).tint(Palette.violet)
            }
        }
        .card(18)
    }

    private var generateArea: some View {
        VStack(spacing: 12) {
            if generating {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(stage.isEmpty ? "正在生成…" : stage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Palette.ink)
                        Spacer()
                        Text(String(format: "%.0f%%", progress * 100))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Palette.indigo)
                    }
                    ProgressView(value: min(max(progress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(Palette.indigo)
                    Button(action: { model.cancelSD() }) {
                        Text("取消生成")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.red.opacity(0.08)))
                    }
                }
                .card(18)
            } else {
                Button(action: { startGenerate() }) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                        Text("开始生成")
                    }
                }
                .buttonStyle(GradButton(dimmed: prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func resultCard(_ img: UIImage) -> some View {
        VStack(spacing: 12) {
            Image(uiImage: img)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            HStack(spacing: 10) {
                Button(action: {
                    UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                    model.showToast("已保存到系统相册")
                }) {
                    Label("保存到相册", systemImage: "square.and.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.grad))
                }
                ShareLink(item: Image(uiImage: img), preview: SharePreview("流光 AI 生成图片", image: Image(uiImage: img))) {
                    Label("分享", systemImage: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Palette.indigo)
                        .frame(width: 86)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.indigo.opacity(0.10)))
                }
            }
        }
        .card(14)
    }

    private func startGenerate() {
        let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isEmpty { model.showToast("请先描述想画的画面"); return }
        guard model.sdModelName != nil else {
            model.showToast("请先在「模型」页下载并加载 SD1.5 生图模型")
            return
        }
        if generating { return }
        generating = true
        progress = 0
        stage = "准备中…"
        let sz = sizes[sizeIdx]
        model.generateImage(prompt: p, negative: neg, width: sz.w, height: sz.h, steps: Int(steps), cfg: Float(cfg), seed: -1, onProgress: { frac, st in
            self.progress = frac
            let name = self.stageName(st)
            if !name.isEmpty { self.stage = name }
        }, onDone: { img, err in
            self.generating = false
            self.stage = ""
            if let e = err {
                if e != "已取消生成" { self.model.showToast(e) }
                return
            }
            if let img = img {
                self.result = img
                self.model.showToast("生成完成！可保存到相册或分享")
            }
        })
    }

    private func stageName(_ raw: String) -> String {
        let s = raw.lowercased()
        if s.contains("sample") || s.contains("denois") || s.contains("diffus") { return "正在绘画" }
        if s.contains("vae") || s.contains("decode") { return "正在解码高清细节" }
        if s.contains("encode") || s.contains("prompt") { return "正在理解提示词" }
        if s.contains("load") { return "正在加载模型" }
        return raw
    }

    private func polish() {
        let cn = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if cn.isEmpty { model.showToast("请先输入中文画面描述"); return }
        guard model.llmModelName != nil else {
            model.showToast("需先加载对话模型才能 AI 润色；也可以直接写英文提示词")
            return
        }
        if polishing || generating { return }
        polishing = true
        let sys = "You are a Stable Diffusion prompt assistant. Reply in English only."
        let usr = "Convert the Chinese image idea into short English comma-separated tags.\nExample: 海边的日落和椰子树 => sunset over the sea, palm trees, golden hour, warm light, masterpiece, best quality\nNow convert: " + cn + "\nEnglish tags (start directly after thinking briefly): "
        var buf = ""
        model.generate(messages: [["role": "system", "content": sys], ["role": "user", "content": usr]], maxTokens: 640, temperature: 0.6, topP: 0.95, topK: 40, seed: 42, onToken: { piece in
            buf += piece
        }, onDone: { err in
            self.polishing = false
            if let e = err { self.model.showToast(e); return }
            let clean = self.cleanTags(buf)
            if clean.isEmpty { self.model.showToast("AI 未返回有效结果"); return }
            self.prompt = clean
            self.model.showToast("已生成英文提示词，可直接点「开始生成」")
        })
    }

    private func cleanTags(_ raw: String) -> String {
        var s = stripThink(raw)
        if let r = s.range(of: "=>", options: .backwards) { s = String(s[r.upperBound...]) }
        s = s.replacingOccurrences(of: "\"", with: " ")
        s = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        var ascii = ""
        for ch in s.unicodeScalars {
            if ch.value >= 0x20 && ch.value <= 0x7E {
                ascii.unicodeScalars.append(ch)
            } else {
                ascii.append(" ")
            }
        }
        let parts = ascii.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        s = parts.joined(separator: ", ")
        if s.hasPrefix(":") || s.hasPrefix(",") { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
        if !s.lowercased().contains("masterpiece") { s += ", masterpiece" }
        if !s.lowercased().contains("best quality") { s += ", best quality" }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    }
}
