#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LLMBridge : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL isLoaded;

- (nullable NSString *)loadModelAtPath:(NSString *)path
                               context:(NSInteger)nCtx
                               threads:(NSInteger)nThreads
    NS_SWIFT_NAME(loadModel(path:context:threads:));

- (void)unload;
- (void)cancel;

- (nullable NSString *)generateMessages:(NSArray<NSDictionary<NSString *, NSString *> *> *)messages
                              maxTokens:(NSInteger)maxTokens
                             temperature:(float)temperature
                                    topP:(float)topP
                                    topK:(NSInteger)topK
                                    seed:(uint32_t)seed
                                 onToken:(void (^_Nullable)(NSString *piece))onToken
    NS_SWIFT_NAME(generate(messages:maxTokens:temperature:topP:topK:seed:onToken:));

@end

NS_ASSUME_NONNULL_END
