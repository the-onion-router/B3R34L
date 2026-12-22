#import "BRHooks.h"
#import "BRMediaSource.h"
#import "BRMovieWriter.h"
#import "BRUtil.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

static char kBRProxyKey;

static CMSampleBufferRef BRSampleBufferFromPixelBuffer(CVPixelBufferRef pb, CMSampleBufferRef templ) {
    CMVideoFormatDescriptionRef fd = NULL;
    if (CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, pb, &fd) != noErr) return NULL;
    CMSampleTimingInfo timing;
    if (!templ || CMSampleBufferGetSampleTimingInfo(templ, 0, &timing) != noErr) {
        timing.duration = CMTimeMake(1, 30);
        timing.presentationTimeStamp = CMClockGetTime(CMClockGetHostTimeClock());
        timing.decodeTimeStamp = kCMTimeInvalid;
    }
    CMSampleBufferRef out = NULL;
    CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, pb, fd, &timing, &out);
    CFRelease(fd);
    return out;
}

#pragma mark - 映像データ出力の差し替え

@interface BRVideoProxy : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate>
@property (nonatomic, weak) id real;
@end

@implementation BRVideoProxy
- (void)captureOutput:(AVCaptureOutput *)output
    didOutputSampleBuffer:(CMSampleBufferRef)sb
           fromConnection:(AVCaptureConnection *)conn {
    id real = self.real;
    if (!real) return;
    CMSampleBufferRef use = sb, mine = NULL;

    if ([BRMediaSource shared].isActive) {
        CVPixelBufferRef src = CMSampleBufferGetImageBuffer(sb);
        if (src) {
            CGSize sz = CGSizeMake(CVPixelBufferGetWidth(src), CVPixelBufferGetHeight(src));
            OSType fmt = CVPixelBufferGetPixelFormatType(src);
            CVPixelBufferRef pb = [[BRMediaSource shared] copyPixelBufferForSize:sz format:fmt];
            if (pb) {
                mine = BRSampleBufferFromPixelBuffer(pb, sb);
                CVPixelBufferRelease(pb);
                if (mine) use = mine;
            }
        }
    }
    if ([real respondsToSelector:@selector(captureOutput:didOutputSampleBuffer:fromConnection:)])
        [real captureOutput:output didOutputSampleBuffer:use fromConnection:conn];
    if (mine) CFRelease(mine);
}

- (void)captureOutput:(AVCaptureOutput *)output
    didDropSampleBuffer:(CMSampleBufferRef)sb
           fromConnection:(AVCaptureConnection *)conn {
    id real = self.real;
    if ([real respondsToSelector:@selector(captureOutput:didDropSampleBuffer:fromConnection:)])
        [real captureOutput:output didDropSampleBuffer:sb fromConnection:conn];
}
@end

