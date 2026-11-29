#import "SZWindowManager.h"
#import "../Core/SZGeometry.h"
#import <ApplicationServices/ApplicationServices.h>
#import <math.h>
#import <unistd.h>
static CFTypeRef attr(AXUIElementRef e,CFStringRef key){CFTypeRef v=NULL;if(AXUIElementCopyAttributeValue(e,key,&v)!=kAXErrorSuccess)return NULL;return v;}
static BOOL flag(AXUIElementRef e,CFStringRef k){CFTypeRef v=attr(e,k);BOOL b=v&&CFEqual(v,kCFBooleanTrue);if(v)CFRelease(v);return b;}
static BOOL writable(AXUIElementRef e,CFStringRef k){Boolean b=false;return AXUIElementIsAttributeSettable(e,k,&b)==kAXErrorSuccess&&b;}
static BOOL frame(AXUIElementRef e,SZRect *r){CFTypeRef p=attr(e,kAXPositionAttribute),s=attr(e,kAXSizeAttribute);CGPoint point;CGSize size;
 BOOL ok=p&&s&&CFGetTypeID(p)==AXValueGetTypeID()&&CFGetTypeID(s)==AXValueGetTypeID()&&AXValueGetValue((AXValueRef)p,kAXValueCGPointType,&point)&&AXValueGetValue((AXValueRef)s,kAXValueCGSizeType,&size);
 if(p)CFRelease(p);if(s)CFRelease(s);if(ok)*r=(SZRect){point.x,point.y,size.width,size.height};return ok&&SZValid(*r);}
static BOOL writeSize(AXUIElementRef e,double w,double h){CGSize s=CGSizeMake(w,h);AXValueRef v=AXValueCreate(kAXValueCGSizeType,&s);if(!v)return NO;AXError err=AXUIElementSetAttributeValue(e,kAXSizeAttribute,v);CFRelease(v);return err==kAXErrorSuccess;}
static BOOL writePosition(AXUIElementRef e,double x,double y){CGPoint p=CGPointMake(x,y);AXValueRef v=AXValueCreate(kAXValueCGPointType,&p);if(!v)return NO;AXError err=AXUIElementSetAttributeValue(e,kAXPositionAttribute,v);CFRelease(v);return err==kAXErrorSuccess;}
static BOOL apply(AXUIElementRef e,SZRect old,SZRect target){
 double w=fmin(old.w,target.w),h=fmin(old.h,target.h);SZRect actual=old;
 if(fabs(w-old.w)>0.5||fabs(h-old.h)>0.5){if(!writeSize(e,w,h)||!frame(e,&actual))return NO;}
 if((fabs(actual.x-target.x)>0.5||fabs(actual.y-target.y)>0.5)&&!writePosition(e,target.x,target.y))return NO;
 if((fabs(actual.w-target.w)>0.5||fabs(actual.h-target.h)>0.5)&&!writeSize(e,target.w,target.h))return NO;
 return YES;
}
// A placement may shift the origin while the application applies its size.
// Re-read and perform one bounded correction instead of rejecting that drop immediately.
static BOOL placeInZone(AXUIElementRef e,SZRect original,SZRect desired,SZRect zone,SZRect *actual){
 BOOL written=apply(e,original,desired);
 if(!frame(e,actual))return NO;
 if(written&&SZContains(zone,*actual,1))return YES;
 // If the app refused the requested size, allow a smaller actual legal size,
 // but never commit a window extending beyond the new zone.
 if(actual->w<=zone.w+1&&actual->h<=zone.h+1){
  SZRect corrected=SZClamp(*actual,zone);
  if(writePosition(e,corrected.x,corrected.y)&&frame(e,actual)&&SZContains(zone,*actual,1))return YES;
 }
 return apply(e,*actual,desired)&&frame(e,actual)&&SZContains(zone,*actual,1);
}
static SZRect convert(NSRect r,CGFloat top){return (SZRect){r.origin.x,top-NSMaxY(r),r.size.width,r.size.height};}
static AXUIElementRef focused(pid_t pid){if(pid<=0||pid==getpid())return NULL;AXUIElementRef app=AXUIElementCreateApplication(pid);AXUIElementSetMessagingTimeout(app,.2);CFTypeRef e=attr(app,kAXFocusedWindowAttribute);CFRelease(app);
 if(e&&CFGetTypeID(e)!=AXUIElementGetTypeID()){CFRelease(e);return NULL;}if(e)AXUIElementSetMessagingTimeout((AXUIElementRef)e,.2);return (AXUIElementRef)e;}
