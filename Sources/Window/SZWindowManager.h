#import <AppKit/AppKit.h>
// Lightweight, process-lifetime counters; snapshot only on user request.
FOUNDATION_EXPORT void SZRecordMouseCallback(NSTimeInterval elapsed);
FOUNDATION_EXPORT NSString *SZPerformanceSummary(void);
@interface SZWindowManager : NSObject
@property(nonatomic,copy) void(^report)(NSString *);
@property(nonatomic,copy) void(^fixedRegionReport)(NSString *);
- (void)bindPID:(pid_t)pid zone:(NSString *)zone frame:(NSRect)frame primaryTop:(CGFloat)top;
- (void)maximizePID:(pid_t)pid;
- (void)unbindPID:(pid_t)pid;
- (void)removeDeletedZonesForDisplay:(NSString *)display keeping:(NSSet<NSString *> *)keep;
- (void)refreshZones:(NSDictionary<NSString *,NSValue *> *)zones screens:(NSDictionary<NSString *,NSValue *> *)screens primaryTop:(CGFloat)top;
- (void)setPaused:(BOOL)paused;
- (void)permissionChanged;
// Explicit divider editing is the only case where visible background windows are reflowed.
- (void)beginLiveLayout:(NSUInteger)token;
- (void)updateLiveLayout:(NSUInteger)token zones:(NSDictionary<NSString *,NSValue *> *)zones primaryTop:(CGFloat)top;
- (void)endLiveLayout:(NSUInteger)token zones:(NSDictionary<NSString *,NSValue *> *)zones primaryTop:(CGFloat)top commit:(BOOL)commit;
- (void)checkPID:(pid_t)pid;
- (void)finishMouseInteraction;
// Native title-bar Zoom may animate after the final AX notification.
- (void)verifyNativeZoomToken:(NSUInteger)token;
- (void)cancelZoomVerification;
// Points use global AX/Quartz coordinates (primary display top-left).
- (void)beginDragAt:(NSPoint)point fallbackPID:(pid_t)pid token:(NSUInteger)token;
- (void)sampleDragAt:(NSPoint)point cornerZone:(NSString *)cornerZone option:(BOOL)option token:(NSUInteger)token completion:(void(^)(NSString *zone,BOOL moving))completion;
- (void)endDragAt:(NSPoint)point cornerZone:(NSString *)cornerZone option:(BOOL)option token:(NSUInteger)token;
- (void)cancelDrag;
- (void)setAutoReassign:(BOOL)enabled;
- (void)setAutoSnapEnabled:(BOOL)enabled;
- (void)setMaximizeOnPlacement:(BOOL)enabled;
- (void)removePID:(pid_t)pid;
@end
