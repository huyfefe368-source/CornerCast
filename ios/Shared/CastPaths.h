#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "FrameOrientation.h"

NSURL * _Nullable CastDirectory(void);
BOOL ReadCastRegion(NSURL * _Nonnull directory, CGRect * _Nonnull rect, NSInteger * _Nonnull turns);
BOOL SaveCastRegion(CGRect rect, NSInteger turns);
NSInteger ReadCastOrientation(NSURL * _Nonnull directory);
void SaveCastOrientation(NSInteger orientation);