static BOOL ordinary(AXUIElementRef e){CFTypeRef role=attr(e,kAXRoleAttribute),sub=attr(e,kAXSubroleAttribute);BOOL ok=role&&CFEqual(role,kAXWindowRole)&&sub&&CFEqual(sub,kAXStandardWindowSubrole);if(role)CFRelease(role);if(sub)CFRelease(sub);return ok&&!flag(e,CFSTR("AXFullScreen"))&&!flag(e,kAXMinimizedAttribute)&&writable(e,kAXPositionAttribute)&&writable(e,kAXSizeAttribute);}
@interface SZBinding:NSObject
@property(nonatomic,assign) AXUIElementRef element;
@property(nonatomic) pid_t pid;
@property(nonatomic,copy) NSString *zone;
@property(nonatomic) SZRect target,lastFrame,liveOriginal,liveZone,pendingLayoutFrame;
@property(nonatomic) BOOL liveCaptured,liveChanged,liveFailed,liveDeferred,liveAvailable,liveUnsupported,layoutPending;
@property(nonatomic) BOOL available,scheduled,unsupported,pendingInteraction,hasZoomRestore;
@property(nonatomic) SZRect zoomRestore;
@property(nonatomic) NSUInteger deferredChecks,retryCount;
@property(nonatomic) NSUInteger generation;
@end
@implementation SZBinding
- (void)dealloc{if(_element)CFRelease(_element);}
@end
// Own the exact AX element captured at mouse-down; never resolve a different focused window on drop.
@interface SZDragSession:NSObject
@property(nonatomic,assign) AXUIElementRef element;
@property(nonatomic) pid_t pid;
@property(nonatomic) NSUInteger token;
@property(nonatomic) NSPoint origin;
@property(nonatomic) SZRect initial;
@property(nonatomic) BOOL movementConfirmed,titlebarStart;
@property(nonatomic,copy) NSString *sourceDisplay;
@property(nonatomic) BOOL crossConfirmed;
@property(nonatomic,copy) NSString *previewZone;
@end
@implementation SZDragSession
- (void)dealloc{if(_element)CFRelease(_element);}
@end
static BOOL isWindow(AXUIElementRef element){
 CFTypeRef role=attr(element,kAXRoleAttribute);BOOL result=role&&CFEqual(role,kAXWindowRole);if(role)CFRelease(role);return result;
}
static BOOL foreignWindow(AXUIElementRef e){pid_t pid=0;return AXUIElementGetPid(e,&pid)==kAXErrorSuccess&&pid>0&&pid!=getpid()&&isWindow(e);}
static AXUIElementRef windowAtPoint(NSPoint point,pid_t fallbackPID){
 AXUIElementRef system=AXUIElementCreateSystemWide(),hit=NULL;
 AXUIElementSetMessagingTimeout(system,.15);
 AXError err=AXUIElementCopyElementAtPosition(system,(float)point.x,(float)point.y,&hit);CFRelease(system);
 if(err==kAXErrorSuccess&&hit){
  AXUIElementSetMessagingTimeout(hit,.15);
  if(foreignWindow(hit))return hit;
  CFTypeRef window=attr(hit,kAXWindowAttribute);
  if(window&&CFGetTypeID(window)==AXUIElementGetTypeID()&&foreignWindow((AXUIElementRef)window)){CFRelease(hit);return (AXUIElementRef)window;}
  if(window)CFRelease(window);
  // Some custom-titlebar applications expose only a parent chain.
  for(int i=0;i<8;i++){
   CFTypeRef parent=attr(hit,kAXParentAttribute);CFRelease(hit);hit=NULL;
   if(!parent)break;
   if(CFGetTypeID(parent)!=AXUIElementGetTypeID()){CFRelease(parent);break;}
   hit=(AXUIElementRef)parent;AXUIElementSetMessagingTimeout(hit,.15);
   if(foreignWindow(hit))return hit;
  }
  if(hit)CFRelease(hit);
 }else if(hit)CFRelease(hit);
 // Conservative fallback: the previously active window's top strip only.
 AXUIElementRef candidate=focused(fallbackPID);SZRect r;
 if(candidate&&frame(candidate,&r)&&point.x>=r.x&&point.x<r.x+r.w&&point.y>=r.y&&point.y<r.y+fmin(60,r.h))return candidate;
 if(candidate)CFRelease(candidate);return NULL;
}
// Only explicit window/titlebar background hits are eligible. In particular,
// buttons, tabs, editable fields and document content never get intercepted.
static AXUIElementRef titlebarWindowAt(NSPoint point,pid_t pid){
 if(pid<=0||pid==getpid())return NULL;
 AXUIElementRef system=AXUIElementCreateSystemWide(),hit=NULL;
 AXUIElementSetMessagingTimeout(system,.06);
 AXError err=AXUIElementCopyElementAtPosition(system,(float)point.x,(float)point.y,&hit);
 CFRelease(system);
 if(err!=kAXErrorSuccess||!hit){if(hit)CFRelease(hit);return NULL;}
 AXUIElementSetMessagingTimeout(hit,.06);
 pid_t owner=0;
 if(AXUIElementGetPid(hit,&owner)!=kAXErrorSuccess||owner!=pid){CFRelease(hit);return NULL;}
 CFTypeRef role=attr(hit,kAXRoleAttribute);
 BOOL window=role&&CFEqual(role,kAXWindowRole);
 BOOL title=role&&CFEqual(role,CFSTR("AXTitleBar"));
 BOOL toolbar=role&&CFEqual(role,kAXToolbarRole);
 BOOL text=role&&CFEqual(role,kAXStaticTextRole);
 if(role)CFRelease(role);
 if(!window&&!title&&!toolbar&&!text){CFRelease(hit);return NULL;}
 AXUIElementRef candidate=NULL;
 if(window)candidate=(AXUIElementRef)CFRetain(hit);
 else{
  CFTypeRef value=attr(hit,kAXWindowAttribute);
  if(value&&CFGetTypeID(value)==AXUIElementGetTypeID())candidate=(AXUIElementRef)value;
  else if(value)CFRelease(value);
 }
 if(!candidate){CFRelease(hit);return NULL;}
 AXUIElementSetMessagingTimeout(candidate,.06);
 SZRect r;
 BOOL good=frame(candidate,&r)&&SZPointInZone(r,point.x,point.y)
  &&point.x-r.x>=76&&point.y-r.y<=(title?52:toolbar?36:30);
 // Native titles can be exposed as static text. Accept only the exact window
 // title, not arbitrary labels or document text in a unified toolbar.
 if(good&&text){
  CFTypeRef label=attr(hit,kAXValueAttribute);
  if(!label)label=attr(hit,kAXTitleAttribute);
  CFTypeRef name=attr(candidate,kAXTitleAttribute);
  good=label&&name&&CFGetTypeID(label)==CFStringGetTypeID()&&CFGetTypeID(name)==CFStringGetTypeID()&&CFStringGetLength((CFStringRef)name)>0&&CFEqual(label,name);
  if(label)CFRelease(label);if(name)CFRelease(name);
 }
 CFRelease(hit);
 if(!good){CFRelease(candidate);return NULL;}
 return candidate;
}
@interface SZPIDObserver:NSObject
@property(nonatomic,assign) AXObserverRef observer;
@end
@implementation SZPIDObserver
- (void)dealloc{if(_observer){CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(_observer),kCFRunLoopCommonModes);CFRelease(_observer);}}
@end
// CG window metadata (owner PID and bounds only) confirms a retained AX window
// is on the current visible desktop. No screen capture or window title is used.
static NSArray *visibleWindowMetadata(void){
 CFArrayRef list=CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID);
 return list?CFBridgingRelease(list):@[];
}
static BOOL visibleGeometry(NSArray *windows,pid_t pid,SZRect r){
 NSUInteger matches=0;
 for(NSDictionary *info in windows){
  if([info[(__bridge NSString *)kCGWindowOwnerPID] intValue]!=pid||[info[(__bridge NSString *)kCGWindowLayer] intValue]!=0)continue;
  NSDictionary *bounds=info[(__bridge NSString *)kCGWindowBounds];CGRect rect;
  if(!bounds||!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)bounds,&rect))continue;
  if(SZRectNear(r,(SZRect){rect.origin.x,rect.origin.y,rect.size.width,rect.size.height},3))matches++;
 }
 return matches==1;
}
static BOOL readVisibleBinding(SZBinding *b,NSArray *windows,SZRect *r){
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:b.pid];
 if(!app||app.terminated||app.hidden||flag(b.element,CFSTR("AXFullScreen"))||flag(b.element,kAXMinimizedAttribute)||!frame(b.element,r))return NO;
 if(visibleGeometry(windows,b.pid,*r))return YES;
 // If metadata is unavailable, never guess a background window's Space.
 if(!app.active)return NO;
 AXUIElementRef current=focused(b.pid);BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);return same;
}
@interface SZWindowManager ()
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,strong) NSMutableArray<SZBinding *> *bindings;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,SZPIDObserver *> *observers;
@property(nonatomic) BOOL managementPaused,liveActive,automaticReassignment,maximizeNewPlacement,autoSnapEnabled;
@property(nonatomic) NSUInteger liveToken;
@property(nonatomic) NSUInteger zoomEpoch;
@property(nonatomic,strong) SZBinding *zoomBinding;
@property(nonatomic) BOOL zoomFinalProbe;
@property(nonatomic,strong) NSDictionary *pendingLiveRequest;
@property(nonatomic) BOOL liveDrainScheduled;
- (void)drainLiveRequest;
- (void)applyLiveZones:(NSDictionary *)zones primaryTop:(CGFloat)top final:(BOOL)final;
@property(nonatomic,strong) SZDragSession *drag;
@property(nonatomic,copy) NSDictionary<NSString *,NSValue *> *dragZones,*displayFrames;
- (NSString *)displayAt:(NSPoint)point;
- (NSString *)displayForZone:(NSString *)zone;
- (BOOL)crossMove:(SZDragSession *)drag current:(SZRect)current point:(NSPoint)point;
- (void)resolveDropFallbackAt:(NSPoint)point pid:(pid_t)pid start:(NSPoint)start option:(BOOL)option;
@property(nonatomic) CGFloat primaryTop;
@property(nonatomic) NSPoint gestureStart;
@property(nonatomic) pid_t gesturePID;
@property(nonatomic) NSUInteger gestureToken;
@property(nonatomic) BOOL crossReleasePending;
- (void)bindElement:(AXUIElementRef)e pid:(pid_t)pid zone:(NSString *)zone target:(SZRect)target;
- (void)completePendingInteraction;
- (id)findZoneZoomAt:(NSPoint)point pid:(pid_t)pid;
- (NSString *)dropZoneForDrag:(SZDragSession *)drag point:(NSPoint)point option:(BOOL)option;
- (void)event:(AXUIElementRef)element destroyed:(BOOL)destroyed;
- (void)enforce:(SZBinding *)b maximize:(BOOL)max;
- (void)schedule:(SZBinding *)b delay:(NSUInteger)ms;
@end
static void callback(AXObserverRef o,AXUIElementRef e,CFStringRef n,void *context){SZWindowManager *manager=(__bridge SZWindowManager *)context;[manager event:e destroyed:CFEqual(n,kAXUIElementDestroyedNotification)];}
static const CFStringRef *notifications(void){static const CFStringRef values[]={CFSTR("AXMoved"),CFSTR("AXResized"),CFSTR("AXUIElementDestroyed"),CFSTR("AXWindowMiniaturized"),CFSTR("AXWindowDeminiaturized")};return values;}
@implementation SZWindowManager
- (instancetype)init{if((self=[super init])){_queue=dispatch_queue_create("ScreenZone.AX",DISPATCH_QUEUE_SERIAL);_bindings=[NSMutableArray array];_observers=[NSMutableDictionary dictionary];_automaticReassignment=YES;_maximizeNewPlacement=YES;_autoSnapEnabled=YES;}return self;}
- (void)message:(NSString *)s{dispatch_async(dispatch_get_main_queue(),^{if(self.report)self.report(s);});}
- (SZBinding *)binding:(AXUIElementRef)e{for(SZBinding *b in self.bindings)if(CFEqual(b.element,e))return b;return nil;}
- (void)remove:(SZBinding *)b{if(self.zoomBinding==b){self.zoomEpoch++;self.zoomBinding=nil;}b.generation++;SZPIDObserver *o=self.observers[@(b.pid)];if(o)for(int i=0;i<5;i++)AXObserverRemoveNotification(o.observer,b.element,notifications()[i]);[self.bindings removeObjectIdenticalTo:b];BOOL used=NO;for(SZBinding *x in self.bindings)if(x.pid==b.pid)used=YES;if(!used)[self.observers removeObjectForKey:@(b.pid)];}
- (BOOL)observe:(SZBinding *)b{SZPIDObserver *o=self.observers[@(b.pid)];if(!o){AXObserverRef ref=NULL;if(AXObserverCreate(b.pid,callback,&ref)!=kAXErrorSuccess)return NO;o=[SZPIDObserver new];o.observer=ref;self.observers[@(b.pid)]=o;CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(ref),kCFRunLoopCommonModes);}
 BOOL required=YES;for(int i=0;i<5;i++){AXError err=AXObserverAddNotification(o.observer,b.element,notifications()[i],(__bridge void *)self);if(i<3&&err!=kAXErrorSuccess&&err!=kAXErrorNotificationAlreadyRegistered)required=NO;}return required;}
