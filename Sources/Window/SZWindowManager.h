#import <AppKit/AppKit.h>
@interface SZWindowManager : NSObject
@property(nonatomic,copy) void(^report)(NSString *);
- (void)bindPID:(pid_t)pid zone:(NSString *)zone frame:(NSRect)frame primaryTop:(CGFloat)top;
- (void)maximizePID:(pid_t)pid;
- (void)unbindPID:(pid_t)pid;
- (void)removeDeletedZonesForDisplay:(NSString *)display keeping:(NSSet<NSString *> *)keep;
- (void)refreshZones:(NSDictionary<NSString *,NSValue *> *)zones primaryTop:(CGFloat)top;
- (void)setPaused:(BOOL)paused;
- (void)checkPID:(pid_t)pid;
- (void)finishMouseInteraction;
- (void)removePID:(pid_t)pid;
@end
