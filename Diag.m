#import "BRDiag.h"

static NSMutableArray<NSString *> *gLines;
static __weak UILabel *gLabel;

static void flush(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        gLabel.text = [gLines componentsJoinedByString:@"\n"];
    });
}

void BRDiagSetLabel(UILabel *l) { gLabel = l; flush(); }

void BRDiagLog(NSString *fmt, ...) {
    static dispatch_once_t o;
    dispatch_once(&o, ^{ gLines = [NSMutableArray array]; });
    va_list a; va_start(a, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:a];
    va_end(a);
    NSLog(@"[BeRealCam] %@", s);
    dispatch_async(dispatch_get_main_queue(), ^{
        [gLines addObject:s];
        while (gLines.count > 10) [gLines removeObjectAtIndex:0];
        flush();
    });
}

static void walk(UIView *v, int d, NSMutableString *sb) {
    if (d > 12) return;
    NSString *pad = [@"" stringByPaddingToLength:d * 2 withString:@" " startingAtIndex:0];
    [sb appendFormat:@"%@%@\n", pad, NSStringFromClass(v.class)];
    if (v.layer.filters.count) [sb appendFormat:@"%@  <filters>\n", pad];
    for (UIView *s in v.subviews) walk(s, d + 1, sb);
}

void BRDiagDumpHierarchy(void) {
    NSMutableString *sb = [NSMutableString string];
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) walk(w, 0, sb);
    }
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/BeRealCam/hierarchy.txt"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path.stringByDeletingLastPathComponent
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [sb writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    BRDiagLog(@"dump: %lu bytes", (unsigned long)sb.length);
}
