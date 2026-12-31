#include "llm_core.h"
#include "llama.h"

#include <chrono>
#include <cstring>
#include <random>

namespace {
std::atomic<bool> g_backendInit{false};

void quietLog(ggml_log_level level, const char* text, void* /*user*/) {
    (void)level; (void)text;
}

static bool abortCallback(void* data) {
    auto* flag = static_cast<std::atomic<bool>*>(data);
    return flag && flag->load();
}

// 只截取完整的 UTF-8 前缀，避免单个 token 切在汉字中间导致乱码
size_t validUtf8Prefix(const std::string& s) {
    const size_t n = s.size();
    if (n == 0) return 0;
    size_t pos = n;
    int cont = 0;
    while (pos > 0 && cont < 4) {
        unsigned char c = static_cast<unsigned char>(s[pos - 1]);
        if ((c & 0xC0) == 0x80) {
            --pos;
            ++cont;
        } else {
            int expected = 1;
            if (c < 0x80) expected = 1;
            else if ((c & 0xE0) == 0xC0) expected = 2;
            else if ((c & 0xF0) == 0xE0) expected = 3;
            else if ((c & 0xF8) == 0xF0) expected = 4;
            if ((size_t)(cont + 1) < (size_t)expected) return pos - 1;
            return n;
        }
    }
    return n;
}
} // namespace

LlmCore::LlmCore() = default;

LlmCore::~LlmCore() {
    unloadModel();
}

bool LlmCore::loadModel(const std::string& path, int nCtx, int nThreads, std::string& err) {
    std::lock_guard<std::mutex> lock(mtx_);
    unloadLocked();

    if (!g_backendInit.exchange(true)) {
        llama_backend_init();
        llama_log_set(quietLog, nullptr);
    }

    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = 99; // iOS：自动把全部层放到 Metal GPU（A18 Pro）
    model_ = llama_model_load_from_file(path.c_str(), mp);
    if (!model_) {
        err = "模型加载失败：请确认文件是完整的 .gguf 格式（剩余空间建议大于模型体积）";
        return false;
    }

    nCtx_ = nCtx > 0 ? nCtx : 2048;
    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = nCtx_;
    cp.n_threads = nThreads > 0 ? nThreads : 4;
    cp.n_threads_batch = cp.n_threads;
    cp.n_batch = 512;
    cp.n_ubatch = 128;
    cp.offload_kqv = true;
    cp.abort_callback = abortCallback;
    cp.abort_callback_data = &cancelFlag_;

    ctx_ = llama_init_from_model(model_, cp);
    if (!ctx_) {
        llama_model_free(model_);
        model_ = nullptr;
        err = "上下文创建失败：内存不足，请关闭其他后台应用，或调小上下文长度";
        return false;
    }
    cancelFlag_.store(false);
    return true;
}

void LlmCore::unloadModel() {
    std::lock_guard<std::mutex> lock(mtx_);
    unloadLocked();
}

void LlmCore::unloadLocked() {
    if (smpl_) { llama_sampler_free(smpl_); smpl_ = nullptr; }
    if (ctx_) { llama_free(ctx_); ctx_ = nullptr; }
    if (model_) { llama_model_free(model_); model_ = nullptr; }
}

bool LlmCore::isLoaded() {
    return model_ != nullptr && ctx_ != nullptr;
}

void LlmCore::cancel() {
    cancelFlag_.store(true);
}

bool LlmCore::formatPrompt(const std::vector<std::pair<std::string, std::string>>& inMessages,
                           int budgetTokens, std::string& outPrompt, std::vector<int32_t>& outTokens) {
    std::vector<std::pair<std::string, std::string>> msgs = inMessages;
    const llama_vocab* vocab = llama_model_get_vocab(model_);
    const char* tmpl = llama_model_chat_template(model_, nullptr);

    for (int attempt = 0; attempt < 20; ++attempt) {
        std::vector<llama_chat_message> chat;
        for (auto& m : msgs) chat.push_back({m.first.c_str(), m.second.c_str()});

        std::string formatted;
        bool okTemplate = false;
        if (tmpl) {
            size_t total = 1024;
            for (auto& m : msgs) total += m.second.size() + m.first.size();
            std::vector<char> buf(total * 2 + 2048, 0);
            int32_t n = llama_chat_apply_template(tmpl, chat.data(), chat.size(), true,
                                                  buf.data(), (int32_t)buf.size());
            if (n > (int32_t)buf.size()) {
                buf.resize(n + 1024);
                n = llama_chat_apply_template(tmpl, chat.data(), chat.size(), true,
                                              buf.data(), (int32_t)buf.size());
            }
            if (n > 0) {
                formatted.assign(buf.data(), (size_t)n);
                okTemplate = true;
            }
        }

        if (!okTemplate) {
            formatted = "<｜begin▁of▁sentence｜>";
            for (auto& m : msgs) {
                if (m.first == "system") formatted += m.second;
                else if (m.first == "assistant") formatted += m.second + "<｜end▁of▁sentence｜>";
                else formatted += "<｜User｜>" + m.second + "<｜Assistant｜>";
            }
        }

        outTokens.clear();
        outTokens.resize(formatted.size() + 32);
        int32_t nt = llama_tokenize(vocab, formatted.c_str(), (int32_t)formatted.size(),
                                    outTokens.data(), (int32_t)outTokens.size(),
                                    false, true);
        if (nt < 0) {
            outTokens.resize((size_t)-nt);
            nt = llama_tokenize(vocab, formatted.c_str(), (int32_t)formatted.size(),
                                outTokens.data(), (int32_t)outTokens.size(), false, true);
        }
        if (nt <= 0) return false;
        outTokens.resize(nt);

        llama_token bos = llama_vocab_bos(vocab);
        while (outTokens.size() >= 2 && outTokens[0] == bos && outTokens[1] == bos) {
            outTokens.erase(outTokens.begin());
        }

        if ((int)outTokens.size() <= budgetTokens) {
            outPrompt = formatted;
            return true;
        }

        size_t dropIdx = (msgs.size() > 1 && msgs[0].first == "system") ? 1 : 0;
        if (msgs.size() <= 1 || dropIdx >= msgs.size() - 1) {
            std::string& lastUser = msgs.back().second;
            if (lastUser.size() > 256) lastUser.resize(lastUser.size() * 3 / 4);
            else break;
        } else {
            msgs.erase(msgs.begin() + dropIdx);
        }
    }
    return false;
}

