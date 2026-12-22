#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

BOOL BRSwizzleInstance(Class cls, SEL orig, SEL repl);
BOOL BRSwizzleClass(Class cls, SEL orig, SEL repl);
UIViewController *BRTopViewController(void);
UIWindow *BRKeyWindow(void);
NSString *BRMediaFolder(void);
void BRLog(NSString *fmt, ...);
