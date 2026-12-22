#import "BRMovieWriter.h"
#import "BRMediaSource.h"
#import "BRUtil.h"

@interface BRMovieWriter ()
@property (nonatomic, strong) AVAssetWriter *writer;
@property (nonatomic, strong) AVAssetWriterInput *input;
@property (nonatomic, strong) AVAssetWriterInputPixelBufferAdaptor *adaptor;
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, weak) id delegate;
@property (nonatomic, weak) AVCaptureMovieFileOutput *output;
@property (nonatomic, copy) NSArray *connections;
@property (nonatomic, strong) dispatch_source_t timer;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, assign) NSUInteger frames;
@property (nonatomic, assign) BOOL writing;
@end

@implementation BRMovieWriter

+ (instancetype)shared {
    static BRMovieWriter *s; static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [BRMovieWriter new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.venice.berealcam.writer", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (BOOL)isWriting { return _writing; }

- (void)beginWritingToURL:(NSURL *)url
                   output:(AVCaptureMovieFileOutput *)output
                 delegate:(id)delegate
              connections:(NSArray *)connections {
    [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    _url = url; _output = output; _delegate = delegate; _connections = connections;
    _frames = 0;

    CGSize size = CGSizeMake(1080, 1920);
    AVCaptureConnection *c = connections.firstObject;
    if (c && (c.videoOrientation == AVCaptureVideoOrientationLandscapeRight ||
              c.videoOrientation == AVCaptureVideoOrientationLandscapeLeft))
        size = CGSizeMake(1920, 1080);

    NSError *e = nil;
    _writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeQuickTimeMovie error:&e];
    if (!_writer) { BRLog(@"writer %@", e); return; }

    NSDictionary *settings = @{
        AVVideoCodecKey : AVVideoCodecTypeH264,
        AVVideoWidthKey : @(size.width),
        AVVideoHeightKey : @(size.height),
        AVVideoCompressionPropertiesKey : @{
            AVVideoAverageBitRateKey : @(8000000),
            AVVideoProfileLevelKey : AVVideoProfileLevelH264HighAutoLevel
        }
    };
    _input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
    _input.expectsMediaDataInRealTime = YES;
    _adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:_input
                                   sourcePixelBufferAttributes:@{
        (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA),
        (id)kCVPixelBufferWidthKey : @(size.width),
        (id)kCVPixelBufferHeightKey : @(size.height) }];
    if (![_writer canAddInput:_input]) { BRLog(@"cannot add input"); return; }
    [_writer addInput:_input];
    if (![_writer startWriting]) { BRLog(@"start fail %@", _writer.error); return; }
    [_writer startSessionAtSourceTime:kCMTimeZero];
    _writing = YES;

    __weak typeof(self) ws = self;
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    dispatch_source_set_timer(_timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 30, NSEC_PER_MSEC * 5);
    dispatch_source_set_event_handler(_timer, ^{ [ws appendFrame]; });
    dispatch_resume(_timer);
}

- (void)appendFrame {
    if (!_writing) return;
    if (!_input.isReadyForMoreMediaData) return;
    if (_frames > 30 * 60) { [self finishWithError:nil]; return; }

    CVPixelBufferRef pb = NULL;
    CVPixelBufferPoolRef pool = _adaptor.pixelBufferPool;
    CGSize size = CGSizeMake(CVPixelBufferGetWidth(NULL), 0);
    NSDictionary *attrs = _adaptor.sourcePixelBufferAttributes;
    size = CGSizeMake([attrs[(id)kCVPixelBufferWidthKey] doubleValue],
                      [attrs[(id)kCVPixelBufferHeightKey] doubleValue]);
    if (pool) CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb);
    if (!pb) return;

    CIImage *img = [[BRMediaSource shared] currentImage];
    if (img) {
        CGRect ext = img.extent;
        CGFloat s = MAX(size.width / ext.size.width, size.height / ext.size.height);
        CGFloat nw = ext.size.width * s, nh = ext.size.height * s;
        CGAffineTransform tr = CGAffineTransformMake(s, 0, 0, s,
            (size.width - nw) / 2, (size.height - nh) / 2);
        CIContext *ci = [CIContext context];
        [ci render:[img imageByApplyingTransform:tr] toCVPixelBuffer:pb
              bounds:CGRectMake(0, 0, size.width, size.height)
          colorSpace:CGColorSpaceCreateWithName(kCGColorSpaceSRGB)];
    }
    [_adaptor appendPixelBuffer:pb withPresentationTime:CMTimeMake(_frames, 30)];
    CVPixelBufferRelease(pb);
    _frames++;
}

- (void)finishWithError:(NSError *)err {
    if (!_writing) return;
    _writing = NO;
    if (_timer) { dispatch_source_cancel(_timer); _timer = nil; }
    [_input markAsFinished];
    NSURL *url = _url;
    id delegate = _delegate;
    AVCaptureMovieFileOutput *output = _output;
    NSArray *conns = _connections;
    [_writer finishWritingWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([delegate respondsToSelector:@selector(captureOutput:didFinishRecordingToOutputFileURL:fromConnections:error:)])
                [delegate captureOutput:output didFinishRecordingToOutputFileURL:url fromConnections:conns error:err];
        });
    }];
}
@end
