#import "BRModelBlur.h"
#import "BRDiag.h"
#import <objc/runtime.h>

static BOOL br_NO(id self, SEL _cmd) { return NO; }

static void swizzleGetter(Class cls, NSString *name) {
    SEL s = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(cls, s);
    if (!m) return;
    const char *ret = method_getTypeEncoding(m);
    if (ret[0] != 'B' && ret[0] != 'c') return;
    class_addMethod(cls, NSSelectorFromString([@"br_" stringByAppendingString:name]), (IMP)br_NO, ret);
    method_exchangeImplementations(m, class_getInstanceMethod(cls, NSSelectorFromString([@"br_" stringByAppendingString:name])));
    BRDiagLog(@"blur hook %@.%@", NSStringFromClass(cls), name);
}

void BRInstallModelBlur(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        int n = objc_getClassList(NULL, 0);
        if (n <= 0) return;
        Class *list = malloc(sizeof(Class) * n);
        n = objc_getClassList(list, n);
        NSArray *keys = @[@"Post", @"Feed", @"Moment", @"Timeline", @"Real"];
        NSArray *props = @[@"isBlurred", @"blurred", @"shouldBlur", @"isLocked", @"needsBlur", @"hasBlur"];
        for (int i = 0; i < n; i++) {
            NSString *cn = NSStringFromClass(list[i]);
            BOOL hit = NO;
            for (NSString *k in keys) if ([cn containsString:k]) { hit = YES; break; }
            if (!hit) continue;
            for (NSString *p in props) swizzleGetter(list[i], p);
        }
        free(list);
        BRDiagLog(@"model blur scan done (%d classes)", n);
    });
}