bool LlmCore::generate(const std::vector<std::pair<std::string, std::string>>& messages,
                       int maxTokens, float temperature, float topP, int topK, uint32_t seed,
                       const TokenCb& cb, std::string& err) {
    std::lock_guard<std::mutex> lock(mtx_);
    if (!model_ || !ctx_) { err = "请先加载对话模型"; return false; }

    cancelFlag_.store(false);
    if (smpl_) { llama_sampler_free(smpl_); smpl_ = nullptr; }
    llama_memory_clear(llama_get_memory(ctx_), true);

    int maxGen = maxTokens > 0 ? maxTokens : 512;
    int budget = nCtx_ - maxGen - 32;
    if (budget < 256) budget = 256;

    std::string prompt;
    std::vector<int32_t> tokens;
    if (!formatPrompt(messages, budget, prompt, tokens) || tokens.empty()) {
        err = "提示词处理失败";
        return false;
    }

    const int32_t chunk = 512;
    int32_t totalPrompt = (int32_t)tokens.size();
    for (int32_t start = 0; start < totalPrompt; start += chunk) {
        if (cancelFlag_.load()) return true;
        int32_t n = (totalPrompt - start < chunk) ? (totalPrompt - start) : chunk;
        llama_batch batch = llama_batch_init(n, 0, 1);
        for (int32_t i = 0; i < n; ++i) {
            batch.token[i] = tokens[start + i];
            batch.pos[i] = start + i;
            batch.n_seq_id[i] = 1;
            batch.seq_id[i][0] = 0;
            batch.logits[i] = (start + i == totalPrompt - 1) ? 1 : 0;
        }
        batch.n_tokens = n;
        int rc = llama_decode(ctx_, batch);
        llama_batch_free(batch);
        if (rc != 0) {
            if (cancelFlag_.load() || rc == 2) return true;
            err = "推理失败：上下文长度不足或内存不足，请新建会话或减少上下文长度";
            return false;
        }
    }

    auto sp = llama_sampler_chain_default_params();
    sp.no_perf = true;
    llama_sampler* chain = llama_sampler_chain_init(sp);
    const llama_vocab* vocab = llama_model_get_vocab(model_);
    if (topK > 0) llama_sampler_chain_add(chain, llama_sampler_init_top_k(topK));
    llama_sampler_chain_add(chain, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.12f, 0.0f, 0.0f));
    if (topP > 0.f && topP < 1.f) llama_sampler_chain_add(chain, llama_sampler_init_top_p(topP, 1));
    if (temperature > 0.01f) {
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(chain, llama_sampler_init_dist(seed));
    } else {
        llama_sampler_chain_add(chain, llama_sampler_init_greedy());
    }

    std::string pending;
    char pieceBuf[256];
    int pos = totalPrompt;

    for (int i = 0; i < maxGen; ++i) {
        if (cancelFlag_.load()) break;
        llama_token id = llama_sampler_sample(chain, ctx_, -1);
        if (llama_vocab_is_eog(vocab, id)) break;

        int len = llama_token_to_piece(vocab, id, pieceBuf, sizeof(pieceBuf), 0, false);
        if (len > 0) {
            pending.append(pieceBuf, (size_t)len);
            size_t vlen = validUtf8Prefix(pending);
            if (vlen > 0) {
                std::string ready = pending.substr(0, vlen);
                pending.erase(0, vlen);
                if (!cb(ready)) break;
            }
        }

        llama_batch next = llama_batch_get_one(&id, 1);
        if (llama_decode(ctx_, next) != 0) break;
        ++pos;
        if (pos >= nCtx_ - 2) break;
    }

    if (!pending.empty()) {
        if (!cancelFlag_.load()) cb(pending);
    }
    llama_sampler_free(chain);
    return true;
}
