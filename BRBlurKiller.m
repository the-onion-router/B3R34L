#import "BRBlurKiller.h"
#import "BRDiag.h"
#import <UIKit/UIKit.h>

static BOOL gOn = YES;
void BRSetBlurRemoval(BOOL on) { gOn = on; }
BOOL BRBlurRemoval(void) { return gOn; }

static void stripFilters(UIView *v) {
    NSArray *f = v.layer.filters;
    if (!f.count) return;
    for (id o in f) {
        if ([o respondsToSelector:@selector(name)] && [[o name] isEqualToString:@"CIGaussianBlur"]) {
            v.layer.filters = nil;
            return;
        }
    }
}

static void stripEffect(UIView *v) {
    if ([v isKindOfClass:UIVisualEffectView.class]) {
        UIVisualEffectView *e = (id)v;
        if (e.effect) e.effect = nil;
    }
}

static void scan(UIView *v, BOOL inCell) {
    stripFilters(v);
    if (inCell || [NSStringFromClass(v.class) containsString:@"Blur"]) stripEffect(v);
    BOOL cell = inCell || [v isKindOfClass:UICollectionViewCell.class] || [v isKindOfClass:UITableViewCell.class];
    for (UIView *s in v.subviews) scan(s, cell);
}

static void tick(void) {
    if (!gOn) return;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) scan(w, NO);
    }
}

void BRInstallBlurKiller(void) {
    static dispatch_source_t t;
    t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(t, DISPATCH_TIME_NOW, NSEC_PER_SEC / 5, NSEC_PER_MSEC * 50);
    dispatch_source_set_event_handler(t, ^{ tick(); });
    dispatch_resume(t);
}
