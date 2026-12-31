#import "SDBridge.h"
#include "sd_core.h"
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

static NSData * _Nullable PNGDataFromARGB(std::vector<uint32_t> &argb, int w, int h) {
    if (w <= 0 || h <= 0 || argb.empty()) return nil;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    size_t bytesPerRow = (size_t)w * 4;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, argb.data(), argb.size() * 4, NULL);
    CGImageRef img = CGImageCreate((size_t)w, (size_t)h, 8, 32, bytesPerRow, cs,
                                   (CGBitmapInfo)(kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little),
                                   provider, NULL, false, kCGRenderingIntentDefault);
    if (!img || !provider) {
        if (img) CGImageRelease(img);
        if (provider) CGDataProviderRelease(provider);
        CGColorSpaceRelease(cs);
        return nil;
    }
    NSMutableData *out = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)out, CFSTR("public.png"), 1, NULL);
    if (dest) {
        CGImageDestinationAddImage(dest, img, NULL);
        CGImageDestinationFinalize(dest);
        CFRelease(dest);
    }
    CGImageRelease(img);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(cs);
    return out.length > 0 ? out : nil;
}

@implementation SDBridge {
    SdCore _core;
}

+ (instancetype)shared {
    static SDBridge *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[SDBridge alloc] init];
    });
    return inst;
}

- (BOOL)isLoaded {
    return _core.isLoaded();
}

- (nullable NSString *)loadModelAtPath:(NSString *)path threads:(NSInteger)nThreads {
    std::string err;
    const char *p = path.UTF8String ?: "";
    bool ok = _core.loadModel(std::string(p), (int)nThreads, err);
    if (ok) return nil;
    return [NSString stringWithUTF8String:err.c_str()] ?: @"加载失败";
}

- (void)unload {
    _core.unloadModel();
}

- (void)cancel {
    _core.cancel();
}

- (void)generatePrompt:(NSString *)prompt
        negativePrompt:(NSString *)negPrompt
                 width:(NSInteger)width
                height:(NSInteger)height
                 steps:(NSInteger)steps
                   cfg:(float)cfg
                  seed:(int64_t)seed
            onProgress:(void (^ _Nullable)(NSString *stage, NSInteger completed, NSInteger total))onProgress
              onFinish:(void (^)(NSData * _Nullable png, NSInteger outW, NSInteger outH, BOOL cancelled, NSString * _Nullable err))onFinish {
    std::string err;
    std::vector<uint32_t> argb;
    int outW = 0, outH = 0;
    bool cancelled = false;

    void (^pcbBlock)(NSString *, NSInteger, NSInteger) = onProgress;
    SdCore::ProgressCb pcb = [pcbBlock](const std::string &stage, int completed, int total) {
        if (pcbBlock) {
            NSString *s = [NSString stringWithUTF8String:stage.c_str()] ?: @"";
            pcbBlock(s, (NSInteger)completed, (NSInteger)total);
        }
    };

    const char *pp = prompt.UTF8String ?: "";
    const char *np = negPrompt.UTF8String ?: "";
    bool ok = _core.generate(std::string(pp), std::string(np), (int)width, (int)height, (int)steps,
                             cfg, (int64_t)seed, pcb, argb, outW, outH, cancelled, err);

    if (cancelled) {
        if (onFinish) onFinish(nil, 0, 0, YES, nil);
        return;
    }
    if (!ok) {
        if (onFinish) onFinish(nil, 0, 0, NO, [NSString stringWithUTF8String:err.c_str()] ?: @"生图失败");
        return;
    }
    NSData *png = PNGDataFromARGB(argb, outW, outH);
    if (onFinish) onFinish(png, outW, outH, NO, png ? nil : @"图片编码失败");
}

@end
