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
// The same traversal validates leaf sizes, emits AppKit rectangles and/or
// collects hit strips. During a ratio search only geometry is needed.
static BOOL walk(NSDictionary *n,SZRect r,double top,double scale,NSMutableDictionary *zones,NSMutableArray *dividers){
 if([n[@"kind"] isEqual:@"leaf"]){
  if(!SZValid(r)||r.w<160||r.h<120)return NO;
  if(zones)zones[n[@"id"]]=[NSValue valueWithRect:NSMakeRect(r.x,top-(r.y+r.h),r.w,r.h)];
  return YES;
 }
 BOOL horizontal=[n[@"axis"] isEqual:@"y"];double ratio=[n[@"ratio"] doubleValue];SZRect a,b;
 if(!SZSplit(r,horizontal,ratio,2,scale,&a,&b))return NO;
 if(dividers){
  double c=horizontal?(a.y+a.h+b.y)/2:(a.x+a.w+b.x)/2;
  NSRect hit=horizontal?NSMakeRect(r.x,top-c-4,r.w,8):NSMakeRect(c-4,top-r.y-r.h,8,r.h);
  [dividers addObject:@{@"id":n[@"id"],@"horizontal":@(horizontal),@"ratio":@(ratio),@"length":@(horizontal?r.h:r.w),@"rect":[NSValue valueWithRect:hit]}];
 }
 return walk(n[@"first"],a,top,scale,zones,dividers)&&walk(n[@"second"],b,top,scale,zones,dividers);
}
static SZRect layoutRect(NSRect f){return (SZRect){NSMinX(f),0,NSWidth(f),NSHeight(f)};}
NSDictionary *SZZones(NSDictionary *root,NSRect f,CGFloat scale){
 if(!validRoot(root))return nil;
 NSMutableDictionary *zones=[NSMutableDictionary dictionary];
 return walk(root,layoutRect(f),NSMaxY(f),scale,zones,nil)?zones:nil;
}
NSArray<NSDictionary *> *SZDividers(NSDictionary *root,NSRect frame,CGFloat scale){
 if(!validRoot(root))return @[];
 NSMutableArray *result=[NSMutableArray array];
 return walk(root,layoutRect(frame),NSMaxY(frame),scale,nil,result)?result:@[];
}
// Copy only the path to the edited divider. The search mutates this new
// divider only, leaving the previous draft and all sibling subtrees intact.
static NSDictionary *copyPath(NSDictionary *node,NSString *identifier,NSMutableDictionary **divider){
 if([node[@"kind"] isEqual:@"leaf"])return node;
 if([node[@"id"] isEqual:identifier]){
  NSMutableDictionary *copy=[node mutableCopy];*divider=copy;return copy;
 }
 NSDictionary *first=copyPath(node[@"first"],identifier,divider);
 NSDictionary *second=*divider?node[@"second"]:copyPath(node[@"second"],identifier,divider);
 if(!*divider)return node;
 NSMutableDictionary *copy=[node mutableCopy];copy[@"first"]=first;copy[@"second"]=second;return copy;
}
NSDictionary *SZMoveDivider(NSDictionary *root,NSString *identifier,double initial,double wanted,NSRect frame,CGFloat scale){
 if(!isfinite(wanted)||!isfinite(initial)||!validRoot(root))return root;
 wanted=fmax(.001,fmin(.999,wanted));
 NSMutableDictionary *divider=nil;
 NSDictionary *draft=copyPath(root,identifier,&divider);
 if(!divider||[divider[@"ratio"] doubleValue]==wanted)return root;
 SZRect rect=layoutRect(frame);
 divider[@"ratio"]=@(wanted);
 if(!walk(draft,rect,0,scale,nil,nil)){
  double good=initial,bad=wanted;
  for(int i=0;i<18;i++){
   double mid=(good+bad)/2;divider[@"ratio"]=@(mid);
   if(walk(draft,rect,0,scale,nil,nil))good=mid;else bad=mid;
  }
  divider[@"ratio"]=@(good);
  if(!walk(draft,rect,0,scale,nil,nil))return root;
 }
 return [draft isEqual:root]?root:draft;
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
