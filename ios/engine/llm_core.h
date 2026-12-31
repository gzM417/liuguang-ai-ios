#ifndef LIUGUANG_LLM_CORE_H
#define LIUGUANG_LLM_CORE_H

#include <atomic>
#include <functional>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

struct llama_model;
struct llama_context;
struct llama_sampler;

class LlmCore {
public:
    using TokenCb = std::function<bool(const std::string&)>; // return false to stop

    LlmCore();
    ~LlmCore();

    bool loadModel(const std::string& path, int nCtx, int nThreads, std::string& err);
    void unloadModel();
    bool isLoaded();

    bool generate(const std::vector<std::pair<std::string, std::string>>& messages,
                  int maxTokens, float temperature, float topP, int topK, uint32_t seed,
                  const TokenCb& cb, std::string& err);

    void cancel();

private:
    void unloadLocked();
    bool formatPrompt(const std::vector<std::pair<std::string, std::string>>& messages,
                      int budgetTokens, std::string& outPrompt, std::vector<int32_t>& outTokens);

    struct llama_model* model_ = nullptr;
    struct llama_context* ctx_ = nullptr;
    llama_sampler* smpl_ = nullptr;
    int nCtx_ = 2048;
    std::atomic<bool> cancelFlag_{false};
    std::mutex mtx_;
};

#endif