static void (*orig_setDelegate)(id, SEL, id, dispatch_queue_t);
static void hook_setDelegate(id self, SEL _cmd, id delegate, dispatch_queue_t q) {
    AVCaptureVideoDataOutput *out = (AVCaptureVideoDataOutput *)self;
    BRVideoProxy *proxy = objc_getAssociatedObject(out, &kBRProxyKey);
    if (!proxy) {
        proxy = [BRVideoProxy new];
        objc_setAssociatedObject(out, &kBRProxyKey, proxy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    proxy.real = delegate;
    orig_setDelegate(self, _cmd, delegate ? (id)proxy : nil, q);
}

#pragma mark - 静止画の差し替え

static NSData *(*orig_fileData)(id, SEL);
static NSData *hook_fileData(id self, SEL _cmd) {
    NSData *d = [[BRMediaSource shared] frozenJPEG];
    if (d) return d;
    return orig_fileData(self, _cmd);
}

static CVPixelBufferRef (*orig_pixelBuffer)(id, SEL);
static CVPixelBufferRef hook_pixelBuffer(id self, SEL _cmd) {
    if ([BRMediaSource shared].isActive) {
        CGSize sz = CGSizeMake(1080, 1920);
        CVPixelBufferRef pb = [[BRMediaSource shared] copyPixelBufferForSize:sz format:kCVPixelFormatType_32BGRA];
        if (pb) return (CVPixelBufferRef)CFAutorelease(pb);
    }
    return orig_pixelBuffer(self, _cmd);
}

static void (*orig_capturePhoto)(id, SEL, AVCapturePhotoSettings *, id);
static void hook_capturePhoto(id self, SEL _cmd, AVCapturePhotoSettings *s, id d) {
    if ([BRMediaSource shared].isActive) [[BRMediaSource shared] freezeAndAdvance];
    orig_capturePhoto(self, _cmd, s, d);
}

static id (*orig_settingsWithFormat)(id, SEL, NSDictionary *);
static id hook_settingsWithFormat(id self, SEL _cmd, NSDictionary *fmt) {
    NSMutableDictionary *m = fmt ? [fmt mutableCopy] : [NSMutableDictionary dictionary];
    m[AVVideoCodecKey] = AVVideoCodecTypeJPEG;
    return orig_settingsWithFormat(self, _cmd, m);
}

#pragma mark - 動画録画の差し替え

static void (*orig_startRec)(id, SEL, NSURL *, id);
static void hook_startRec(id self, SEL _cmd, NSURL *url, id delegate) {
    if (![BRMediaSource shared].isActive) { orig_startRec(self, _cmd, url, delegate); return; }
    [[BRMovieWriter shared] beginWritingToURL:url
                                       output:(AVCaptureMovieFileOutput *)self
                                     delegate:delegate
                                  connections:[(AVCaptureMovieFileOutput *)self connections]];
}

static void (*orig_stopRec)(id, SEL);
static void hook_stopRec(id self, SEL _cmd) {
    if ([BRMovieWriter shared].isWriting) { [[BRMovieWriter shared] finishWithError:nil]; return; }
    orig_stopRec(self, _cmd);
}

static BOOL (*orig_isRecording)(id, SEL);
static BOOL hook_isRecording(id self, SEL _cmd) {
    if ([BRMovieWriter shared].isWriting) return YES;
    return orig_isRecording(self, _cmd);
}

#pragma mark - install

void BRInstallHooks(void) {
    Class vdo = NSClassFromString(@"AVCaptureVideoDataOutput");
    if (vdo) {
        Method m = class_getInstanceMethod(vdo, @selector(setSampleBufferDelegate:queue:));
        if (m) {
            orig_setDelegate = (void *)method_getImplementation(m);
            class_addMethod(vdo, @selector(br_setSampleBufferDelegate:queue:),
                            (IMP)hook_setDelegate, method_getTypeEncoding(m));
            Method repl = class_getInstanceMethod(vdo, @selector(br_setSampleBufferDelegate:queue:));
            if (repl) method_exchangeImplementations(m, repl);
        }
    }

    Class photo = NSClassFromString(@"AVCapturePhoto");
    if (photo) {
        Method a = class_getInstanceMethod(photo, @selector(fileDataRepresentation));
        if (a) {
            orig_fileData = (void *)method_getImplementation(a);
            class_addMethod(photo, @selector(br_fileDataRepresentation), (IMP)hook_fileData, method_getTypeEncoding(a));
            Method repl = class_getInstanceMethod(photo, @selector(br_fileDataRepresentation));
            if (repl) method_exchangeImplementations(a, repl);
        }

        Method b = class_getInstanceMethod(photo, @selector(pixelBuffer));
        if (b) {
            orig_pixelBuffer = (void *)method_getImplementation(b);
            class_addMethod(photo, @selector(br_pixelBuffer), (IMP)hook_pixelBuffer, method_getTypeEncoding(b));
            Method repl = class_getInstanceMethod(photo, @selector(br_pixelBuffer));
            if (repl) method_exchangeImplementations(b, repl);
        }
    }

    Class pOut = NSClassFromString(@"AVCapturePhotoOutput");
    if (pOut) {
        Method c = class_getInstanceMethod(pOut, @selector(capturePhotoWithSettings:delegate:));
        if (c) {
            orig_capturePhoto = (void *)method_getImplementation(c);
            class_addMethod(pOut, @selector(br_capturePhotoWithSettings:delegate:),
                            (IMP)hook_capturePhoto, method_getTypeEncoding(c));
            Method repl = class_getInstanceMethod(pOut, @selector(br_capturePhotoWithSettings:delegate:));
            if (repl) method_exchangeImplementations(c, repl);
        }
    }

    Class settings = NSClassFromString(@"AVCapturePhotoSettings");
    if (settings) {
        Class meta = object_getClass(settings);
        Method d = class_getClassMethod(settings, @selector(photoSettingsWithFormat:));
        if (d) {
            orig_settingsWithFormat = (void *)method_getImplementation(d);
            class_addMethod(meta, @selector(br_photoSettingsWithFormat:),
                            (IMP)hook_settingsWithFormat, method_getTypeEncoding(d));
            Method repl = class_getClassMethod(settings, @selector(br_photoSettingsWithFormat:));
            if (repl) method_exchangeImplementations(d, repl);
        }
    }

    Class movie = NSClassFromString(@"AVCaptureMovieFileOutput");
    if (movie) {
        Method e = class_getInstanceMethod(movie, @selector(startRecordingToOutputFileURL:recordingDelegate:));
        if (e) {
            orig_startRec = (void *)method_getImplementation(e);
            class_addMethod(movie, @selector(br_startRecordingToOutputFileURL:recordingDelegate:),
                            (IMP)hook_startRec, method_getTypeEncoding(e));
            Method repl = class_getInstanceMethod(movie, @selector(br_startRecordingToOutputFileURL:recordingDelegate:));
            if (repl) method_exchangeImplementations(e, repl);
        }

        Method f = class_getInstanceMethod(movie, @selector(stopRecording));
        if (f) {
            orig_stopRec = (void *)method_getImplementation(f);
            class_addMethod(movie, @selector(br_stopRecording), (IMP)hook_stopRec, method_getTypeEncoding(f));
            Method repl = class_getInstanceMethod(movie, @selector(br_stopRecording));
            if (repl) method_exchangeImplementations(f, repl);
        }

        Method g = class_getInstanceMethod(movie, @selector(isRecording));
        if (g) {
            orig_isRecording = (void *)method_getImplementation(g);
            class_addMethod(movie, @selector(br_isRecording), (IMP)hook_isRecording, method_getTypeEncoding(g));
            Method repl = class_getInstanceMethod(movie, @selector(br_isRecording));
            if (repl) method_exchangeImplementations(g, repl);
        }
    }

    BRLog(@"hooks installed");
}