- (BOOL)authorized{if(AXIsProcessTrusted())return YES;for(SZBinding *b in self.bindings.copy)[self remove:b];[self message:@"辅助功能权限不可用，窗口管理已停止"];return NO;}
- (void)schedule:(SZBinding *)b delay:(NSUInteger)ms{
 if(b.scheduled)return;b.scheduled=YES;NSUInteger generation=b.generation;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),self.queue,^{
  if(generation!=b.generation)return;b.scheduled=NO;[self enforce:b maximize:NO];
 });
}
- (void)enforce:(SZBinding *)b maximize:(BOOL)max {
 if(self.managementPaused||self.liveActive||!b.available||b.unsupported||![self authorized]||![self.bindings containsObject:b])return;
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:b.pid];
 if(!app||app.terminated){[self remove:b];return;}
 if(app.hidden||flag(b.element,CFSTR("AXFullScreen"))||flag(b.element,kAXMinimizedAttribute))return;
 // Only manipulate windows that are positively identified as the focused window of the active app.
 if(!app.active)return;AXUIElementRef current=focused(b.pid);BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);if(!same)return;
 // A captured drag must finish its drop decision before the original binding is corrected.
 if(!max&&((self.drag&&CFEqual(self.drag.element,b.element))||(self.crossReleasePending&&b.pid==self.gesturePID))){
  b.pendingInteraction=YES;return;
 }
 // Do not compete with native mouse dragging/resizing. Poll only a pending bound window, for at most 20 seconds.
 if(!max&&CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
  if(!b.pendingInteraction){b.pendingInteraction=YES;b.deferredChecks=0;b.retryCount=0;}
  if(b.deferredChecks<250){b.deferredChecks++;[self schedule:b delay:80];}return;
 }
 b.pendingInteraction=NO;b.deferredChecks=0;
 BOOL zoom=self.zoomBinding==b;
 SZRect old,actual;if(!frame(b.element,&old)){
  if(zoom&&!self.zoomFinalProbe)return;
  if(b.retryCount<2){b.retryCount++;[self schedule:b delay:b.retryCount==1?100:300];return;}
  b.unsupported=YES;[self message:@"无法读取窗口，已暂停该绑定"];return;
 }
 if(!max&&!b.layoutPending&&SZContains(b.target,old,.5)){b.lastFrame=old;b.retryCount=0;return;}
 SZRect target=max?b.target:b.layoutPending?SZClamp(b.pendingLayoutFrame,b.target):zoom?SZClamp(old,b.target):SZConstrainInteraction(b.lastFrame,old,b.target);
 if(!max&&CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){b.pendingInteraction=YES;[self schedule:b delay:80];return;}
 BOOL ok=apply(b.element,old,target)&&frame(b.element,&actual)&&SZContains(b.target,actual,1);
 if(ok){b.lastFrame=actual;b.layoutPending=NO;b.retryCount=0;return;}
 // A native animation may overwrite an AX write. The finite zoom probes own
 // recovery during the animation, avoiding premature suspension or retry storms.
 if(zoom&&!self.zoomFinalProbe)return;
 if(b.retryCount<2){b.retryCount++;[self schedule:b delay:b.retryCount==1?100:300];return;}
 b.unsupported=YES;[self message:@"窗口拒绝约束或最小尺寸过大，已暂停该绑定"];
}
- (void)event:(AXUIElementRef)e destroyed:(BOOL)destroyed{CFRetain(e);dispatch_async(self.queue,^{
 SZBinding *b=[self binding:e];CFRelease(e);if(!b)return;if(destroyed){[self remove:b];return;}
 if(b.unsupported||self.managementPaused||self.liveActive)return;[self schedule:b delay:40];
 });}
