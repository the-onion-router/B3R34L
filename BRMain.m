#import <Foundation/Foundation.h>
#import "BRHooks.h"
#import "BRBlurKiller.h"
#import "BRUI.h"

__attribute__((constructor))
static void BRInit(void) {
    @autoreleasepool {
        BRInstallHooks();
        BRInstallBlurKiller();
        BRInstallUI();
    }
}
