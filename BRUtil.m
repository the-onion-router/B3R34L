#import "BRUtil.h"

void BRLog(NSString *fmt, ...) {
    va_list a; va_start(a, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:a];
    va_end(a);
    NSLog(@"[BeRealCam] %@", s);
}

BOOL BRSwizzleInstance(Class cls, SEL orig, SEL repl) {
    Method m1 = class_getInstanceMethod(cls, orig);
    Method m2 = class_getInstanceMethod(cls, repl);
    if (!m1 || !m2) { BRLog(@"swizzle fail %@ %@", cls, NSStringFromSelector(orig)); return NO; }
    method_exchangeImplementations(m1, m2);
    return YES;
}

BOOL BRSwizzleClass(Class cls, SEL orig, SEL repl) {
    return BRSwizzleInstance(object_getClass(cls), orig, repl);
}

UIWindow *BRKeyWindow(void) {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w.isKeyWindow) return w;
        }
    }
    return UIApplication.sharedApplication.windows.firstObject;
}

UIViewController *BRTopViewController(void) {
    UIViewController *vc = BRKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:UINavigationController.class])
        vc = ((UINavigationController *)vc).visibleViewController ?: vc;
    if ([vc isKindOfClass:UITabBarController.class])
        vc = ((UITabBarController *)vc).selectedViewController ?: vc;
    return vc;
}

NSString *BRMediaFolder(void) {
    NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/BeRealCam"];
    [[NSFileManager defaultManager] createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL];
    return p;
}
