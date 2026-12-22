#import "BRUI.h"
#import "BRUtil.h"
#import "BRMediaSource.h"
#import "BRBlurKiller.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static UIWindow *gWin;

@interface BRPassView : UIView @end
@implementation BRPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return v == self ? nil : v;
}
@end

@interface BRPanelVC : UIViewController <PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIButton *btn;
@end

@implementation BRPanelVC

- (void)loadView { self.view = [BRPassView new]; self.view.backgroundColor = UIColor.clearColor; }

- (void)viewDidLoad {
    [super viewDidLoad];
    _btn = [UIButton buttonWithType:UIButtonTypeSystem];
    _btn.frame = CGRectMake(16, 120, 58, 58);
    _btn.layer.cornerRadius = 29;
    _btn.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    _btn.titleLabel.font = [UIFont boldSystemFontOfSize:10];
    _btn.tintColor = UIColor.whiteColor;
    [_btn setTitle:@"OFF" forState:UIControlStateNormal];
    [_btn addTarget:self action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)];
    [_btn addGestureRecognizer:lp];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
    [_btn addGestureRecognizer:pan];
    [self.view addSubview:_btn];
}

- (void)pan:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.view];
    _btn.center = CGPointMake(_btn.center.x + t.x, _btn.center.y + t.y);
    [g setTranslation:CGPointZero inView:self.view];
}

- (void)tap {
    if ([BRMediaSource shared].isActive) { [[BRMediaSource shared] stop]; [self refresh]; return; }
    PHPickerConfiguration *c = [PHPickerConfiguration new];
    c.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
    c.selectionLimit = 10;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:c];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    BRSetBlurRemoval(!BRBlurRemoval());
    [self refresh];
}

- (void)refresh {
    BOOL act = [BRMediaSource shared].isActive;
    [_btn setTitle:(act ? [NSString stringWithFormat:@"ON %lu", (unsigned long)[BRMediaSource shared].count] : @"OFF")
          forState:UIControlStateNormal];
    _btn.backgroundColor = act ? [UIColor colorWithRed:0.1 green:0.55 blue:0.35 alpha:0.85]
                               : [UIColor colorWithWhite:0 alpha:0.65];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;

    NSString *dir = BRMediaFolder();
    dispatch_group_t grp = dispatch_group_create();

    for (PHPickerResult *r in results) {
        NSItemProvider *p = r.itemProvider;
        if ([p hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
            dispatch_group_enter(grp);
            [p loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier
                                     completionHandler:^(NSURL *url, NSError *e) {
                if (url) {
                    NSString *dst = [dir stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"%08u_%@", arc4random(), url.lastPathComponent]];
                    [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:dst error:NULL];
                }
                dispatch_group_leave(grp);
            }];
        } else if ([p canLoadObjectOfClass:UIImage.class]) {
            dispatch_group_enter(grp);
            [p loadObjectOfClass:UIImage.class completionHandler:^(UIImage *img, NSError *e) {
                if (img) {
                    NSData *d = UIImageJPEGRepresentation(img, 0.95);
                    NSString *dst = [dir stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"%08u.jpg", arc4random()]];
                    [d writeToFile:dst atomically:YES];
                }
                dispatch_group_leave(grp);
            }];
        }
    }

    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        // 新規分だけを対象にするため、既存を消してから読み直す
        [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        [self reloadAll];
    });
}

- (void)reloadAll {
    // 直前に保存したファイルは既に削除済みなので、再度ピッカーから来た分を残す必要がある
    // → 保存は完了済みなのでフォルダを走査
    [[BRMediaSource shared] loadFolder:BRMediaFolder()];
    [self refresh];
}
@end

void BRInstallUI(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindowScene *scene = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class]) { scene = (id)s; break; }
        if (!scene) return;
        gWin = [[UIWindow alloc] initWithWindowScene:scene];
        gWin.windowLevel = UIWindowLevelAlert - 1;
        gWin.backgroundColor = UIColor.clearColor;
        gWin.rootViewController = [BRPanelVC new];
        gWin.hidden = NO;
        BRLog(@"UI ready");
    });
}
