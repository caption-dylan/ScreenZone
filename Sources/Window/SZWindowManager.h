#import <AppKit/AppKit.h>
@interface SZWindowManager : NSObject
@property(nonatomic,copy) void(^report)(NSString *);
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
- (void)verifyNativeZoomPID:(pid_t)pid;
- (void)cancelZoomVerification;
// Opaque, identity-checked candidate; AX work runs on the manager queue.
- (void)prepareZoneZoomAt:(NSPoint)point pid:(pid_t)pid completion:(void(^)(id candidate))completion;
- (id)zoneZoomCandidateAt:(NSPoint)point pid:(pid_t)pid;
- (void)performZoneZoom:(id)candidate;
// Points use global AX/Quartz coordinates (primary display top-left).
- (void)beginDragAt:(NSPoint)point fallbackPID:(pid_t)pid token:(NSUInteger)token;
- (void)sampleDragAt:(NSPoint)point option:(BOOL)option token:(NSUInteger)token completion:(void(^)(NSString *zone))completion;
- (void)endDragAt:(NSPoint)point option:(BOOL)option token:(NSUInteger)token;
- (void)cancelDrag;
- (void)setAutoReassign:(BOOL)enabled;
- (void)setAutoSnapEnabled:(BOOL)enabled;
- (void)setMaximizeOnPlacement:(BOOL)enabled;
- (void)removePID:(pid_t)pid;
@end
