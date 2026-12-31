#import "LLMBridge.h"
#include "llm_core.h"

@implementation LLMBridge {
    LlmCore _core;
}

+ (instancetype)shared {
    static LLMBridge *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[LLMBridge alloc] init];
    });
    return inst;
}

- (BOOL)isLoaded {
    return _core.isLoaded();
}

- (nullable NSString *)loadModelAtPath:(NSString *)path context:(NSInteger)nCtx threads:(NSInteger)nThreads {
    std::string err;
    const char *p = path.UTF8String ?: "";
    bool ok = _core.loadModel(std::string(p), (int)nCtx, (int)nThreads, err);
    if (ok) return nil;
    return [NSString stringWithUTF8String:err.c_str()] ?: @"加载失败";
}

- (void)unload {
    _core.unloadModel();
}

- (void)cancel {
    _core.cancel();
}

- (nullable NSString *)generateMessages:(NSArray<NSDictionary<NSString *, NSString *> *> *)messages
                              maxTokens:(NSInteger)maxTokens
                             temperature:(float)temperature
                                    topP:(float)topP
                                    topK:(NSInteger)topK
                                    seed:(uint32_t)seed
                                 onToken:(void (^ _Nullable)(NSString *piece))onToken {
    std::vector<std::pair<std::string, std::string>> msgs;
    msgs.reserve(messages.count);
    for (NSDictionary<NSString *, NSString *> *d in messages) {
        NSString *role = d[@"role"] ?: @"user";
        NSString *content = d[@"content"] ?: @"";
        msgs.emplace_back(role.UTF8String ? std::string(role.UTF8String) : std::string("user"),
                          content.UTF8String ? std::string(content.UTF8String) : std::string(""));
    }
    void (^cbBlock)(NSString *) = onToken;
    LlmCore::TokenCb cb = [cbBlock](const std::string &piece) -> bool {
        if (cbBlock) {
            NSString *s = [[NSString alloc] initWithBytes:piece.data() length:piece.size() encoding:NSUTF8StringEncoding];
            if (s) cbBlock(s);
        }
        return true;
    };
    std::string err;
    bool ok = _core.generate(msgs, (int)maxTokens, temperature, topP, (int)topK, seed, cb, err);
    if (ok) return nil;
    return [NSString stringWithUTF8String:err.c_str()] ?: @"推理失败";
}

@end
