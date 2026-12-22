#import "BRBlurKiller.h"
#import <UIKit/UIKit.h>

static BOOL gOn = YES;

void BRSetBlurRemoval(BOOL on) { gOn = on; }
BOOL BRBlurRemoval(void) { return gOn; }

static void strip(UIView *v) {
    if ([v isKindOfClass:UIVisualEffectView.class]) {
        UIVisualEffectView *e = (id)v;
        if (e.effect) e.effect = nil;
    }
    if (v.layer.filters.count) v.layer.filters = nil;
    for (UIView *s in v.subviews) strip(s);
}

static void scan(UIView *v) {
    if ([v isKindOfClass:UICollectionViewCell.class] ||
        [v isKindOfClass:UITableViewCell.class]) { strip(v); return; }
    if ([NSStringFromClass(v.class) containsString:@"Blur"]) { strip(v); return; }
    for (UIView *s in v.subviews) scan(s);
}

static void tick(void) {
    if (!gOn) return;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) scan(w);
    }
}

void BRInstallBlurKiller(void) {
    static dispatch_source_t t;
    t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(t, DISPATCH_TIME_NOW, NSEC_PER_SEC / 5, NSEC_PER_MSEC * 50);
    dispatch_source_set_event_handler(t, ^{ tick(); });
    dispatch_resume(t);
}
