#import <AppKit/AppKit.h>
@interface SZOverlay : NSObject
- (void)showScreen:(NSScreen *)screen zones:(NSDictionary<NSString *,NSValue *> *)zones;
- (void)showPreview:(NSRect)rect;
- (void)hidePreview;
- (void)clear;
@end