- (void)completePendingInteraction{
 if(self.managementPaused)return;
 for(SZBinding *b in self.bindings.copy)if(b.pendingInteraction){b.generation++;b.scheduled=NO;[self schedule:b delay:40];}
}
- (void)finishMouseInteraction{dispatch_async(self.queue,^{[self completePendingInteraction];});}
- (void)cancelZoomVerification{dispatch_async(self.queue,^{self.zoomEpoch++;self.zoomBinding=nil;});}
- (void)verifyNativeZoomPID:(pid_t)pid{
 dispatch_async(self.queue,^{
  self.zoomEpoch++;self.zoomBinding=nil;self.drag=nil;[self completePendingInteraction];
  if(self.managementPaused||self.liveActive||!self.bindings.count||![self authorized])return;
  AXUIElementRef current=focused(pid);if(!current)return;
  SZBinding *b=[self binding:current];CFRelease(current);
  if(!b||!b.available)return;
  // A fresh explicit gesture may recover a temporarily suspended binding.
  b.unsupported=NO;b.retryCount=0;b.generation++;b.scheduled=NO;b.pendingInteraction=NO;
  self.zoomBinding=b;NSUInteger epoch=self.zoomEpoch;
  const NSUInteger delays[]={50,150,320,650,1100};
  for(NSUInteger i=0;i<sizeof(delays)/sizeof(delays[0]);i++){
   BOOL final=i==sizeof(delays)/sizeof(delays[0])-1;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)delays[i]*NSEC_PER_MSEC),self.queue,^{
    if(epoch!=self.zoomEpoch||self.zoomBinding!=b)return;
    if(self.managementPaused||self.liveActive||![self.bindings containsObject:b]){self.zoomEpoch++;self.zoomBinding=nil;return;}
    self.zoomFinalProbe=final;
    [self enforce:b maximize:NO];
    self.zoomFinalProbe=NO;
    if(final&&self.zoomBinding==b){self.zoomBinding=nil;}
   });
  }
 });
}
- (id)findZoneZoomAt:(NSPoint)point pid:(pid_t)pid{
 if(self.managementPaused||self.liveActive||!AXIsProcessTrusted()||!self.bindings.count)return nil;
 // Skip even AX hit testing unless the active app actually has a binding.
 BOOL known=NO;for(SZBinding *b in self.bindings)if(b.pid==pid&&b.available){known=YES;break;}
 if(!known)return nil;
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
 if(!app.active||app.hidden||app.terminated)return nil;
 AXUIElementRef hit=titlebarWindowAt(point,pid);if(!hit)return nil;
 SZBinding *b=[self binding:hit];CFRelease(hit);
 if(!b||!b.available||flag(b.element,CFSTR("AXFullScreen"))||flag(b.element,kAXMinimizedAttribute))return nil;
 AXUIElementRef current=focused(pid);BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);
 return same?b:nil;
}
- (void)prepareZoneZoomAt:(NSPoint)point pid:(pid_t)pid completion:(void(^)(id))completion{
 dispatch_async(self.queue,^{id candidate=[self findZoneZoomAt:point pid:pid];dispatch_async(dispatch_get_main_queue(),^{if(completion)completion(candidate);});});
}
- (id)zoneZoomCandidateAt:(NSPoint)point pid:(pid_t)pid{
 // Fail open if AX is busy. The tap never waits indefinitely and the queued
 // lookup has no side effects if its result arrives too late.
 dispatch_semaphore_t done=dispatch_semaphore_create(0);__block id candidate=nil;
 dispatch_async(self.queue,^{candidate=[self findZoneZoomAt:point pid:pid];dispatch_semaphore_signal(done);});
 if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,35*NSEC_PER_MSEC))!=0)return nil;
 return candidate;
}
- (void)performZoneZoom:(id)candidate{
 dispatch_async(self.queue,^{
  if(self.managementPaused||self.liveActive||![self authorized]||![candidate isKindOfClass:SZBinding.class])return;
  SZBinding *b=candidate;
  if(![self.bindings containsObject:b]||!b.available)return;
  NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:b.pid];
  if(!app.active||app.hidden||app.terminated||flag(b.element,CFSTR("AXFullScreen"))||flag(b.element,kAXMinimizedAttribute))return;
  AXUIElementRef current=focused(b.pid);BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);if(!same)return;
  self.drag=nil;self.zoomEpoch++;self.zoomBinding=nil;
  b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.unsupported=NO;b.retryCount=0;b.layoutPending=NO;
  SZRect actual,result;
  if(!frame(b.element,&actual)){[self message:@"无法读取双击窗口尺寸"];return;}
  BOOL filled=SZRectNear(actual,b.target,2);
  SZRect desired=SZToggleZoneZoom(actual,b.target,b.zoomRestore,b.hasZoomRestore);
  if(!filled){b.zoomRestore=SZClamp(actual,b.target);b.hasZoomRestore=YES;}
  if(SZRectNear(actual,desired,1)|| (apply(b.element,actual,desired)&&frame(b.element,&result)&&SZContains(b.target,result,1))){
   b.lastFrame=SZRectNear(actual,desired,1)?actual:result;
   [self message:filled&&b.hasZoomRestore?@"已在分区内还原窗口":@"已在分区内最大化窗口"];
  }else{
   [self message:@"应用拒绝分区放大，正在重新约束窗口"];
   [self schedule:b delay:80];
  }
  // Verify asynchronously in case an application applies its own delayed resize.
  [self verifyNativeZoomPID:b.pid];
 });
}
- (void)setAutoSnapEnabled:(BOOL)enabled{dispatch_async(self.queue,^{self.autoSnapEnabled=enabled;});}
- (NSString *)displayAt:(NSPoint)point{
 for(NSString *key in [self.displayFrames.allKeys sortedArrayUsingSelector:@selector(compare:)]){
  if(SZPointInZone(convert(self.displayFrames[key].rectValue,self.primaryTop),point.x,point.y))return key;
 }
 return nil;
}
- (NSString *)displayForZone:(NSString *)zone{
 if(!zone)return nil;return [[zone componentsSeparatedByString:@"/"] firstObject];
}
- (BOOL)crossMove:(SZDragSession *)drag current:(SZRect)current point:(NSPoint)point{
 NSString *destination=[self displayAt:point];
 NSValue *sourceFrame=drag.sourceDisplay?self.displayFrames[drag.sourceDisplay]:nil;
 NSValue *destinationFrame=destination?self.displayFrames[destination]:nil;
 if(!sourceFrame||!destinationFrame||[destination isEqual:drag.sourceDisplay])return NO;
 return SZIsCrossDisplayMove(drag.initial,current,convert(sourceFrame.rectValue,self.primaryTop),convert(destinationFrame.rectValue,self.primaryTop),drag.origin.x,drag.origin.y,point.x,point.y);
}
- (void)setAutoReassign:(BOOL)enabled{dispatch_async(self.queue,^{self.automaticReassignment=enabled;});}
- (void)setMaximizeOnPlacement:(BOOL)enabled{dispatch_async(self.queue,^{self.maximizeNewPlacement=enabled;});}
- (void)beginDragAt:(NSPoint)point fallbackPID:(pid_t)pid token:(NSUInteger)token{
 dispatch_async(self.queue,^{
  self.drag=nil;self.crossReleasePending=NO;self.gestureStart=point;self.gesturePID=pid;self.gestureToken=token;
  if(self.managementPaused||self.liveActive||!self.dragZones.count||!AXIsProcessTrusted())return;
  // Snapshot the frontmost regular window under the original click before slower AX traversal.
  // Owner PID/bounds only; overlays and non-window layers are excluded.
  SZRect hitFrame={0};pid_t hitPID=0;
  for(NSDictionary *info in visibleWindowMetadata()){
   pid_t owner=[info[(__bridge NSString *)kCGWindowOwnerPID] intValue];
   if(owner<=0||owner==getpid()||[info[(__bridge NSString *)kCGWindowLayer] intValue]!=0)continue;
   NSDictionary *bounds=info[(__bridge NSString *)kCGWindowBounds];CGRect rect;
   if(!bounds||!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)bounds,&rect))continue;
   SZRect r={rect.origin.x,rect.origin.y,rect.size.width,rect.size.height};
   if(SZPointInZone(r,point.x,point.y)){hitFrame=r;hitPID=owner;break;}
  }
  AXUIElementRef element=windowAtPoint(point,hitPID?:pid);
  if(!element&&hitPID&&point.y-hitFrame.y<=70)element=focused(hitPID);
  if(!element)return;
  pid_t actualPID=0;SZRect initial;
  if(AXUIElementGetPid(element,&actualPID)!=kAXErrorSuccess||actualPID<=0||actualPID==getpid()||!frame(element,&initial)){
   CFRelease(element);return;
  }
  BOOL inside=SZPointInZone(initial,point.x,point.y);
  if(hitPID==actualPID&&fabs(hitFrame.w-initial.w)<=3&&fabs(hitFrame.h-initial.h)<=3&&point.y-hitFrame.y<=70){
   // Prefer the pre-AX geometry for a fast titlebar drag, but only for the same owner/size.
   AXUIElementRef focus=focused(actualPID);BOOL same=focus&&CFEqual(focus,element);if(focus)CFRelease(focus);
   if(same){initial=hitFrame;inside=YES;}
  }
  if(!inside||(hitPID&&hitPID!=actualPID)){CFRelease(element);return;}
  SZDragSession *drag=[SZDragSession new];drag.element=element;drag.pid=actualPID;drag.initial=initial;drag.origin=point;drag.titlebarStart=point.y-initial.y<=fmin(70,initial.h);drag.token=token;drag.sourceDisplay=[self displayAt:point];self.drag=drag;
 });
}
- (NSString *)dropZoneForDrag:(SZDragSession *)drag point:(NSPoint)point option:(BOOL)option{
 if(!drag||self.managementPaused||self.liveActive||!AXIsProcessTrusted())return nil;
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:drag.pid];
 if(!app||app.terminated||app.hidden||!app.active||flag(drag.element,CFSTR("AXFullScreen"))||flag(drag.element,kAXMinimizedAttribute))return nil;
 SZRect current;if(!frame(drag.element,&current))return nil;
 double dx=point.x-drag.origin.x,dy=point.y-drag.origin.y;
 BOOL cross=[self crossMove:drag current:current point:point];drag.crossConfirmed=cross;
 if(!cross&&(fabs(current.w-drag.initial.w)>3||fabs(current.h-drag.initial.h)>3)){drag.movementConfirmed=NO;return nil;}
 if(SZIsWindowMove(drag.initial,current,dx,dy)||(drag.titlebarStart&&SZIsTitlebarMove(drag.initial,current,dx,dy)))drag.movementConfirmed=YES;
 // A move already established during sampling remains valid if the window
 // hits a native edge, provided it really moved and the cursor remains near it.
 SZRect expanded={current.x-24,current.y-24,current.w+48,current.h+48};
 if(!cross&&(!drag.movementConfirmed||hypot(current.x-drag.initial.x,current.y-drag.initial.y)<6||(!drag.titlebarStart&&!SZPointInZone(expanded,point.x,point.y))))return nil;
 SZBinding *binding=[self binding:drag.element];
 if(!self.autoSnapEnabled)return nil;
 if(binding&&!cross&&!option&&!self.automaticReassignment)return nil;
 NSString *destination=[self displayAt:point];
 if(!destination)return nil;
 NSString *best=nil;double bestScore=-1;
 for(NSString *key in [self.dragZones.allKeys sortedArrayUsingSelector:@selector(compare:)]){
  if(destination&&![[self displayForZone:key] isEqual:destination])continue;
  SZRect z=convert(self.dragZones[key].rectValue,self.primaryTop);
  double score=SZConfirmedDropScore(current,z,point.x,point.y,[drag.previewZone isEqual:key]);
  if(score>bestScore){bestScore=score;best=key;}
 }
 if(!best||[binding.zone isEqual:best])return nil;
 // The existing zone is retained for in-zone movement. For a new zone,
 // exact pointer intent is sufficient after actual window motion is verified.
 // Do not demand overlap or a fixed inset: narrow edge zones need to work.
 return best;
}
- (void)sampleDragAt:(NSPoint)point option:(BOOL)option token:(NSUInteger)token completion:(void(^)(NSString *))completion{
 dispatch_async(self.queue,^{
  NSString *zone=nil;SZDragSession *drag=self.drag;
  if(drag&&drag.token==token){zone=[self dropZoneForDrag:drag point:point option:option];drag.previewZone=zone;}
  dispatch_async(dispatch_get_main_queue(),^{if(completion)completion(zone);});
 });
}
- (void)endDragAt:(NSPoint)point option:(BOOL)option token:(NSUInteger)token{
 dispatch_async(self.queue,^{
  SZDragSession *drag=self.drag;
  if(!drag||drag.token!=token){
   if(self.gestureToken==token&&!self.managementPaused&&!self.liveActive&&AXIsProcessTrusted()){
    NSPoint start=self.gestureStart;pid_t pid=self.gesturePID;self.crossReleasePending=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,55*NSEC_PER_MSEC),self.queue,^{
     if(self.gestureToken!=token)return;
     self.crossReleasePending=NO;self.gestureToken=0;
     if(!self.drag&&!CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft))[self resolveDropFallbackAt:point pid:pid start:start option:option];
     [self completePendingInteraction];
    });return;
   }
   [self completePendingInteraction];return;
  }
  // Give native window movement a short settle interval; keep the session
  // alive so original-zone correction cannot race the destination decision.
  NSUInteger settle=drag.titlebarStart?100:55;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)settle*NSEC_PER_MSEC),self.queue,^{
   if(self.drag!=drag||drag.token!=token)return;
   NSString *zone=[self dropZoneForDrag:drag point:point option:option];self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;
   if(!CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
    AXUIElementRef current=focused(drag.pid);BOOL same=current&&CFEqual(current,drag.element);if(current)CFRelease(current);
    SZBinding *binding=[self binding:drag.element];
    NSString *destination=[self displayAt:point];
    BOOL cross=drag.crossConfirmed&&binding&&destination&&![[self displayForZone:binding.zone] isEqual:destination];
    if(same){
     // Moving to a different physical display always releases the old constraint.
     // If there is a target zone we create a fresh binding; if not, the window
     // stays where the user released it. A failed destination binding never
     // restores the old screen's constraint.
     if(!cross&&!zone&&binding&&destination){
      [self resolveDropFallbackAt:point pid:drag.pid start:drag.origin option:option];
     }else if(cross){[self remove:binding];[self message:@"窗口已跨屏，解除原分区绑定"];}
     NSValue *value=zone?self.dragZones[zone]:nil;
     if(value)[self bindElement:drag.element pid:drag.pid zone:zone target:convert(value.rectValue,self.primaryTop)];
    }
   }
   [self completePendingInteraction];
  });
 });
}
- (void)resolveDropFallbackAt:(NSPoint)point pid:(pid_t)pid start:(NSPoint)start option:(BOOL)option{
 if(self.managementPaused||self.liveActive||!AXIsProcessTrusted())return;
 NSString *source=[self displayAt:start],*destination=[self displayAt:point];
 if(!source||!destination)return;
 BOOL cross=![source isEqual:destination];
 if(!cross&&(!self.autoSnapEnabled||(!option&&!self.automaticReassignment)))return;
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
 if(!app.active||app.hidden||app.terminated)return;
 AXUIElementRef current=focused(pid);if(!current)return;
 SZBinding *binding=[self binding:current];
 SZRect actual,initial=binding?binding.lastFrame:(SZRect){0};
 BOOL valid=binding&&[[self displayForZone:binding.zone] isEqual:source]
  &&SZPointInZone(initial,start.x,start.y)&&start.y-initial.y<=70
  &&frame(current,&actual)&&!flag(current,CFSTR("AXFullScreen"))&&!flag(current,kAXMinimizedAttribute);
 if(valid){
  valid=cross?SZIsCrossDisplayMove(initial,actual,convert(self.displayFrames[source].rectValue,self.primaryTop),convert(self.displayFrames[destination].rectValue,self.primaryTop),start.x,start.y,point.x,point.y)
   :SZIsTitlebarMove(initial,actual,point.x-start.x,point.y-start.y);
 }
 if(valid){
  NSString *oldZone=binding.zone;
  if(cross){[self remove:binding];[self message:@"窗口已跨屏，解除原分区绑定"];}
  if(self.autoSnapEnabled){
   NSString *best=nil;double score=-1;
   for(NSString *key in [self.dragZones.allKeys sortedArrayUsingSelector:@selector(compare:)]){
    if(![[self displayForZone:key] isEqual:destination])continue;
    double v=SZConfirmedDropScore(actual,convert(self.dragZones[key].rectValue,self.primaryTop),point.x,point.y,false);
    if(v>score){score=v;best=key;}
   }
   if(best&&![oldZone isEqual:best])[self bindElement:current pid:pid zone:best target:convert(self.dragZones[best].rectValue,self.primaryTop)];
  }
 }
 CFRelease(current);
}
- (void)cancelDrag{dispatch_async(self.queue,^{self.gestureToken=0;self.crossReleasePending=NO;self.drag=nil;[self completePendingInteraction];});}
- (void)bindPID:(pid_t)pid zone:(NSString *)zone frame:(NSRect)r primaryTop:(CGFloat)top{dispatch_async(self.queue,^{
 if(self.managementPaused||![self authorized])return;
 AXUIElementRef e=focused(pid);if(!e){[self message:@"没有可用的前台窗口"];return;}
 [self bindElement:e pid:pid zone:zone target:convert(r,top)];CFRelease(e);
 });}
