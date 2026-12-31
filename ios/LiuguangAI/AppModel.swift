import Foundation
import Combine
import UIKit
import UserNotifications
import LLMEngine
import SDEngine

struct ModelFile: Identifiable {
    let url: URL
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var sizeBytes: Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

struct Preset: Identifiable {
    let id: String
    let name: String
    let detail: String
    let fileName: String
    let mirrorUrl: String
    let officialUrl: String
    let approxBytes: Int64
    let isLLM: Bool
}

enum Presets {
    static let all: [Preset] = [
        Preset(id: "deepseek-1.5b", name: "DeepSeek R1 蒸馏 1.5B", detail: "官方开源权重 · 推荐 · 约 1.04GB",
               fileName: "DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf",
               mirrorUrl: "https://hf-mirror.com/unsloth/DeepSeek-R1-Distill-Qwen-1.5B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf",
               officialUrl: "https://huggingface.co/unsloth/DeepSeek-R1-Distill-Qwen-1.5B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf",
               approxBytes: 1117321312, isLLM: true),
        Preset(id: "qwen-1.5b", name: "通义 Qwen2.5 1.5B", detail: "不带思考过程 · 回答更简洁 · 约 1.04GB",
               fileName: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
               mirrorUrl: "https://hf-mirror.com/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf",
               officialUrl: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf",
               approxBytes: 1117320736, isLLM: true),
        Preset(id: "deepseek-7b", name: "DeepSeek R1 蒸馏 7B", detail: "更聪明但很大 · 约 4.4GB · 手机内存 12GB 以上可试",
               fileName: "DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf",
               mirrorUrl: "https://hf-mirror.com/unsloth/DeepSeek-R1-Distill-Qwen-7B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf",
               officialUrl: "https://huggingface.co/unsloth/DeepSeek-R1-Distill-Qwen-7B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf",
               approxBytes: 4683073536, isLLM: true),
        Preset(id: "sd15", name: "SD1.5 生图模型 Q4_0", detail: "手机首选 · 约 1.46GB · 512×512 出图",
               fileName: "stable-diffusion-v1-5-pruned-emaonly-Q4_0.gguf",
               mirrorUrl: "https://hf-mirror.com/second-state/stable-diffusion-v1-5-GGUF/resolve/main/stable-diffusion-v1-5-pruned-emaonly-Q4_0.gguf",
               officialUrl: "https://huggingface.co/second-state/stable-diffusion-v1-5-GGUF/resolve/main/stable-diffusion-v1-5-pruned-emaonly-Q4_0.gguf",
               approxBytes: 1566768416, isLLM: false)
    ]
}

enum DLState: Equatable {
    case idle
    case waiting
    case downloading(Double, Int64, Int64)
    case failed(String)
    case done
}

extension Notification.Name {
    static let modelsChanged = Notification.Name("liuguang.modelsChanged")
}

final class ModelDownloader: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var states: [String: DLState] = [:]
    private var session: URLSession!
    private var tasks: [Int: (Preset, Bool)] = [:]
    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    private var resumeData: [String: Data] = [:]

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.liuguang.localai.download")
        cfg.sessionSendsLaunchEvents = true
        cfg.isDiscretionary = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 30
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    func state(for p: Preset) -> DLState { states[p.fileName] ?? .idle }

