#import <AppKit/AppKit.h>
@interface SZOverlay : NSObject
// phase: 0 mouse down, 1 drag, 2 mouse up. All coordinates are global AppKit points.
@property(nonatomic,copy) BOOL(^dividerGesture)(NSString *display,NSString *divider,NSInteger phase,NSPoint point);
- (void)showDividersForScreen:(NSScreen *)screen root:(NSDictionary *)root key:(NSString *)key interactive:(BOOL)interactive;
- (void)configureMaximizeTargets:(NSDictionary<NSString *,NSValue *> *)zones visible:(BOOL)visible;
- (void)setMaximizeTargetsVisible:(BOOL)visible;
- (void)hideMaximizeTargets;
// Hit testing uses the same panel frame even when temporarily ordered out.
- (NSString *)maximizeZoneAtScreenPoint:(NSPoint)point;
// Pointer feedback is independent of asynchronous AX preview eligibility.
- (void)highlightCorner:(NSString *)zone;
- (void)showPreview:(NSRect)rect maximize:(BOOL)maximize;
- (void)hidePreview;
- (void)clear;
@end