- (void)bindElement:(AXUIElementRef)e pid:(pid_t)pid zone:(NSString *)zone target:(SZRect)target{
 if(self.managementPaused||self.liveActive||![self authorized])return;
 SZRect original,actual;if(!SZValid(target)||!ordinary(e)||!frame(e,&original)){[self message:@"窗口不可移动或不可调整尺寸"];return;}
 // The placement frame may be smaller than the zone. Keep the zone as the
 // binding's constraint rectangle so future free resizing and reflow still work.
 SZRect desired=SZPlacementForZone(original,target,self.maximizeNewPlacement);
 SZBinding *previous=[self binding:e];SZBinding *b=[SZBinding new];b.element=(AXUIElementRef)CFRetain(e);b.pid=pid;b.zone=zone;b.target=target;b.available=YES;b.lastFrame=original;
 if(previous){SZRect before=previous.target;NSString *oldZone=previous.zone;BOOL oldAvailable=previous.available,oldUnsupported=previous.unsupported;previous.generation++;previous.scheduled=NO;previous.target=target;previous.zone=zone;previous.available=YES;previous.unsupported=NO;previous.layoutPending=NO;previous.hasZoomRestore=NO;previous.pendingInteraction=NO;previous.retryCount=0;previous.deferredChecks=0;
 if(!placeInZone(e,original,desired,target,&actual)){SZRect now;BOOL readable=frame(e,&now);if(readable)apply(e,now,original);previous.target=before;previous.zone=oldZone;previous.available=oldAvailable;previous.unsupported=oldUnsupported;previous.pendingInteraction=YES;[self message:readable&& (now.w>target.w+1||now.h>target.h+1)?[NSString stringWithFormat:@"应用尺寸 %.0f×%.0f 超过目标分区 %.0f×%.0f，换区失败",now.w,now.h,target.w,target.h]:@"换区失败：应用未接受目标位置，保留原绑定"];}else {previous.lastFrame=actual;[self message:@"窗口已换区"];}return;}
 [self.bindings addObject:b];
 if(![self observe:b]){[self remove:b];[self message:@"窗口缺少必要的 AX 通知，未绑定"];return;}
 if(!placeInZone(e,original,desired,target,&actual)){
 SZRect now;BOOL readable=frame(e,&now);if(readable)apply(e,now,original);[self remove:b];[self message:readable&&(now.w>target.w+1||now.h>target.h+1)?[NSString stringWithFormat:@"应用尺寸 %.0f×%.0f 超过目标分区 %.0f×%.0f，未绑定",now.w,now.h,target.w,target.h]:@"应用未接受目标位置，未绑定"];return;}
 b.lastFrame=actual;[self message:@"窗口已绑定"];

}
- (void)forFocused:(pid_t)pid block:(void(^)(SZBinding *))block{dispatch_async(self.queue,^{if(![self authorized])return;AXUIElementRef e=focused(pid);if(!e)return;SZBinding *b=[self binding:e];CFRelease(e);if(b)block(b);else[self message:@"当前窗口尚未绑定"];});}
- (void)maximizePID:(pid_t)pid{[self forFocused:pid block:^(SZBinding *b){b.unsupported=NO;b.retryCount=0;[self enforce:b maximize:YES];}];}
- (void)unbindPID:(pid_t)pid{[self forFocused:pid block:^(SZBinding *b){[self remove:b];[self message:@"已解除绑定"]; }];}
- (void)removeDeletedZonesForDisplay:(NSString *)display keeping:(NSSet<NSString *> *)keep{dispatch_async(self.queue,^{NSString *prefix=[display stringByAppendingString:@"/"];for(SZBinding *b in self.bindings.copy)if([b.zone hasPrefix:prefix]&&![keep containsObject:b.zone])[self remove:b];});}
- (void)permissionChanged{
 dispatch_async(self.queue,^{if(![self authorized]){self.drag=nil;self.liveActive=NO;}});
}
- (void)beginLiveLayout:(NSUInteger)token{
 dispatch_async(self.queue,^{
  self.drag=nil;self.zoomEpoch++;self.zoomBinding=nil;self.liveToken=token;self.liveActive=YES;
  BOOL canWrite=!self.managementPaused&&AXIsProcessTrusted();
  NSArray *windows=canWrite?visibleWindowMetadata():@[];
  for(SZBinding *b in self.bindings.copy){
   b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.liveChanged=NO;b.liveFailed=NO;b.liveDeferred=NO;
   b.liveZone=b.target;b.liveAvailable=b.available;b.liveUnsupported=b.unsupported;
   SZRect actual;
   b.liveCaptured=canWrite&&b.available&&readVisibleBinding(b,windows,&actual);
   if(b.liveCaptured)b.liveOriginal=actual;
  }
 });
}
- (void)updateLiveLayout:(NSUInteger)token zones:(NSDictionary *)zones primaryTop:(CGFloat)top{
 BOOL schedule=NO;
 @synchronized(self){
  self.pendingLiveRequest=@{@"token":@(token),@"zones":[zones copy],@"top":@(top)};
  if(!self.liveDrainScheduled){self.liveDrainScheduled=YES;schedule=YES;}
 }
 if(schedule)dispatch_async(self.queue,^{[self drainLiveRequest];});
}
- (void)drainLiveRequest{
 NSDictionary *request;
 @synchronized(self){request=self.pendingLiveRequest;self.pendingLiveRequest=nil;}
 if(request&&self.liveActive&&[request[@"token"] unsignedIntegerValue]==self.liveToken)
  [self applyLiveZones:request[@"zones"] primaryTop:[request[@"top"] doubleValue] final:NO];
 BOOL more;
 @synchronized(self){more=self.pendingLiveRequest!=nil;if(!more)self.liveDrainScheduled=NO;}
 if(more)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),self.queue,^{[self drainLiveRequest];});
}
- (void)applyLiveZones:(NSDictionary *)zones primaryTop:(CGFloat)top final:(BOOL)final{
 if(self.managementPaused||!AXIsProcessTrusted())return;
 NSArray *windows=visibleWindowMetadata();BOOL failed=NO;
 for(SZBinding *b in self.bindings.copy){
  NSValue *value=zones[b.zone];if(!value||!b.liveAvailable)continue;
  SZRect target=convert(value.rectValue,top);
  if(!b.liveChanged&&!b.liveFailed&&!b.liveDeferred&&SZRectNear(b.liveZone,target,.5)){b.target=target;continue;}
  if(SZRectNear(b.target,target,.5)&&!b.liveDeferred&&(!final||(!b.liveFailed&&b.liveCaptured)))continue;
  b.target=target;b.available=YES;
  if(!b.liveCaptured){if(final){b.pendingLayoutFrame=SZReflowWindow(b.lastFrame,b.liveZone,target);b.layoutPending=SZValid(b.pendingLayoutFrame);if(b.layoutPending)b.unsupported=NO;}continue;}
  if(b.liveFailed&&!final)continue;
  SZRect actual;
  if(!readVisibleBinding(b,windows,&actual)){
   b.liveDeferred=YES;
   if(final){b.pendingLayoutFrame=SZReflowWindow(b.liveOriginal,b.liveZone,target);b.layoutPending=YES;b.liveFailed=NO;}continue;
  }
  b.liveDeferred=NO;SZRect desired=SZReflowWindow(b.liveOriginal,b.liveZone,target);
  if(SZRectNear(actual,desired,1)){b.lastFrame=actual;b.liveFailed=NO;b.layoutPending=NO;b.unsupported=NO;continue;}
  b.liveChanged=YES;
  SZRect result;
  if(apply(b.element,actual,desired)&&frame(b.element,&result)&&SZRectNear(result,desired,2)){
   b.lastFrame=result;b.liveFailed=NO;b.layoutPending=NO;b.unsupported=NO;
  }else{b.liveFailed=YES;failed=YES;}
 }
 if(failed)[self message:@"部分窗口无法跟随分区尺寸，可能受应用最小尺寸限制"];
}
- (void)endLiveLayout:(NSUInteger)token zones:(NSDictionary *)zones primaryTop:(CGFloat)top commit:(BOOL)commit{
 @synchronized(self){if([self.pendingLiveRequest[@"token"] unsignedIntegerValue]==token)self.pendingLiveRequest=nil;}
 dispatch_async(self.queue,^{
  if(!self.liveActive||self.liveToken!=token)return;
  if(commit)[self applyLiveZones:zones primaryTop:top final:YES];
  NSArray *windows=commit?@[]:visibleWindowMetadata();
  for(SZBinding *b in self.bindings.copy){
   if(!commit){
    b.target=b.liveZone;b.available=b.liveAvailable;b.unsupported=b.liveUnsupported;if(b.liveChanged)b.layoutPending=NO;
    if(b.liveCaptured&&b.liveChanged&&AXIsProcessTrusted()&&!self.managementPaused){
     SZRect actual,result;
     if(readVisibleBinding(b,windows,&actual)&&apply(b.element,actual,b.liveOriginal)&&frame(b.element,&result)&&SZRectNear(result,b.liveOriginal,2))b.lastFrame=result;
     else{b.pendingLayoutFrame=b.liveOriginal;b.layoutPending=YES;[self message:@"部分窗口暂不能恢复，重新激活窗口后将尝试恢复"];}
    }
   }else if(b.liveFailed){b.unsupported=YES;b.layoutPending=NO;}
   b.liveCaptured=NO;b.liveChanged=NO;b.liveFailed=NO;b.liveDeferred=NO;b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.retryCount=0;b.deferredChecks=0;
  }
  self.liveActive=NO;
 });
}
- (void)refreshZones:(NSDictionary *)zones screens:(NSDictionary *)screens primaryTop:(CGFloat)top{
 dispatch_async(self.queue,^{
  self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;self.zoomEpoch++;self.zoomBinding=nil;self.dragZones=zones.copy;self.displayFrames=screens.copy;self.primaryTop=top;
  for(SZBinding *b in self.bindings.copy){
   NSValue *v=zones[b.zone];b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.retryCount=0;b.deferredChecks=0;b.available=v!=nil;
   if(!v)continue;
   SZRect target=convert(v.rectValue,top);
   if(!SZRectNear(b.target,target,.5)){
    b.pendingLayoutFrame=SZReflowWindow(b.lastFrame,b.target,target);b.layoutPending=SZValid(b.pendingLayoutFrame);
    b.target=target;b.unsupported=NO;
   }
   [self enforce:b maximize:NO];
  }
 });
}
- (void)setPaused:(BOOL)p{dispatch_async(self.queue,^{self.managementPaused=p;self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;self.zoomEpoch++;self.zoomBinding=nil;for(SZBinding *b in self.bindings.copy){b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.retryCount=0;b.deferredChecks=0;if(!p)[self enforce:b maximize:NO];}});}
- (void)checkPID:(pid_t)pid{dispatch_async(self.queue,^{if(![self authorized])return;for(SZBinding *b in self.bindings.copy)if(b.pid==pid)[self enforce:b maximize:NO];});}
- (void)removePID:(pid_t)pid{dispatch_async(self.queue,^{if(self.drag.pid==pid)self.drag=nil;for(SZBinding *b in self.bindings.copy)if(b.pid==pid)[self remove:b];});}
@end