    private func ensureNotifPermission() {
        let c = UNUserNotificationCenter.current()
        c.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                c.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        }
    }

    func start(_ p: Preset, fallback: Bool = false) {
        switch state(for: p) {
        case .waiting, .downloading: return
        default: break
        }
        ensureNotifPermission()
        let urlStr = fallback ? p.officialUrl : p.mirrorUrl
        guard let url = URL(string: urlStr) else { return }
        var req = URLRequest(url: url)
        req.addValue("LiuguangAI-iOS/1.0", forHTTPHeaderField: "User-Agent")
        let task: URLSessionDownloadTask
        if let d = resumeData[p.fileName], !d.isEmpty {
            task = session.downloadTask(withResumeData: d)
            resumeData[p.fileName] = nil
        } else {
            task = session.downloadTask(with: req)
        }
        tasks[task.taskIdentifier] = (p, fallback)
        activeTasks[p.fileName] = task
        states[p.fileName] = .waiting
        task.resume()
    }

    func cancel(_ p: Preset) {
        if let t = activeTasks[p.fileName] {
            t.cancel()
            activeTasks[p.fileName] = nil
        }
        states[p.fileName] = .idle
    }

    private func notifyDone(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let (p, _) = tasks[downloadTask.taskIdentifier] else { return }
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : p.approxBytes
        let frac = total > 0 ? min(1.0, Double(totalBytesWritten) / Double(total)) : 0
        DispatchQueue.main.async {
            self.states[p.fileName] = .downloading(frac, totalBytesWritten, total)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let (p, _) = tasks[downloadTask.taskIdentifier] else { return }
        tasks.removeValue(forKey: downloadTask.taskIdentifier)
        let fm = FileManager.default
        let dir = AppModel.modelsDir(p.isLLM)
        let dest = dir.appendingPathComponent(p.fileName)
        var ok = false
        do {
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: location, to: dest)
            ok = true
        } catch {
            ok = false
        }
        DispatchQueue.main.async {
            self.activeTasks.removeValue(forKey: p.fileName)
            if ok {
                self.states[p.fileName] = .done
                NotificationCenter.default.post(name: .modelsChanged, object: nil)
                self.notifyDone("模型下载完成", "\(p.name) 已下载完成，可在「模型」页加载")
            } else {
                self.states[p.fileName] = .failed("保存文件失败，请检查剩余存储空间")
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let err = error else {
            if let (p, _) = tasks[task.taskIdentifier] {
                tasks.removeValue(forKey: task.taskIdentifier)
                DispatchQueue.main.async { self.activeTasks.removeValue(forKey: p.fileName) }
            }
            return
        }
        guard let (p, fallback) = tasks[task.taskIdentifier] else { return }
        tasks.removeValue(forKey: task.taskIdentifier)
        let ns = err as NSError
        if ns.code == NSURLErrorCancelled {
            DispatchQueue.main.async {
                self.activeTasks.removeValue(forKey: p.fileName)
                if case .done = self.state(for: p) {} else { self.states[p.fileName] = .idle }
            }
            return
        }
        let rdKey = ns.userInfo.keys.first { "\($0)".hasSuffix("ResumeData") }
        if let key = rdKey, let rd = ns.userInfo[key] as? Data, !rd.isEmpty {
            resumeData[p.fileName] = rd
        }
        DispatchQueue.main.async {
            self.activeTasks.removeValue(forKey: p.fileName)
            if !fallback {
                self.states[p.fileName] = .waiting
                self.start(p, fallback: true)
            } else {
                self.states[p.fileName] = .failed(err.localizedDescription)
            }
        }
    }
}

final class AppModel: ObservableObject {
    static let shared = AppModel()

    let llm = LLMBridge.shared()
    let sd = SDBridge.shared()
    let dl = ModelDownloader()

    @Published var llmModelName: String?
    @Published var sdModelName: String?
    @Published var llmLoading = false
    @Published var sdLoading = false
    @Published var llmBusy = false
    @Published var sdBusy = false
    @Published var llmFiles: [ModelFile] = []
    @Published var sdFiles: [ModelFile] = []
    @Published var toast: String?
    @Published var contextLength: Int = 2048

    private let engineQueue = DispatchQueue(label: "com.liuguang.engine", qos: .userInitiated)
    private var toastWork: DispatchWorkItem?

    static func modelsDir(_ isLLM: Bool) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("models").appendingPathComponent(isLLM ? "llm" : "sd")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    init() {
        NotificationCenter.default.addObserver(forName: .modelsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.reloadModels()
        }
        reloadModels()
    }

    func reloadModels() {
        llmFiles = AppModel.listFiles(true)
        sdFiles = AppModel.listFiles(false)
    }

    private static func listFiles(_ isLLM: Bool) -> [ModelFile] {
        let dir = modelsDir(isLLM)
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let filtered = urls.filter { u in
            let n = u.lastPathComponent.lowercased()
            if n.hasSuffix(".part") { return false }
            if isLLM { return n.hasSuffix(".gguf") }
            return n.hasSuffix(".gguf") || n.hasSuffix(".safetensors")
        }
        return filtered.map { ModelFile(url: $0) }.sorted { $0.name < $1.name }
    }

    func showToast(_ s: String) {
        DispatchQueue.main.async {
            self.toast = s
            self.toastWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.toast = nil }
            self.toastWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: w)
        }
    }

    func loadLLM(_ file: ModelFile) {
        if llmLoading || sdLoading || llmBusy || sdBusy { showToast("正在执行其他任务，请稍候"); return }
        llmLoading = true
        let ctx = contextLength
        engineQueue.async {
            if self.sd.isLoaded { self.sd.unload() }
            let err = self.llm.loadModel(path: file.url.path, context: ctx, threads: 4)
            DispatchQueue.main.async {
                self.llmLoading = false
                self.sdModelName = nil
                if let e = err { self.showToast(e) }
                else {
                    self.llmModelName = file.name
                    self.showToast("对话模型已加载，Metal GPU 加速已开启")
                }
            }
        }
    }

    func unloadLLM() {
        if llmBusy { showToast("正在生成中，请先停止"); return }
        engineQueue.async {
            self.llm.unload()
            DispatchQueue.main.async {
                self.llmModelName = nil
                self.showToast("已卸载对话模型，释放内存")
            }
        }
    }

    func loadSD(_ file: ModelFile) {
        if sdLoading || llmLoading || sdBusy || llmBusy { showToast("正在执行其他任务，请稍候"); return }
        sdLoading = true
        engineQueue.async {
            if self.llm.isLoaded { self.llm.unload() }
            let err = self.sd.loadModel(path: file.url.path, threads: 4)
            DispatchQueue.main.async {
                self.sdLoading = false
                self.llmModelName = nil
                if let e = err { self.showToast(e) }
                else {
                    self.sdModelName = file.name
                    self.showToast("生图模型已加载，Metal GPU 加速已开启")
                }
            }
        }
    }

    func unloadSD() {
        if sdBusy { showToast("正在生图中，请先取消"); return }
        engineQueueCheck()
    }

    private func engineQueueCheck() {
        engineQueue.async {
            self.sd.unload()
            DispatchQueue.main.async {
                self.sdModelName = nil
                self.showToast("已卸载生图模型，释放内存")
            }
        }
    }

    func cancelLLM() { llm.cancel() }
    func cancelSD() { sd.cancel() }

    func generate(messages: [[String: String]], maxTokens: Int, temperature: Float, topP: Float, topK: Int, seed: UInt32, onToken: @escaping (String) -> Void, onDone: @escaping (String?) -> Void) {
        llmBusy = true
        engineQueue.async {
            let err = self.llm.generate(messages: messages, maxTokens: maxTokens, temperature: temperature, topP: topP, topK: topK, seed: seed, onToken: { piece in
                DispatchQueue.main.async { onToken(piece) }
            })
            DispatchQueue.main.async {
                self.llmBusy = false
                onDone(err)
            }
        }
    }

    func generateImage(prompt: String, negative: String, width: Int, height: Int, steps: Int, cfg: Float, seed: Int64, onProgress: @escaping (Double, String) -> Void, onDone: @escaping (UIImage?, String?) -> Void) {
        sdBusy = true
        engineQueue.async {
            self.sd.generate(prompt: prompt, negativePrompt: negative, width: width, height: height, steps: steps, cfg: cfg, seed: seed, onProgress: { stage, completed, total in
                let frac = total > 0 ? Double(completed) / Double(total) : 0
                DispatchQueue.main.async { onProgress(frac, stage) }
            }, onFinish: { data, w, h, cancelled, err in
                DispatchQueue.main.async {
                    self.sdBusy = false
                    if cancelled { onDone(nil, "已取消生成"); return }
                    if let e = err { onDone(nil, e); return }
                    if let d = data, let img = UIImage(data: d) { onDone(img, nil) }
                    else { onDone(nil, "图片解码失败") }
                }
            })
        }
    }

    func importFile(url: URL, isLLM: Bool, done: @escaping (String?) -> Void) {
        let needStop = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { if needStop { url.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default
            var name = url.lastPathComponent
            let low = name.lowercased()
            if !low.hasSuffix(".gguf") && !low.hasSuffix(".safetensors") { name += ".gguf" }
            let dest = AppModel.modelsDir(isLLM).appendingPathComponent(name)
            do {
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.copyItem(at: url, to: dest)
                DispatchQueue.main.async {
                    self.reloadModels()
                    done(nil)
                }
            } catch {
                DispatchQueue.main.async { done("导入失败：\(error.localizedDescription)") }
            }
        }
    }

    func deleteFile(_ f: ModelFile) {
        try? FileManager.default.removeItem(at: f.url)
        reloadModels()
    }
}

func fmtSize(_ b: Int64) -> String {
    if b <= 0 { return "0 MB" }
    let gb = Double(b) / 1073741824.0
    if gb >= 1.0 { return String(format: "%.2f GB", gb) }
    return String(format: "%.1f MB", Double(b) / 1048576.0)
}

func stripThink(_ s: String) -> String {
    if let b = s.range(of: "</think>") {
        if s.range(of: "<think>") != nil { return String(s[b.upperBound...]) }
    }
    return s
}
