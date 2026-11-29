#import "SZLayout.h"
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
NSString *SZDisplayKey(NSScreen *s){
 NSNumber *n=s.deviceDescription[@"NSScreenNumber"];
 CFUUIDRef uuid=CGDisplayCreateUUIDFromDisplayID(n.unsignedIntValue);
 if(!uuid)return [NSString stringWithFormat:@"runtime-%@",n];
 NSString *key=CFBridgingRelease(CFUUIDCreateString(NULL,uuid));CFRelease(uuid);return key;
}
NSDictionary *SZLeaf(void){return @{@"id":NSUUID.UUID.UUIDString,@"kind":@"leaf",@"name":@"Zone"};}
NSDictionary *SZNode(NSString *axis,double ratio,NSDictionary *a,NSDictionary *b){return @{@"id":NSUUID.UUID.UUIDString,@"kind":@"split",@"axis":axis,@"ratio":@(ratio),@"first":a,@"second":b};}
NSDictionary *SZPreset(NSInteger p){
 switch(p){case 1:return SZNode(@"y",.5,SZLeaf(),SZLeaf());
 case 2:return SZNode(@"x",1.0/3,SZLeaf(),SZNode(@"x",.5,SZLeaf(),SZLeaf()));
 case 3:return SZNode(@"x",.5,SZNode(@"y",.5,SZLeaf(),SZLeaf()),SZNode(@"y",.5,SZLeaf(),SZLeaf()));
 case 4:return SZNode(@"x",.6,SZLeaf(),SZNode(@"y",.5,SZLeaf(),SZLeaf()));
 default:return SZNode(@"x",.5,SZLeaf(),SZLeaf());}
}
static BOOL validate(id node,NSUInteger depth,NSMutableSet *ids,NSUInteger *leaves){
 if(depth>12||![node isKindOfClass:NSDictionary.class])return NO;
 NSString *identifier=node[@"id"];if(![identifier isKindOfClass:NSString.class]||!identifier.length||[ids containsObject:identifier])return NO;[ids addObject:identifier];
 if([node[@"kind"] isEqual:@"leaf"]){(*leaves)++;return *leaves<=32;}
 if(![node[@"kind"] isEqual:@"split"]||(![node[@"axis"] isEqual:@"x"]&&![node[@"axis"] isEqual:@"y"])||![node[@"ratio"] isKindOfClass:NSNumber.class])return NO;
 double ratio=[node[@"ratio"] doubleValue];return isfinite(ratio)&&ratio>0&&ratio<1&&validate(node[@"first"],depth+1,ids,leaves)&&validate(node[@"second"],depth+1,ids,leaves);
}
static BOOL validRoot(id root){NSUInteger leaves=0;return validate(root,0,[NSMutableSet set],&leaves);}
static BOOL walk(NSDictionary *n,SZRect r,double scale,NSMutableDictionary *zones){
 if([n[@"kind"] isEqual:@"leaf"]){if(r.w<160||r.h<120)return NO;zones[n[@"id"]]=[NSValue valueWithRect:NSMakeRect(r.x,r.y,r.w,r.h)];return YES;}
 SZRect a,b;return SZSplit(r,[n[@"axis"] isEqual:@"y"],[n[@"ratio"] doubleValue],2,scale,&a,&b)&&walk(n[@"first"],a,scale,zones)&&walk(n[@"second"],b,scale,zones);
}
NSDictionary *SZZones(NSDictionary *root,NSRect f,CGFloat scale){
 if(!validRoot(root))return nil;
 NSMutableDictionary *raw=[NSMutableDictionary dictionary];
 if(!walk(root,(SZRect){f.origin.x,0,f.size.width,f.size.height},scale,raw))return nil;
 NSMutableDictionary *zones=[NSMutableDictionary dictionary];
 [raw enumerateKeysAndObjectsUsingBlock:^(NSString *k,NSValue *v,BOOL *stop){NSRect r=v.rectValue;r.origin.y=NSMaxY(f)-NSMaxY(r);zones[k]=[NSValue valueWithRect:r];}];return zones;
}
static void collectDividers(NSDictionary *node,SZRect r,NSRect screen,double scale,NSMutableArray *result){
 if([node[@"kind"] isEqual:@"leaf"])return;
 BOOL horizontal=[node[@"axis"] isEqual:@"y"];double ratio=[node[@"ratio"] doubleValue];SZRect a,b;
 if(!SZSplit(r,horizontal,ratio,2,scale,&a,&b))return;
 double c=horizontal?(a.y+a.h+b.y)/2:(a.x+a.w+b.x)/2;
 // Center the visible line in the gap; hit area is only eight logical points wide.
 NSRect hit=horizontal?NSMakeRect(r.x,NSMaxY(screen)-c-4,r.w,8):NSMakeRect(c-4,NSMaxY(screen)-r.y-r.h,8,r.h);
 [result addObject:@{@"id":node[@"id"],@"horizontal":@(horizontal),@"ratio":@(ratio),@"length":@(horizontal?r.h:r.w),@"rect":[NSValue valueWithRect:hit]}];
 collectDividers(node[@"first"],a,screen,scale,result);collectDividers(node[@"second"],b,screen,scale,result);
}
NSArray<NSDictionary *> *SZDividers(NSDictionary *root,NSRect frame,CGFloat scale){
 if(!SZZones(root,frame,scale))return @[];
 NSMutableArray *result=[NSMutableArray array];
 collectDividers(root,(SZRect){NSMinX(frame),0,NSWidth(frame),NSHeight(frame)},frame,scale,result);return result;
}
NSDictionary *SZEdit(NSDictionary *root,NSString *leaf,NSString *action,double ratio){
 if([root[@"kind"] isEqual:@"leaf"]){if(![root[@"id"] isEqual:leaf])return root;
 if([action isEqual:@"x"]||[action isEqual:@"y"])return SZNode(action,.5,root,SZLeaf());return root;}
 NSDictionary *a=root[@"first"],*b=root[@"second"];
 if([a[@"id"] isEqual:leaf]||[b[@"id"] isEqual:leaf]){
 if([action isEqual:@"merge"]&&[a[@"kind"] isEqual:@"leaf"]&&[b[@"kind"] isEqual:@"leaf"])return a;
 if([action isEqual:@"ratio"]){NSMutableDictionary *n=[root mutableCopy];n[@"ratio"]=@(ratio);return n;}
 }
 NSDictionary *newA=SZEdit(a,leaf,action,ratio),*newB=SZEdit(b,leaf,action,ratio);
 if(newA==a&&newB==b)return root;NSMutableDictionary *n=[root mutableCopy];n[@"first"]=newA;n[@"second"]=newB;return n;
}
@interface SZLayoutStore ()
@property(nonatomic,strong) NSMutableDictionary *roots;
@property(nonatomic,strong) NSURL *url;
@property(nonatomic,readwrite,copy) NSString *warning;
@end
@implementation SZLayoutStore
- (instancetype)init{if((self=[super init])){
 _roots=[NSMutableDictionary dictionary];_warning=@"";
 NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
 _url=[[base URLByAppendingPathComponent:@"ScreenZone" isDirectory:YES] URLByAppendingPathComponent:@"layouts.json"];
 NSData *data=[NSData dataWithContentsOfURL:_url];
 if(data){id obj=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];BOOL good=[obj isKindOfClass:NSDictionary.class]&&[obj[@"schemaVersion"] isEqual:@1]&&[obj[@"roots"] isKindOfClass:NSDictionary.class];
 if(good){for(id key in obj[@"roots"]){if(!validRoot(obj[@"roots"][key])){good=NO;break;}}}
 if(good)_roots=[obj[@"roots"] mutableCopy];else _warning=@"布局文件损坏，原文件已保留；请备份后手动移除再保存。";}
 }return self;}
- (NSDictionary *)rootForKey:(NSString *)key{return self.roots[key];}
- (BOOL)saveRoot:(NSDictionary *)root key:(NSString *)key error:(NSError **)error{
 if(self.warning.length||(root&&!validRoot(root))){if(error)*error=[NSError errorWithDomain:@"ScreenZone.Layout" code:1 userInfo:@{NSLocalizedDescriptionKey:self.warning.length?self.warning:@"无效布局"}];return NO;}
 NSMutableDictionary *draft=[self.roots mutableCopy];if(root)draft[key]=root;else[draft removeObjectForKey:key];
 if(![NSFileManager.defaultManager createDirectoryAtURL:self.url.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error])return NO;
 NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"schemaVersion":@1,@"roots":draft} options:NSJSONWritingPrettyPrinted error:error];
 if(!data||![data writeToURL:self.url options:NSDataWritingAtomic error:error])return NO;
 self.roots=draft;return YES;
}
@end
