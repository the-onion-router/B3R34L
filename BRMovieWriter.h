#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

@interface BRMovieWriter : NSObject
@property (nonatomic, readonly) BOOL isWriting;
+ (instancetype)shared;
- (void)beginWritingToURL:(NSURL *)url
                   output:(AVCaptureMovieFileOutput *)output
                 delegate:(id)delegate
              connections:(NSArray *)connections;
- (void)finishWithError:(NSError *)err;
@end
