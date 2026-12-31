#ifndef LIUGUANG_SD_CORE_H
#define LIUGUANG_SD_CORE_H

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <vector>

#include "stable-diffusion.h"

class SdCore {
public:
    using ProgressCb = std::function<void(const std::string& stage, int completed, int total)>;

    SdCore();
    ~SdCore();

    bool loadModel(const std::string& path, int nThreads, std::string& err);
    void unloadModel();
    bool isLoaded();

    bool generate(const std::string& prompt, const std::string& negPrompt,
                  int width, int height, int steps, float cfg, int64_t seed,
                  const ProgressCb& cb,
                  std::vector<uint32_t>& outArgb, int& outW, int& outH,
                  bool& cancelled, std::string& err);

    void cancel();
    int64_t lastSeed() const { return lastSeed_; }

private:
    static void progressTrampoline(const sd_generation_progress_t* progress, void* userdata);
    void unloadLocked();

    sd_ctx_t* ctx_ = nullptr;
    int curThreads_ = 4;
    int64_t lastSeed_ = 0;
    std::atomic<bool> cancelFlag_{false};
    std::mutex mtx_;
    std::function<void(const std::string&, int, int)> activeCb_;
};

#endif
