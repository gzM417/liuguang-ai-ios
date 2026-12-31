#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SDBridge : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL isLoaded;

- (nullable NSString *)loadModelAtPath:(NSString *)path
                               threads:(NSInteger)nThreads
    NS_SWIFT_NAME(loadModel(path:threads:));

- (void)unload;
- (void)cancel;

- (void)generatePrompt:(NSString *)prompt
        negativePrompt:(NSString *)negPrompt
                 width:(NSInteger)width
                height:(NSInteger)height
                 steps:(NSInteger)steps
                   cfg:(float)cfg
                  seed:(int64_t)seed
            onProgress:(void (^_Nullable)(NSString *stage, NSInteger completed, NSInteger total))onProgress
              onFinish:(void (^)(NSData * _Nullable png, NSInteger outW, NSInteger outH, BOOL cancelled, NSString * _Nullable err))onFinish
    NS_SWIFT_NAME(generate(prompt:negativePrompt:width:height:steps:cfg:seed:onProgress:onFinish:));

@end

NS_ASSUME_NONNULL_END
