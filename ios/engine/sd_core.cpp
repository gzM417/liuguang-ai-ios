#include "sd_core.h"
#include "stable-diffusion.h"

#include <chrono>
#include <random>

namespace {
void sdLogCb(sd_log_level_t level, const char* text, void* data) {
    (void)level; (void)text; (void)data;
}
} // namespace

SdCore::SdCore() = default;

SdCore::~SdCore() {
    unloadModel();
}

bool SdCore::loadModel(const std::string& path, int nThreads, std::string& err) {
    std::lock_guard<std::mutex> lock(mtx_);
    unloadLocked();

    sd_set_log_callback(sdLogCb, nullptr, false);

    sd_ctx_opt_t* opt = sd_ctx_opt_create();
    if (!opt) { err = "创建生图配置失败"; return false; }

    sd_opt_set_string(opt, "model_path", path.c_str());
    sd_opt_set_int(opt, "n_threads", nThreads > 0 ? nThreads : 4);
    sd_opt_set_bool(opt, "enable_mmap", true);

    sd_status_t st = sd_ctx_create(opt, &ctx_);
    sd_opt_free(opt);

    if (st != SD_STATUS_OK || !ctx_) {
        const char* e = sd_get_last_error();
        err = std::string("生图模型创建失败：") + (e ? e : "");
        if (ctx_) { sd_ctx_free(ctx_); ctx_ = nullptr; }
        return false;
    }

    curThreads_ = nThreads > 0 ? nThreads : 4;
    cancelFlag_.store(false);

    sd_progress_options_t popts;
    popts.console_progress = false;
    popts.preview.mode = "none";
    popts.preview.interval = 0;
    popts.preview.denoised = false;
    popts.preview.noisy = false;
    sd_ctx_set_progress_callback(ctx_, &SdCore::progressTrampoline, this, &popts);

    return true;
}

void SdCore::unloadModel() {
    std::lock_guard<std::mutex> lock(mtx_);
    unloadLocked();
}

void SdCore::unloadLocked() {
    if (ctx_) {
        sd_cancel_generation(ctx_, SD_CANCEL_RESET);
        sd_ctx_free(ctx_);
        ctx_ = nullptr;
    }
}

bool SdCore::isLoaded() {
    return ctx_ != nullptr;
}

void SdCore::cancel() {
    cancelFlag_.store(true);
    if (ctx_) sd_cancel_generation(ctx_, SD_CANCEL_ALL);
}

void SdCore::progressTrampoline(const sd_generation_progress_t* p, void* userdata) {
    SdCore* self = static_cast<SdCore*>(userdata);
    if (!self || !p) return;
    std::string stage = p->stage ? p->stage : "";
    if (self->activeCb_) {
        self->activeCb_(stage, (int)p->completed, (int)p->total);
    }
}

bool SdCore::generate(const std::string& prompt, const std::string& negPrompt,
                      int width, int height, int steps, float cfg, int64_t seed,
                      const ProgressCb& cb,
                      std::vector<uint32_t>& outArgb, int& outW, int& outH,
                      bool& cancelled, std::string& err) {
    cancelled = false;
    std::lock_guard<std::mutex> lock(mtx_);
    if (!ctx_) { err = "请先加载生图模型"; return false; }

    cancelFlag_.store(false);
    activeCb_ = cb;

    if (seed < 0) {
        seed = std::chrono::high_resolution_clock::now().time_since_epoch().count() % 2147483647;
    }
    lastSeed_ = seed;

    sd_img_gen_opt_t* opt = sd_img_gen_opt_create();
    if (!opt) { activeCb_ = nullptr; err = "创建生图参数失败"; return false; }

    sd_opt_set_string(opt, "prompt", prompt.c_str());
    sd_opt_set_string(opt, "negative_prompt", negPrompt.c_str());
    sd_opt_set_int(opt, "width", width);
    sd_opt_set_int(opt, "height", height);
    sd_opt_set_int(opt, "sample.steps", steps);
    sd_opt_set_float(opt, "sample.guidance.txt_cfg", cfg);
    sd_opt_set_int(opt, "seed", seed);
    sd_opt_set_string(opt, "sample.method", "euler_a");
    sd_opt_set_int(opt, "batch_count", 1);

    sd_result_t* result = nullptr;
    sd_status_t st = sd_generate_image(ctx_, opt, &result);
    sd_opt_free(opt);
    activeCb_ = nullptr;

    if (st == SD_STATUS_CANCELLED || cancelFlag_.load()) {
        if (result) sd_result_free(result);
        cancelled = true;
        return true;
    }

    if (st != SD_STATUS_OK || !result) {
        const char* e = sd_get_last_error();
        err = std::string("生图失败：") + (e && *e ? e : "内存不足或模型格式不兼容");
        if (result) sd_result_free(result);
        return false;
    }

    if (sd_result_get_image_count(result) < 1) {
        sd_result_free(result);
        err = "生图失败：未返回图像";
        return false;
    }

    const sd_tensor_t* t = sd_result_get_image(result, 0);
    int w = (int)sd_tensor_dim(t, 1);
    int h = (int)sd_tensor_dim(t, 2);
    int c = (int)sd_tensor_dim(t, 0);
    const uint8_t* data = static_cast<const uint8_t*>(sd_tensor_data(t));

    outArgb.resize((size_t)w * h);
    if (c >= 1 && c <= 4) {
        for (int i = 0; i < w * h; ++i) {
            uint32_t r = data[i * c];
            uint32_t g = c >= 3 ? data[i * c + 1] : r;
            uint32_t b = c >= 3 ? data[i * c + 2] : r;
            outArgb[i] = (uint32_t)0xFF000000u | (r << 16) | (g << 8) | b;
        }
    }
    outW = w;
    outH = h;
    sd_result_free(result);
    return true;
}
