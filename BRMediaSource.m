#import "BRMediaSource.h"
#import "BRUtil.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

@interface BRMediaSource () {
    NSLock *_lock;
    NSMutableArray *_items;          // @{@"url":NSURL, @"video":@(BOOL)}
    NSUInteger _index;
    CIImage *_frame;
    CIImage *_frozen;
    AVAssetReader *_reader;
    AVAssetReaderTrackOutput *_trackOut;
    dispatch_queue_t _pump;
    dispatch_source_t _timer;
    CIContext *_ci;
    CVPixelBufferPoolRef _pool;
    CGSize _poolSize;
    OSType _poolFmt;
    BOOL _active;
}
@end

@implementation BRMediaSource

+ (instancetype)shared {
    static BRMediaSource *s; static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [BRMediaSource new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _lock = [NSLock new];
        _items = [NSMutableArray array];
        _ci = [CIContext contextWithOptions:@{ kCIContextWorkingColorSpace : (id)kCFNull,
                                               kCIContextUseSoftwareRenderer : @NO }];
        _pump = dispatch_queue_create("com.venice.berealcam.pump", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (BOOL)isActive { return _active; }
- (NSUInteger)count { return _items.count; }

- (void)stop {
    _active = NO;
    [self stopPump];
    [_lock lock];
    [_items removeAllObjects];
    _index = 0;
    _frame = nil;
    _frozen = nil;
    [_lock unlock];
    [_reader cancelReading];
    _reader = nil; _trackOut = nil;
    if (_pool) { CVPixelBufferPoolRelease(_pool); _pool = NULL; }
}

- (void)loadFolder:(NSString *)folder {
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL];
    names = [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    NSMutableArray *urls = [NSMutableArray array];
    NSSet *img = [NSSet setWithArray:@[@"jpg", @"jpeg", @"png", @"heic", @"heif"]];
    NSSet *vid = [NSSet setWithArray:@[@"mov", @"mp4", @"m4v"]];
    for (NSString *n in names) {
        NSString *ext = n.pathExtension.lowercaseString;
        if ([img containsObject:ext] || [vid containsObject:ext])
            [urls addObject:[NSURL fileURLWithPath:[folder stringByAppendingPathComponent:n]]];
    }
    [self loadURLs:urls];
}

- (void)loadURLs:(NSArray<NSURL *> *)urls {
    [self stop];
    [_lock lock];
    for (NSURL *u in urls) {
        NSString *ext = u.pathExtension.lowercaseString;
        BOOL video = [@[@"mov", @"mp4", @"m4v"] containsObject:ext];
        [_items addObject:@{ @"url": u, @"video": @(video) }];
    }
    [_lock unlock];
    if (!_items.count) { BRLog(@"no media"); return; }
    _active = YES;
    [self showItemAtIndex:0];
    [self startPump];
    BRLog(@"loaded %lu items", (unsigned long)_items.count);
}

- (void)showItemAtIndex:(NSUInteger)i {
    [_lock lock];
    if (i >= _items.count) { [_lock unlock]; return; }
    _index = i;
    NSDictionary *it = _items[i];
    BOOL video = [it[@"video"] boolValue];
    NSURL *url = it[@"url"];
    [_lock unlock];

    if (!video) {
        UIImage *ui = [UIImage imageWithContentsOfFile:url.path];
        CIImage *ci = ui ? [CIImage imageWithCGImage:ui.CGImage] : nil;
        [_lock lock]; _frame = ci; [_lock unlock];
        [_reader cancelReading]; _reader = nil; _trackOut = nil;
        return;
    }

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    NSError *e = nil;
    AVAssetReader *r = [AVAssetReader assetReaderWithAsset:asset error:&e];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!r || !track) { BRLog(@"reader fail %@", e); return; }
    AVAssetReaderTrackOutput *o = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track
        outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA) }];
    o.alwaysCopiesSampleData = NO;
    if (![r canAddOutput:o]) { BRLog(@"cannot add output"); return; }
    [r addOutput:o];
    [r startReading];
    [_lock lock]; _reader = r; _trackOut = o; [_lock unlock];
}

- (void)startPump {
    [self stopPump];
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _pump);
    dispatch_source_set_timer(_timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 30, NSEC_PER_MSEC * 4);
    __weak typeof(self) ws = self;
    dispatch_source_set_event_handler(_timer, ^{ [ws tick]; });
    dispatch_resume(_timer);
}

