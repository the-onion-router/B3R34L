#import "BRPreview.h"
#import "BRDiag.h"
#import "BRMediaSource.h"
#import <AVFoundation/AVFoundation.h>

static char kKey;
static dispatch_source_t gTimer;
static dispatch_queue_t gRender;

static void scan(CALayer *l, NSMutableArray *out) {
    if ([l isKindOfClass:AVCaptureVideoPreviewLayer.class]) [out addObject:l];
    for (CALayer *s in l.sublayers) scan(s, out);
}

static void attach(AVCaptureVideoPreviewLayer *pl) {
    if (objc_getAssociatedObject(pl, &kKey)) return;
    UIView *host = [pl.superlayer.delegate isKindOfClass:UIView.class] ? (UIView *)pl.superlayer.delegate : nil;
    if (!host) return;
    UIImageView *iv = [[UIImageView alloc] initWithFrame:host.bounds];
    iv.contentMode = UIViewContentModeScaleAspectFill;
    iv.clipsToBounds = YES;
    iv.userInteractionEnabled = NO;
    iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    NSUInteger i = [host.layer.sublayers indexOfObject:pl];
    if (i == NSNotFound) i = 0;
    [host insertSubview:iv atIndex:i];
    objc_setAssociatedObject(pl, &kKey, iv, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    pl.opacity = 0;
    BRDiagLog(@"preview attached");
}

static NSArray *allLayers(void) {
    NSMutableArray *a = [NSMutableArray array];
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) scan(w.layer, a);
    }
    return a;
}

static void tick(void) {
    if (![BRMediaSource shared].isActive) return;
    NSArray *layers = allLayers();
    for (AVCaptureVideoPreviewLayer *pl in layers) attach(pl);
    if (!layers.count) return;
    dispatch_async(gRender, ^{
        UIImage *img = [[BRMediaSource shared] currentUIImage];
        if (!img) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            for (AVCaptureVideoPreviewLayer *pl in layers) {
                UIImageView *iv = objc_getAssociatedObject(pl, &kKey);
                if (iv) iv.image = img;
            }
        });
    });
}

void BRPreviewStart(void) {
    if (!gRender) gRender = dispatch_queue_create("com.venice.berealcam.render", DISPATCH_QUEUE_SERIAL);
    if (gTimer) return;
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gTimer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 30, NSEC_PER_MSEC * 4);
    dispatch_source_set_event_handler(gTimer, ^{ tick(); });
    dispatch_resume(gTimer);
}

void BRPreviewStop(void) {
    if (gTimer) { dispatch_source_cancel(gTimer); gTimer = nil; }
    for (AVCaptureVideoPreviewLayer *pl in allLayers()) {
        UIImageView *iv = objc_getAssociatedObject(pl, &kKey);
        if (iv) {
            [iv removeFromSuperview];
            objc_setAssociatedObject(pl, &kKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        pl.opacity = 1;
    }
}
