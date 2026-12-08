#import <AppKit/AppKit.h>
@interface SZOverlay : NSObject
// phase: 0 mouse down, 1 drag, 2 mouse up. All coordinates are global AppKit points.
@property(nonatomic,copy) BOOL(^dividerGesture)(NSString *display,NSString *divider,NSInteger phase,NSPoint point);
- (void)showDividersForScreen:(NSScreen *)screen root:(NSDictionary *)root key:(NSString *)key interactive:(BOOL)interactive;
- (void)showMaximizeTargets:(NSDictionary<NSString *,NSValue *> *)zones;
- (void)hideMaximizeTargets;
// The actual visible panel frame is the sole source of corner hit testing.
- (NSString *)maximizeZoneAtScreenPoint:(NSPoint)point;
- (void)showPreview:(NSRect)rect maximize:(BOOL)maximize cornerZone:(NSString *)cornerZone;
- (void)hidePreview;
- (void)clear;
@end
