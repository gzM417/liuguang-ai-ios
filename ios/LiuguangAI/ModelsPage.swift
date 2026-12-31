import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ModelsPage: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dl: ModelDownloader
    @State private var showImportLLM = false
    @State private var showImportSD = false

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(icon: "cube.box.fill", title: "模型中心", subtitle: "下载 · 导入 · 加载 · 一键切换")
                        .padding(.top, 6)
                    statusCard
                    sectionTitle("对话模型 · DeepSeek / Qwen")
                    ForEach(Presets.all.filter { $0.isLLM }) { p in presetCard(p) }
                    sectionTitle("生图模型 · Stable Diffusion")
                    ForEach(Presets.all.filter { !$0.isLLM }) { p in presetCard(p) }
                    localSection(title: "已下载的对话模型", files: model.llmFiles, isLLM: true)
                    localSection(title: "已下载的生图模型", files: model.sdFiles, isLLM: false)
                    noteCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
        }
        .fileImporter(isPresented: $showImportLLM, allowedContentTypes: [.data], allowsMultipleSelection: false) { res in
            handleImport(res, isLLM: true)
        }
        .fileImporter(isPresented: $showImportSD, allowedContentTypes: [.data], allowsMultipleSelection: false) { res in
            handleImport(res, isLLM: false)
        }
    }

    private func handleImport(_ res: Result<[URL], Error>, isLLM: Bool) {
        switch res {
        case .success(let urls):
            guard let u = urls.first else { return }
            model.showToast("正在导入 \(u.lastPathComponent)…")
            model.importFile(url: u, isLLM: isLLM) { err in
                if let e = err { model.showToast(e) } else { model.showToast("导入成功") }
            }
        case .failure(let e):
            model.showToast("选择文件失败：\(e.localizedDescription)")
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("引擎状态").font(.system(size: 13, weight: .semibold)).foregroundColor(Palette.sub)
                Spacer()
                Menu {
                    Button("上下文长度 2048") { model.contextLength = 2048 }
                    Button("上下文长度 4096") { model.contextLength = 4096 }
                } label: {
                    Text("上下文 \(model.contextLength)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Palette.indigo)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Palette.indigo.opacity(0.10)))
                }
            }
            engineRow(icon: "brain", color: Palette.indigo, title: "对话引擎", value: model.llmLoading ? "加载中…" : (model.llmModelName ?? "未加载"), loaded: model.llmModelName != nil || model.llmLoading)
            engineRow(icon: "photo.artframe", color: Palette.pink, title: "生图引擎", value: model.sdLoading ? "加载中…" : (model.sdModelName ?? "未加载"), loaded: model.sdModelName != nil || model.sdLoading)
            HStack(spacing: 6) {
                badge("Metal GPU 加速")
                badge("离线运行")
                badge("内存 \(fmtSize(Int64(ProcessInfo.processInfo.physicalMemory)))")
            }
        }
        .card(18)
    }

    private func engineRow(icon: String, color: Color, title: String, value: String, loaded: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.12)).frame(width: 34, height: 34)
                Image(systemName: icon).foregroundColor(color).font(.system(size: 16, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11)).foregroundColor(Palette.sub)
                Text(value).font(.system(size: 13, weight: .semibold)).foregroundColor(Palette.ink).lineLimit(1)
            }
            Spacer()
            Circle().fill(loaded ? Color.green : Color.gray.opacity(0.35)).frame(width: 8, height: 8)
        }
    }

    private func badge(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(Palette.indigo)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Palette.indigo.opacity(0.08)))
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.system(size: 15, weight: .bold)).foregroundColor(Palette.ink).padding(.top, 4)
    }

    @ViewBuilder
    private func presetCard(_ p: Preset) -> some View {
        let st = dl.state(for: p)
        let dest = AppModel.modelsDir(p.isLLM).appendingPathComponent(p.fileName)
        let exists = FileManager.default.fileExists(atPath: dest.path)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill((p.isLLM ? Palette.indigo : Palette.pink).opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: p.isLLM ? "brain" : "photo.artframe")
                        .foregroundColor(p.isLLM ? Palette.indigo : Palette.pink)
                        .font(.system(size: 18, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.system(size: 15, weight: .semibold)).foregroundColor(Palette.ink)
                    Text(p.detail).font(.system(size: 12)).foregroundColor(Palette.sub)
                }
                Spacer(minLength: 0)
                if exists { Image(systemName: "checkmark.circle.fill").foregroundColor(.green).font(.system(size: 18)) }
            }
            if exists {
                if p.isLLM {
                    if model.llmModelName == p.fileName {
                        HStack {
                            Text("正在使用中").font(.system(size: 13, weight: .semibold)).foregroundColor(.green)
                            Spacer()
                            Button("卸载") { model.unloadLLM() }.buttonStyle(SoftButton())
                        }
                    } else {
                        Button(action: { model.loadLLM(ModelFile(url: dest)) }) {
                            Text(model.llmLoading ? "加载中…" : "加载到对话引擎").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GradButton())
                    }
                } else {
                    if model.sdModelName == p.fileName {
                        HStack {
                            Text("正在使用中").font(.system(size: 13, weight: .semibold)).foregroundColor(.green)
                            Spacer()
                            Button("卸载") { model.unloadSD() }.buttonStyle(SoftButton())
                        }
                    } else {
                        Button(action: { model.loadSD(ModelFile(url: dest)) }) {
                            Text(model.sdLoading ? "加载中…" : "加载到生图引擎").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GradButton())
                    }
                }
            } else {
                switch st {
                case .downloading(let frac, let got, let total):
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: min(max(frac, 0), 1)).tint(Palette.indigo)
                        HStack {
                            Text("\(fmtSize(got)) / \(fmtSize(total))").font(.system(size: 12)).foregroundColor(Palette.sub)
                            Spacer()
                            Text(String(format: "%.1f%%", frac * 100)).font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.indigo)
                        }
                    }
                    Button(action: { dl.cancel(p) }) { Text("取消下载").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
                case .waiting:
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.8)
                        Text("正在连接服务器…").font(.system(size: 13)).foregroundColor(Palette.sub)
                        Spacer()
                        Button("取消") { dl.cancel(p) }.buttonStyle(SoftButton())
                    }
                case .failed(let msg):
                    Text("下载失败：\(msg)").font(.system(size: 12)).foregroundColor(.red)
                    HStack(spacing: 10) {
                        Button(action: { dl.start(p) }) { Text("重试").frame(maxWidth: .infinity) }.buttonStyle(GradButton())
                        Button(action: { dl.start(p, fallback: true) }) { Text("官方源") }.buttonStyle(SoftButton())
                    }
                default:
                    HStack(spacing: 10) {
                        Button(action: { dl.start(p) }) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.circle.fill")
                                Text("一键下载（国内镜像）")
                            }
                        }
                        .buttonStyle(GradButton())
                        Button(action: { dl.start(p, fallback: true) }) { Text("官方源") }.buttonStyle(SoftButton())
                    }
                }
            }
        }
        .card(16)
        .onLongPressGesture {
            UIPasteboard.general.string = p.mirrorUrl
            model.showToast("已复制国内镜像下载链接")
        }
    }

    private func isLoadedFile(_ f: ModelFile, isLLM: Bool) -> Bool {
        if isLLM { return model.llmModelName == f.name }
        return model.sdModelName == f.name
    }

    @ViewBuilder
    private func localSection(title: String, files: [ModelFile], isLLM: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(Palette.ink)
                Spacer()
                Button(action: { if isLLM { showImportLLM = true } else { showImportSD = true } }) {
                    Label("导入本机文件", systemImage: "folder.badge.plus")
                }
                .buttonStyle(SoftButton())
            }
            if files.isEmpty {
                Text(isLLM ? "还没有本地对话模型，下载好或点右上角「导入本机文件」选择 .gguf 文件" : "还没有本地生图模型，下载好或点右上角「导入本机文件」选择 .gguf / .safetensors 文件")
                    .font(.system(size: 12))
                    .foregroundColor(Palette.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.7)))
            } else {
                ForEach(files) { f in
                    HStack(spacing: 10) {
                        Image(systemName: isLLM ? "doc.text.fill" : "photo.fill.on.rectangle.fill")
                            .foregroundColor(Palette.indigo.opacity(0.7))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name).font(.system(size: 13, weight: .medium)).foregroundColor(Palette.ink).lineLimit(1)
                            Text(fmtSize(f.sizeBytes)).font(.system(size: 11)).foregroundColor(Palette.sub)
                        }
                        Spacer(minLength: 4)
                        if isLoadedFile(f, isLLM: isLLM) {
                            Text("使用中").font(.system(size: 12, weight: .semibold)).foregroundColor(.green)
                        } else {
                            Button("加载") {
                                if isLLM { model.loadLLM(f) } else { model.loadSD(f) }
                            }
                            .buttonStyle(SoftButton())
                        }
                        Button(action: { model.deleteFile(f) }) {
                            Image(systemName: "trash").font(.system(size: 14)).foregroundColor(.red.opacity(0.8))
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                }
            }
        }
        .card(16)
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("使用提示", systemImage: "info.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Palette.indigo)
            Text("• iPhone 16 Pro Max 为 8GB 内存，同一时间只加载一个引擎（加载新的会自动卸载旧的），避免被系统结束进程。\n• 模型下载由系统后台传输托管：切去别的 App 或锁屏都会继续，完成后会发通知。\n• 模型保存在 App 沙盒内，卸载 App 会一并清除。\n• 长按任意模型卡片可复制它的国内镜像下载链接。")
                .font(.system(size: 12))
                .foregroundColor(Palette.sub)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(16)
    }
}