- (void)stopPump {
    if (_timer) { dispatch_source_cancel(_timer); _timer = nil; }
}

- (void)tick {
    if (!_active) return;
    AVAssetReaderTrackOutput *out = _trackOut;
    if (!out) {
        // 静止画: そのまま保持
        return;
    }
    CMSampleBufferRef sb = [out copyNextSampleBuffer];
    if (!sb) {
        // ループ
        [_reader cancelReading];
        NSUInteger next = _index + 1;
        if (next >= _items.count) next = 0;
        [self showItemAtIndex:next];
        return;
    }
    CVPixelBufferRef pb = CMSampleBufferGetImageBuffer(sb);
    if (pb) {
        CIImage *ci = [CIImage imageWithCVPixelBuffer:pb];
        [_lock lock]; _frame = ci; [_lock unlock];
    }
    CFRelease(sb);
}

- (CIImage *)currentImage {
    [_lock lock];
    CIImage *f = _frozen ?: _frame;
    [_lock unlock];
    return f;
}

- (void)freezeAndAdvance {
    [_lock lock];
    _frozen = _frame;
    [_lock unlock];
    if (_items.count > 1) {
        NSUInteger next = (_index + 1) % _items.count;
        [self showItemAtIndex:next];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        [_lock lock];
        _frozen = nil;
        [_lock unlock];
    });
}

- (CVPixelBufferRef)poolBufferForSize:(CGSize)size format:(OSType)fmt CF_RETURNS_RETAINED {
    if (!_pool || !CGSizeEqualToSize(_poolSize, size) || _poolFmt != fmt) {
        if (_pool) { CVPixelBufferPoolRelease(_pool); _pool = NULL; }
        NSDictionary *attrs = @{
            (id)kCVPixelBufferPixelFormatTypeKey : @(fmt),
            (id)kCVPixelBufferWidthKey : @(size.width),
            (id)kCVPixelBufferHeightKey : @(size.height),
            (id)kCVPixelBufferIOSurfacePropertiesKey : @{}
        };
        CVPixelBufferPoolCreate(kCFAllocatorDefault, NULL, (__bridge CFDictionaryRef)attrs, &_pool);
        _poolSize = size; _poolFmt = fmt;
    }
    CVPixelBufferRef pb = NULL;
    if (_pool) CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, _pool, &pb);
    return pb;
}

- (CVPixelBufferRef)copyPixelBufferForSize:(CGSize)size format:(OSType)fmt CF_RETURNS_RETAINED {
    CIImage *img = [self currentImage];
    if (!img) return NULL;
    CVPixelBufferRef pb = [self poolBufferForSize:size format:fmt];
    if (!pb) return NULL;

    CGRect ext = img.extent;
    CGFloat s = MAX(size.width / ext.size.width, size.height / ext.size.height);
    CGFloat nw = ext.size.width * s, nh = ext.size.height * s;
    CGAffineTransform tr = CGAffineTransformMake(s, 0, 0, s,
        (size.width - nw) / 2 - ext.origin.x * s,
        (size.height - nh) / 2 - ext.origin.y * s);
    CIImage *scaled = [img imageByApplyingTransform:tr];
    [_ci render:scaled toCVPixelBuffer:pb
          bounds:CGRectMake(0, 0, size.width, size.height)
      colorSpace:CGColorSpaceCreateWithName(kCGColorSpaceSRGB)];
    return pb;
}

- (UIImage *)currentUIImage {
    CIImage *img = [self currentImage];
    if (!img) return nil;
    CGImageRef cg = [_ci createCGImage:img fromRect:img.extent];
    if (!cg) return nil;
    UIImage *ui = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return ui;
}

- (NSData *)frozenJPEG {
    CIImage *img = [self currentImage];
    if (!_active || !img) return nil;
    CGImageRef cg = [_ci createCGImage:img fromRect:img.extent];
    if (!cg) return nil;
    NSMutableData *d = [NSMutableData data];
    CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)d, CFSTR("public.jpeg"), 1, NULL);
    if (dst) {
        CGImageDestinationAddImage(dst, cg, (__bridge CFDictionaryRef)@{
            (__bridge NSString *)kCGImageDestinationLossyCompressionQuality : @0.94 });
        CGImageDestinationFinalize(dst);
        CFRelease(dst);
    }
    CGImageRelease(cg);
    return d.length ? d : nil;
}

@end
