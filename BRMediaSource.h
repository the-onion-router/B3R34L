#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreImage/CoreImage.h>

@interface BRMediaSource : NSObject
@property (nonatomic, readonly, getter=isActive) BOOL active;
@property (nonatomic, readonly) NSUInteger count;
+ (instancetype)shared;
- (void)loadURLs:(NSArray<NSURL *> *)urls;
- (void)loadFolder:(NSString *)folder;
- (void)stop;
- (void)freezeAndAdvance;
- (CIImage *)currentImage;
- (CVPixelBufferRef)copyPixelBufferForSize:(CGSize)size format:(OSType)fmt CF_RETURNS_RETAINED;
- (UIImage *)currentUIImage;
- (NSData *)frozenJPEG;
@end
