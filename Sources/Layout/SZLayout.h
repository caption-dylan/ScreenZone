#import <AppKit/AppKit.h>
#import "../Core/SZGeometry.h"
NS_ASSUME_NONNULL_BEGIN
NSString *SZDisplayKey(NSScreen *screen);
NSDictionary *SZLeaf(void);
NSDictionary *SZNode(NSString *axis,double ratio,NSDictionary *a,NSDictionary *b);
NSDictionary *SZPreset(NSInteger preset);
NSDictionary<NSString *,NSValue *> * _Nullable SZZones(NSDictionary *root,NSRect frame,CGFloat scale);
NSDictionary * _Nullable SZEdit(NSDictionary *root,NSString *leaf,NSString *action,double ratio);
@interface SZLayoutStore : NSObject
@property(nonatomic,readonly) NSString *warning;
- (nullable NSDictionary *)rootForKey:(NSString *)key;
- (BOOL)saveRoot:(nullable NSDictionary *)root key:(NSString *)key error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
