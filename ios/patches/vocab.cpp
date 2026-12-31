#include "vocab.h"
#include "clip_merges.hpp"

// 注：精简掉 Gemma / Mistral / T5 / UMT5 的超大内嵌词表（原始十六进制数组编译极慢且吃内存）。
// SD1.5 / SDXL 仅需 CLIP 分词器；本软件预设与支持的模型均使用 CLIP。
std::string load_clip_merges() {
    std::string merges_utf8_str(reinterpret_cast<const char*>(clip_merges_utf8_c_str), sizeof(clip_merges_utf8_c_str));
    return merges_utf8_str;
}
std::string load_qwen2_merges() { return ""; }
std::string load_mistral_merges() { return ""; }
std::string load_mistral_vocab_json() { return ""; }
std::string load_t5_tokenizer_json() { return ""; }
std::string load_umt5_tokenizer_json() { return ""; }
std::string load_gemma_merges() { return ""; }
std::string load_gemma_vocab_json() { return ""; }
