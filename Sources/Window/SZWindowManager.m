#import "SZWindowManager.h"
#import "../Core/SZGeometry.h"
#import <ApplicationServices/ApplicationServices.h>
#import <math.h>
#import <unistd.h>
#import <stdatomic.h>

// Process-lifetime counters, no per-event logging or disk I/O.
static const NSTimeInterval geometryQuietTime=.085;
static const NSTimeInterval liveInterval=.050;
static atomic_ullong settledChecks,livePasses,mergedLayouts,recipientCaptures;
static atomic_ullong axBatches,axFallbacks,axReads,axWrites,axFailures,axChecks,metadataScans,metadataSamples,moveProofs,releaseResolutions,skippedSnapshots,deferredConstraints,coalescedEvents,mouseCallbacks,mouseOver1ms;
void SZRecordMouseCallback(NSTimeInterval elapsed){
 atomic_fetch_add_explicit(&mouseCallbacks,1,memory_order_relaxed);
 if(elapsed>=.001)atomic_fetch_add_explicit(&mouseOver1ms,1,memory_order_relaxed);
}
#define SZCount(x) atomic_fetch_add_explicit(&(x),1,memory_order_relaxed)
#define SZStat(x) atomic_load_explicit(&(x),memory_order_relaxed)
NSString *SZPerformanceSummary(void){
 return [NSString stringWithFormat:@"ScreenZone performance (since launch)\n"
  @"Mouse callbacks: %llu (>=1ms: %llu)\n"
  @"Window list scans: %llu; window-ID samples: %llu\n"
  @"Expired captures: %llu; confirmed moves: %llu\n"
  @"Release identity checks: %llu\n"
  @"AX attribute reads: %llu; writable checks: %llu; writes: %llu; failures: %llu\n"
  @"AX batch calls: %llu; single-read fallbacks: %llu\n"
  @"Deferred constraints: %llu; coalesced observer events: %llu\n"
  @"Direct window captures: %llu; settled checks: %llu; live passes: %llu; merged layouts: %llu",
  SZStat(mouseCallbacks),SZStat(mouseOver1ms),SZStat(metadataScans),SZStat(metadataSamples),
  SZStat(skippedSnapshots),SZStat(moveProofs),SZStat(releaseResolutions),
  SZStat(axReads),SZStat(axChecks),SZStat(axWrites),SZStat(axFailures),SZStat(axBatches),SZStat(axFallbacks),
  SZStat(deferredConstraints),SZStat(coalescedEvents),SZStat(recipientCaptures),SZStat(settledChecks),SZStat(livePasses),SZStat(mergedLayouts)];
}
static CFTypeRef attr(AXUIElementRef e,CFStringRef key){CFTypeRef v=NULL;SZCount(axReads);if(AXUIElementCopyAttributeValue(e,key,&v)!=kAXErrorSuccess){SZCount(axFailures);return NULL;}return v;}
static BOOL writable(AXUIElementRef e,CFStringRef k){Boolean b=false;SZCount(axChecks);AXError err=AXUIElementIsAttributeSettable(e,k,&b);if(err!=kAXErrorSuccess)SZCount(axFailures);return err==kAXErrorSuccess&&b;}
typedef NS_ENUM(NSUInteger,SZWindowRead){SZReadFrame,SZReadState,SZReadOrdinary};
typedef NS_ENUM(NSUInteger,SZWindowStatus){SZReadFailed,SZReadSuspended,SZReadOK};

// Keep the attributes in one message to the target application's main thread.
// Unsupported optional state flags are common. Transport errors are not flags.
static NSArray *windowValues(AXUIElementRef e,SZWindowRead kind){
 static NSArray *keys[3];
 static dispatch_once_t once;
 dispatch_once(&once,^{
  keys[SZReadFrame]=@[(__bridge NSString *)kAXPositionAttribute,(__bridge NSString *)kAXSizeAttribute];
  keys[SZReadState]=[keys[SZReadFrame] arrayByAddingObjectsFromArray:@[@"AXFullScreen",(__bridge NSString *)kAXMinimizedAttribute]];
  keys[SZReadOrdinary]=[keys[SZReadState] arrayByAddingObjectsFromArray:@[(__bridge NSString *)kAXRoleAttribute,(__bridge NSString *)kAXSubroleAttribute]];
 });
 NSArray *attributes=keys[kind];
 CFArrayRef values=NULL;
 SZCount(axBatches);
 AXError error=AXUIElementCopyMultipleAttributeValues(e,(__bridge CFArrayRef)attributes,0,&values);
 NSArray *result=CFBridgingRelease(values);
 if(error==kAXErrorNotImplemented||error==kAXErrorAttributeUnsupported){
  // Older accessibility providers can implement single reads only.
  SZCount(axFallbacks);
  NSMutableArray *singles=[NSMutableArray arrayWithCapacity:attributes.count];
  for(NSString *key in attributes){
   CFTypeRef value=NULL;SZCount(axReads);
   AXError single=AXUIElementCopyAttributeValue(e,(__bridge CFStringRef)key,&value);
   id object=CFBridgingRelease(value);
   if(single!=kAXErrorSuccess&&single!=kAXErrorAttributeUnsupported&&single!=kAXErrorNoValue)return nil;
   [singles addObject:object?:NSNull.null];
  }
  return singles;
 }
 atomic_fetch_add_explicit(&axReads,attributes.count,memory_order_relaxed);
 return error==kAXErrorSuccess&&result.count==attributes.count?result:nil;
}
static BOOL inactiveFlag(id value){
 CFTypeRef v=(__bridge CFTypeRef)value;
 if(v==kCFNull||v==kCFBooleanFalse)return YES;
 AXError error;
 return CFGetTypeID(v)==AXValueGetTypeID()&&AXValueGetValue((AXValueRef)v,kAXValueAXErrorType,&error)&&
        (error==kAXErrorAttributeUnsupported||error==kAXErrorNoValue);
}
static SZWindowStatus readWindow(AXUIElementRef e,SZWindowRead kind,SZRect *r){
 NSArray *values=windowValues(e,kind);
 if(!values){SZCount(axFailures);return SZReadFailed;}
 if(kind!=SZReadFrame&&(!inactiveFlag(values[2])||!inactiveFlag(values[3])))return SZReadSuspended;
 if(kind==SZReadOrdinary&&(![values[4] isEqual:(__bridge NSString *)kAXWindowRole]||
                            ![values[5] isEqual:(__bridge NSString *)kAXStandardWindowSubrole]))return SZReadSuspended;
 CFTypeRef p=(__bridge CFTypeRef)values[0],s=(__bridge CFTypeRef)values[1];
 CGPoint point;CGSize size;
 if(CFGetTypeID(p)!=AXValueGetTypeID()||CFGetTypeID(s)!=AXValueGetTypeID()||
    !AXValueGetValue((AXValueRef)p,kAXValueCGPointType,&point)||!AXValueGetValue((AXValueRef)s,kAXValueCGSizeType,&size)){
  SZCount(axFailures);return SZReadFailed;
 }
 *r=(SZRect){point.x,point.y,size.width,size.height};
 return SZValid(*r)?SZReadOK:SZReadFailed;
}
static BOOL frame(AXUIElementRef e,SZRect *r){return readWindow(e,SZReadFrame,r)==SZReadOK;}
static BOOL movable(AXUIElementRef e){return writable(e,kAXPositionAttribute)&&writable(e,kAXSizeAttribute);}
static BOOL writeSize(AXUIElementRef e,double w,double h){CGSize s=CGSizeMake(w,h);AXValueRef v=AXValueCreate(kAXValueCGSizeType,&s);if(!v)return NO;SZCount(axWrites);AXError err=AXUIElementSetAttributeValue(e,kAXSizeAttribute,v);CFRelease(v);if(err!=kAXErrorSuccess)SZCount(axFailures);return err==kAXErrorSuccess;}
static BOOL writePosition(AXUIElementRef e,double x,double y){CGPoint p=CGPointMake(x,y);AXValueRef v=AXValueCreate(kAXValueCGPointType,&p);if(!v)return NO;SZCount(axWrites);AXError err=AXUIElementSetAttributeValue(e,kAXPositionAttribute,v);CFRelease(v);if(err!=kAXErrorSuccess)SZCount(axFailures);return err==kAXErrorSuccess;}
// Shrink first so a move never requires an oversized intermediate frame.
// If shrinking was the final write its read-back already verifies the result.
static BOOL apply(AXUIElementRef e,SZRect old,SZRect target,SZRect *result){
 double w=fmin(old.w,target.w),h=fmin(old.h,target.h);
 SZRect actual=old;
 BOOL shrank=fabs(w-old.w)>.5||fabs(h-old.h)>.5;
 if(shrank&&(!writeSize(e,w,h)||!frame(e,&actual)))return NO;
 BOOL move=fabs(actual.x-target.x)>.5||fabs(actual.y-target.y)>.5;
 if(move&&!writePosition(e,target.x,target.y))return NO;
 BOOL resize=fabs(actual.w-target.w)>.5||fabs(actual.h-target.h)>.5;
 if(resize&&!writeSize(e,target.w,target.h))return NO;
 if(!result)return YES;
 if(shrank&&!move&&!resize){*result=actual;return YES;}
 return frame(e,result);
}
// A placement may shift the origin while the application applies its size.
// Re-read and perform one bounded correction instead of rejecting that drop immediately.
static BOOL placeInZone(AXUIElementRef e,SZRect original,SZRect desired,SZRect zone,BOOL maximize,SZRect *actual){
 BOOL written=apply(e,original,desired,actual);
 if(!written&&!frame(e,actual))return NO;
 if(written&&SZContains(zone,*actual,1)&&(!maximize||SZRectNear(*actual,desired,1)))return YES;
 if(maximize){
  // Containment alone is not proof of maximization.
  if(!apply(e,*actual,desired,actual)&&!frame(e,actual))return NO;
  if(SZContains(zone,*actual,1)&&SZRectNear(*actual,desired,1))return YES;
 }
 // If the app refused the requested size, allow a smaller actual legal size,
 // but never commit a window extending beyond the new zone.
 if(actual->w<=zone.w+1&&actual->h<=zone.h+1){
  SZRect corrected=SZClamp(*actual,zone);
  if(SZContains(zone,*actual,1))return YES;
  if(writePosition(e,corrected.x,corrected.y)&&frame(e,actual)&&SZContains(zone,*actual,1))return YES;
 }
 return apply(e,*actual,desired,actual)&&SZContains(zone,*actual,1);
}
static SZRect convert(NSRect r,CGFloat top){return (SZRect){r.origin.x,top-NSMaxY(r),r.size.width,r.size.height};}
static AXUIElementRef focused(pid_t pid){if(pid<=0||pid==getpid())return NULL;AXUIElementRef app=AXUIElementCreateApplication(pid);AXUIElementSetMessagingTimeout(app,.2);CFTypeRef e=attr(app,kAXFocusedWindowAttribute);CFRelease(app);
 if(e&&CFGetTypeID(e)!=AXUIElementGetTypeID()){CFRelease(e);return NULL;}if(e)AXUIElementSetMessagingTimeout((AXUIElementRef)e,.2);return (AXUIElementRef)e;}
@interface SZBinding:NSObject
// ARC owns the binding's independent reference after the release session ends.
@property(nonatomic,strong) id retainedElement;
@property(nonatomic,readonly) AXUIElementRef element;
@property(nonatomic) pid_t pid;
@property(nonatomic,copy) NSString *zone;
@property(nonatomic) SZRect target,lastFrame,liveOriginal,liveZone,pendingLayoutFrame;
@property(nonatomic) BOOL liveCaptured,liveChanged,liveFailed,liveDeferred,liveAvailable,liveUnsupported,layoutPending;
@property(nonatomic) BOOL available,scheduled,unsupported,pendingInteraction;
@property(nonatomic) NSUInteger deferredChecks,retryCount;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSTimeInterval lastGeometryChange;
@end
@implementation SZBinding
- (AXUIElementRef)element{return (__bridge AXUIElementRef)_retainedElement;}
@end
// Own the WindowServer identity captured before movement. Resolve AX only at a verified release.
@interface SZDragSession:NSObject
@property(nonatomic,strong) SZBinding *verifiedBinding;
@property(nonatomic) pid_t pid;
@property(nonatomic) NSUInteger token;
@property(nonatomic) CGWindowID windowID;
@property(nonatomic,strong) SZBinding *bindingHint;
@property(nonatomic) NSPoint origin;
@property(nonatomic) SZRect initial,verifiedFrame;
@property(nonatomic) BOOL movementConfirmed,titlebarStart;
@property(nonatomic,copy) NSString *sourceDisplay;
@property(nonatomic) BOOL crossConfirmed;
@property(nonatomic,copy) NSString *previewZone;
@end
@implementation SZDragSession
@end
@interface SZPIDObserver:NSObject
@property(nonatomic,assign) AXObserverRef observer;
@end
@implementation SZPIDObserver
- (void)dealloc{if(_observer){CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(_observer),kCFRunLoopCommonModes);CFRelease(_observer);}}
@end
// CG window metadata (owner PID and bounds only) confirms a retained AX window
// is on the current visible desktop. No screen capture or window title is used.
static NSArray *visibleWindowMetadata(void){
 SZCount(metadataScans);
 CFArrayRef list=CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID);
 return list?CFBridgingRelease(list):@[];
}
// Only the original window ID is sampled during a gesture; no AX traversal.
static BOOL metadataFrame(NSDictionary *info,pid_t pid,CGWindowID wid,SZRect *out){
 if([info[(__bridge NSString *)kCGWindowOwnerPID] intValue]!=pid||
    [info[(__bridge NSString *)kCGWindowNumber] unsignedIntValue]!=wid||
    [info[(__bridge NSString *)kCGWindowLayer] intValue]!=0)return NO;
 NSDictionary *bounds=info[(__bridge NSString *)kCGWindowBounds];CGRect rect;
 if(!bounds||!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)bounds,&rect))return NO;
 *out=(SZRect){rect.origin.x,rect.origin.y,rect.size.width,rect.size.height};
 return SZValid(*out);
}
static NSArray *metadataForID(CGWindowID wid){
 SZCount(metadataSamples);
 CFArrayRef list=CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow,wid);
 return list?CFBridgingRelease(list):@[];
}
static BOOL windowIDFrame(CGWindowID wid,pid_t pid,SZRect *out){
 if(wid==kCGNullWindowID||pid<=0)return NO;
 for(NSDictionary *info in metadataForID(wid))if([info[(__bridge NSString *)kCGWindowIsOnscreen] boolValue]&&metadataFrame(info,pid,wid,out))return YES;
 return NO;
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
 if(!app||app.terminated||app.hidden||readWindow(b.element,SZReadState,r)!=SZReadOK)return NO;
 if(visibleGeometry(windows,b.pid,*r))return YES;
 // If metadata is unavailable, never guess a background window's Space.
 if(!app.active)return NO;
 AXUIElementRef current=focused(b.pid);BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);return same;
}
@interface SZWindowManager ()
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,assign) CFMutableSetRef pendingObserverEvents;
@property(nonatomic,strong) NSMutableArray<SZBinding *> *bindings;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,SZPIDObserver *> *observers;
@property(nonatomic) BOOL managementPaused,liveActive,automaticReassignment,maximizeNewPlacement,autoSnapEnabled;
@property(nonatomic) NSUInteger liveToken;
@property(nonatomic) NSUInteger zoomEpoch;
@property(nonatomic,strong) SZBinding *zoomBinding;
@property(nonatomic,strong) NSDictionary *pendingLiveRequest;
@property(nonatomic) BOOL liveDrainScheduled;
@property(nonatomic) NSTimeInterval nextLivePass;
- (void)drainLiveRequest;
- (void)applyLiveZones:(NSDictionary *)zones primaryTop:(CGFloat)top final:(BOOL)final;
@property(nonatomic,strong) SZDragSession *drag;
@property(nonatomic,copy) NSDictionary<NSString *,NSValue *> *dragZones,*displayFrames;
- (NSString *)displayAt:(NSPoint)point;
- (NSString *)displayForZone:(NSString *)zone;
- (BOOL)crossMove:(SZDragSession *)drag current:(SZRect)current point:(NSPoint)point;
- (AXUIElementRef)copyVerifiedReleaseWindow:(SZDragSession *)drag CF_RETURNS_RETAINED;
- (BOOL)readGestureFrame:(SZDragSession *)drag result:(SZRect *)result;
- (BOOL)canSampleGesturePID:(pid_t)pid;
@property(nonatomic,copy) NSArray<NSString *> *displayKeys;
@property(nonatomic,copy) NSDictionary<NSString *,NSArray<NSString *> *> *zoneKeysByDisplay;
@property(nonatomic) CGFloat primaryTop;
@property(nonatomic) pid_t gesturePID;
@property(nonatomic) NSUInteger gestureToken;
@property(nonatomic) BOOL crossReleasePending,fixedRegionReporting;
- (void)bindElement:(AXUIElementRef)e original:(SZRect)original pid:(pid_t)pid zone:(NSString *)zone target:(SZRect)target forceMaximize:(BOOL)forceMaximize;
- (void)completePendingInteraction;
- (BOOL)finishFixedRegion:(NSString *)zone point:(NSPoint)point drag:(SZDragSession *)drag;

- (void)verifyCornerPlacement:(SZBinding *)b;
- (NSString *)dropZoneForDrag:(SZDragSession *)drag point:(NSPoint)point cornerZone:(NSString *)cornerZone option:(BOOL)option moving:(BOOL *)moving;
- (void)event:(AXUIElementRef)element destroyed:(BOOL)destroyed;
- (void)enforce:(SZBinding *)b maximize:(BOOL)max;
- (void)schedule:(SZBinding *)b delay:(NSUInteger)ms;
@end
static void callback(AXObserverRef o,AXUIElementRef e,CFStringRef n,void *context){SZWindowManager *manager=(__bridge SZWindowManager *)context;[manager event:e destroyed:CFEqual(n,kAXUIElementDestroyedNotification)];}
static const CFStringRef *notifications(void){static const CFStringRef values[]={CFSTR("AXMoved"),CFSTR("AXResized"),CFSTR("AXUIElementDestroyed"),CFSTR("AXWindowMiniaturized"),CFSTR("AXWindowDeminiaturized")};return values;}
@implementation SZWindowManager
- (instancetype)init{if((self=[super init])){_queue=dispatch_queue_create("ScreenZone.AX",DISPATCH_QUEUE_SERIAL);_pendingObserverEvents=CFSetCreateMutable(kCFAllocatorDefault,0,&kCFTypeSetCallBacks);_bindings=[NSMutableArray array];_observers=[NSMutableDictionary dictionary];_automaticReassignment=YES;_maximizeNewPlacement=YES;_autoSnapEnabled=YES;}return self;}
- (void)dealloc{if(_pendingObserverEvents)CFRelease(_pendingObserverEvents);}
- (void)message:(NSString *)s{BOOL fixed=self.fixedRegionReporting;dispatch_async(dispatch_get_main_queue(),^{if(self.report)self.report(s);if(fixed&&self.fixedRegionReport)self.fixedRegionReport(s);});}
- (void)fixedRegionMessage:(NSString *)s{dispatch_async(dispatch_get_main_queue(),^{if(self.fixedRegionReport)self.fixedRegionReport(s);});}
- (SZBinding *)binding:(AXUIElementRef)e{for(SZBinding *b in self.bindings)if(CFEqual(b.element,e))return b;return nil;}
- (void)remove:(SZBinding *)b{if(self.zoomBinding==b){self.zoomEpoch++;self.zoomBinding=nil;}b.generation++;SZPIDObserver *o=self.observers[@(b.pid)];if(o)for(int i=0;i<5;i++)AXObserverRemoveNotification(o.observer,b.element,notifications()[i]);[self.bindings removeObjectIdenticalTo:b];BOOL used=NO;for(SZBinding *x in self.bindings)if(x.pid==b.pid)used=YES;if(!used)[self.observers removeObjectForKey:@(b.pid)];}
- (BOOL)observe:(SZBinding *)b{SZPIDObserver *o=self.observers[@(b.pid)];if(!o){AXObserverRef ref=NULL;if(AXObserverCreate(b.pid,callback,&ref)!=kAXErrorSuccess)return NO;o=[SZPIDObserver new];o.observer=ref;self.observers[@(b.pid)]=o;CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(ref),kCFRunLoopCommonModes);}
 BOOL required=YES;for(int i=0;i<5;i++){AXError err=AXObserverAddNotification(o.observer,b.element,notifications()[i],(__bridge void *)self);if(i<3&&err!=kAXErrorSuccess&&err!=kAXErrorNotificationAlreadyRegistered)required=NO;}return required;}
- (BOOL)authorized{if(AXIsProcessTrusted())return YES;for(SZBinding *b in self.bindings.copy)[self remove:b];[self message:@"辅助功能权限不可用，窗口管理已停止"];return NO;}
- (void)schedule:(SZBinding *)b delay:(NSUInteger)ms{
 if(b.scheduled)return;b.scheduled=YES;NSUInteger generation=b.generation;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),self.queue,^{
  if(generation!=b.generation)return;
  b.scheduled=NO;
  // A fixed throttle still calls the target app in the middle of native zoom.
  // Keep just one wakeup and wait for a quiet interval after the last change.
  NSTimeInterval remaining=b.lastGeometryChange+geometryQuietTime-NSProcessInfo.processInfo.systemUptime;
  if(remaining>0){[self schedule:b delay:(NSUInteger)ceil(remaining*1000)];return;}
  SZCount(settledChecks);
  [self enforce:b maximize:NO];
 });
}
- (void)constrain:(SZBinding *)b current:(SZRect)old maximize:(BOOL)max nativeZoom:(BOOL)zoom{
 b.pendingInteraction=NO;b.deferredChecks=0;
 if(!max&&!b.layoutPending&&SZContains(b.target,old,.5)){b.lastFrame=old;b.retryCount=0;return;}
 SZRect target=max?b.target:b.layoutPending?SZClamp(b.pendingLayoutFrame,b.target):zoom?SZClamp(old,b.target):SZConstrainInteraction(b.lastFrame,old,b.target);
 if(!max&&CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
  b.pendingInteraction=YES;[self schedule:b delay:250];return;
 }
 SZRect actual;
 if(apply(b.element,old,target,&actual)&&SZContains(b.target,actual,1)){
  b.lastFrame=actual;b.layoutPending=NO;b.retryCount=0;return;
 }
 if(b.retryCount<2){b.retryCount++;[self schedule:b delay:b.retryCount==1?100:300];return;}
 b.unsupported=YES;[self message:@"窗口拒绝约束或最小尺寸过大，已暂停该绑定"];
}
- (void)enforce:(SZBinding *)b maximize:(BOOL)max {
 if(self.managementPaused||self.liveActive||!b.available||b.unsupported||![self.bindings containsObject:b])return;
 // Do not wake the target process during a drag or while the zoom verifier
 // owns the binding. A bounded button check covers a missing mouse-up.
 if(!max){
  BOOL dragging=self.drag&&self.drag.pid==b.pid;
  if(self.zoomBinding==b||(self.crossReleasePending&&b.pid==self.gesturePID)){
   b.pendingInteraction=YES;SZCount(deferredConstraints);return;
  }
  if(CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
   if(!b.pendingInteraction){b.pendingInteraction=YES;b.deferredChecks=0;b.retryCount=0;}
   if(b.deferredChecks<80){b.deferredChecks++;[self schedule:b delay:250];}
   SZCount(deferredConstraints);return;
  }
  if(dragging&&!b.pendingInteraction){
   b.pendingInteraction=YES;SZCount(deferredConstraints);[self schedule:b delay:250];return;
  }
 }
 b.pendingInteraction=NO;b.deferredChecks=0;
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:b.pid];
 if(!app||app.terminated){[self remove:b];return;}
 if(app.hidden||!app.active||![self authorized])return;
 AXUIElementRef current=focused(b.pid);
 BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);if(!same)return;
 SZRect old;SZWindowStatus status=readWindow(b.element,SZReadState,&old);
 if(status==SZReadSuspended)return;
 if(status==SZReadFailed){
  if(b.retryCount<2){b.retryCount++;[self schedule:b delay:b.retryCount==1?100:300];return;}
  b.unsupported=YES;[self message:@"无法读取窗口，已暂停该绑定"];return;
 }
 [self constrain:b current:old maximize:max nativeZoom:NO];
}
- (void)event:(AXUIElementRef)e destroyed:(BOOL)destroyed{
 // Merge duplicate outstanding geometry notifications BEFORE entering the AX
 // queue. Destroyed notifications are never coalesced away.
 if(!destroyed)@synchronized(self){
  if(CFSetContainsValue(self.pendingObserverEvents,e)){SZCount(coalescedEvents);return;}
  CFSetAddValue(self.pendingObserverEvents,e);
 }
 CFRetain(e);dispatch_async(self.queue,^{
  if(!destroyed)@synchronized(self){CFSetRemoveValue(self.pendingObserverEvents,e);}
  SZBinding *b=[self binding:e];CFRelease(e);if(!b)return;
  if(destroyed){[self remove:b];return;}
  if(b.unsupported||!b.available||self.managementPaused||self.liveActive)return;
  b.lastGeometryChange=NSProcessInfo.processInfo.systemUptime;
  if(self.zoomBinding==b){b.pendingInteraction=YES;SZCount(coalescedEvents);return;}
  if(b.scheduled){SZCount(coalescedEvents);return;}
  [self schedule:b delay:(NSUInteger)ceil(geometryQuietTime*1000)];
 });
}
- (void)completePendingInteraction{
 if(self.managementPaused)return;
 for(SZBinding *b in self.bindings)if(b.pendingInteraction&&self.zoomBinding!=b){
  b.pendingInteraction=NO;b.generation++;b.scheduled=NO;[self schedule:b delay:40];
 }
}
- (void)finishMouseInteraction{dispatch_async(self.queue,^{[self completePendingInteraction];});}
- (void)verifyNativeZoomToken:(NSUInteger)token{
 dispatch_async(self.queue,^{
  SZDragSession *drag=self.drag;
  self.zoomEpoch++;self.zoomBinding=nil;self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;
  SZBinding *b=drag.bindingHint;
  if(!drag||drag.token!=token||!drag.titlebarStart||self.managementPaused||self.liveActive||!b.available||![self.bindings containsObject:b]){
   [self completePendingInteraction];return;
  }
  // Only one AX correction after the native zoom settles. Intermediate probes
  // are WindowServer metadata only; an ordinary double-click never queries AX.
  self.zoomBinding=b;NSUInteger epoch=self.zoomEpoch;
  if(b.scheduled)b.pendingInteraction=YES;
  b.generation++;b.scheduled=NO;
  NSTimeInterval started=NSProcessInfo.processInfo.systemUptime;
  __block SZRect previous=drag.initial;__block BOOL changed=NO;
  const NSUInteger delays[]={150,320,650,1100};
  for(NSUInteger i=0;i<sizeof(delays)/sizeof(delays[0]);i++){
   BOOL final=i==sizeof(delays)/sizeof(delays[0])-1;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)delays[i]*NSEC_PER_MSEC),self.queue,^{
    if(epoch!=self.zoomEpoch||self.zoomBinding!=b)return;
    if(self.managementPaused||self.liveActive||![self.bindings containsObject:b]||
       CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)||
       CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGEventKeyDown)<NSProcessInfo.processInfo.systemUptime-started){
     self.zoomBinding=nil;[self completePendingInteraction];return;
    }
    SZRect actual;
    BOOL readable=[self readGestureFrame:drag result:&actual];
    BOOL resized=readable&&(fabs(actual.w-drag.initial.w)>3||fabs(actual.h-drag.initial.h)>3);
    BOOL stable=readable&&changed&&resized&&SZRectNear(previous,actual,1);
    if(readable){previous=actual;changed=resized;}
    BOOL quiet=NSProcessInfo.processInfo.systemUptime-b.lastGeometryChange>=geometryQuietTime;
    if(!final&&(!stable||!quiet))return;
    self.zoomBinding=nil;
    if(resized&&quiet){
     AXUIElementRef verified=[self copyVerifiedReleaseWindow:drag];
     BOOL same=verified&&CFEqual(verified,b.element);if(verified)CFRelease(verified);
     if(!same){[self completePendingInteraction];return;}
     b.unsupported=NO;b.retryCount=0;b.pendingInteraction=NO;
     // Clamp native zoom to the bound zone, not the inferred resize edge.
     if(CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGEventKeyDown)>=NSProcessInfo.processInfo.systemUptime-started)
      [self constrain:b current:drag.verifiedFrame maximize:NO nativeZoom:YES];
    }
    [self completePendingInteraction];
   });
  }
 });
}
// This public setter also implements the property setter. Write the queue-owned
// ivar directly: assigning self.autoSnapEnabled would enqueue itself forever.
- (void)setAutoSnapEnabled:(BOOL)enabled{dispatch_async(self.queue,^{self->_autoSnapEnabled=enabled;});}
- (NSString *)displayAt:(NSPoint)point{
 for(NSString *key in self.displayKeys){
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
// Cheap metadata only. The event callback never waits for WindowServer or AX.
- (NSArray *)captureWindowMetadata{return visibleWindowMetadata();}
- (BOOL)canSampleGesturePID:(pid_t)pid{
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
 return app&&app.active&&!app.hidden&&!app.terminated;
}
- (BOOL)readGestureFrame:(SZDragSession *)drag result:(SZRect *)result{return windowIDFrame(drag.windowID,drag.pid,result);}
- (NSArray *)captureWindowID:(CGWindowID)wid{return metadataForID(wid);}
- (void)beginDragAt:(NSPoint)point windowID:(CGWindowID)windowID token:(NSUInteger)token{
 NSTimeInterval submitted=NSProcessInfo.processInfo.systemUptime;
 dispatch_async(self.queue,^{
  self.zoomEpoch++;self.zoomBinding=nil;
  self.drag=nil;self.crossReleasePending=NO;self.gestureToken=token;
  [self completePendingInteraction];
  if(self.managementPaused||self.liveActive||!self.dragZones.count)return;
  // Do not use a stale snapshot as the original frame if the AX worker was busy.
  if(NSProcessInfo.processInfo.systemUptime-submitted>.100){SZCount(skippedSnapshots);return;}
  // Some event sources omit the recipient. Only then enumerate the visible desktop.
  // Never substitute a window behind a known recipient that disappeared.
  NSArray *windows=windowID?[self captureWindowID:windowID]:[self captureWindowMetadata];
  if(NSProcessInfo.processInfo.systemUptime-submitted>.100){SZCount(skippedSnapshots);return;}
  for(NSDictionary *info in windows){
   pid_t owner=[info[(__bridge NSString *)kCGWindowOwnerPID] intValue];
   CGWindowID wid=[info[(__bridge NSString *)kCGWindowNumber] unsignedIntValue];
   if(windowID&&(wid!=windowID||![info[(__bridge NSString *)kCGWindowIsOnscreen] boolValue]))continue;
   SZRect initial;
   if(owner<=0||owner==getpid()||wid==kCGNullWindowID||!metadataFrame(info,owner,wid,&initial)||!SZPointInZone(initial,point.x,point.y))continue;
   SZDragSession *drag=[SZDragSession new];drag.pid=owner;drag.windowID=wid;drag.initial=initial;drag.origin=point;
   drag.titlebarStart=point.y-initial.y<=fmin(70,initial.h);drag.token=token;drag.sourceDisplay=[self displayAt:point];
   // Hint for previews only; actual binding is looked up by AX identity at release.
   if(self.bindings.count&&(windowID||visibleGeometry(windows,owner,initial))){
    for(SZBinding *b in self.bindings)if(b.pid==owner&&SZRectNear(b.lastFrame,initial,3)){
     if(drag.bindingHint){drag.bindingHint=nil;break;}drag.bindingHint=b;
    }
   }
   if(windowID)SZCount(recipientCaptures);
   self.drag=drag;self.gesturePID=owner;break;
  }
 });
}
- (NSString *)dropZoneForDrag:(SZDragSession *)drag point:(NSPoint)point cornerZone:(NSString *)cornerZone option:(BOOL)option moving:(BOOL *)moving{
 if(moving)*moving=NO;
 drag.crossConfirmed=NO;
 if(!drag||self.managementPaused||self.liveActive||![self canSampleGesturePID:drag.pid])return nil;
 SZRect current=drag.verifiedFrame;
 if(!SZValid(current)&&![self readGestureFrame:drag result:&current])return nil;
 double dx=point.x-drag.origin.x,dy=point.y-drag.origin.y;
 BOOL cross=[self crossMove:drag current:current point:point];drag.crossConfirmed=cross;
 if(cornerZone&&!self.dragZones[cornerZone])cornerZone=nil;
 BOOL cornerMove=cornerZone&&SZCornerMoveConfirmed(drag.initial,current,dx,dy,drag.titlebarStart,drag.movementConfirmed);
 if(!drag.movementConfirmed&&(cross||SZIsWindowMove(drag.initial,current,dx,dy)||(drag.titlebarStart&&SZIsTitlebarMove(drag.initial,current,dx,dy)))){drag.movementConfirmed=YES;SZCount(moveProofs);}
 // Explicit target wins, but still requires real window movement.
 if(cornerZone&&(cross||cornerMove)){if(moving)*moving=YES;return cornerZone;}
 if(!cross&&(fabs(current.w-drag.initial.w)>3||fabs(current.h-drag.initial.h)>3))return nil;
 // A move already established during sampling remains valid if the window
 // hits a native edge, provided it really moved and the cursor remains near it.
 SZRect expanded={current.x-24,current.y-24,current.w+48,current.h+48};
 if(!cross&&(!drag.movementConfirmed||hypot(current.x-drag.initial.x,current.y-drag.initial.y)<6||(!drag.titlebarStart&&!SZPointInZone(expanded,point.x,point.y))))return nil;
 if(moving)*moving=YES;
 SZBinding *binding=SZValid(drag.verifiedFrame)?drag.verifiedBinding:drag.bindingHint;
 NSString *destination=[self displayAt:point];
 if(!destination)return nil;
 NSString *best=nil;double bestScore=-1;
 for(NSString *key in self.zoneKeysByDisplay[destination]){
  SZRect z=convert(self.dragZones[key].rectValue,self.primaryTop);
  double score=SZConfirmedDropScore(current,z,point.x,point.y,[drag.previewZone isEqual:key]);
  if(score>bestScore){bestScore=score;best=key;}
 }
 if(!best)return nil;
 BOOL corner=cornerZone&&[best isEqualToString:cornerZone];
 if(!SZAcceptAutomaticDrop(self.autoSnapEnabled,binding!=nil,[binding.zone isEqual:best],cross,self.automaticReassignment,option,corner))return nil;
 // The existing zone is retained for in-zone movement. For a new zone,
 // exact pointer intent is sufficient after actual window motion is verified.
 // Do not demand overlap or a fixed inset: narrow edge zones need to work.
 return best;
}
- (void)sampleDragAt:(NSPoint)point cornerZone:(NSString *)cornerZone option:(BOOL)option token:(NSUInteger)token completion:(void(^)(NSString *,BOOL))completion{
 dispatch_async(self.queue,^{
  NSString *zone=nil;BOOL moving=NO;SZDragSession *drag=self.drag;
  if(drag&&drag.token==token){zone=[self dropZoneForDrag:drag point:point cornerZone:cornerZone option:option moving:&moving];drag.previewZone=zone;}
  dispatch_async(dispatch_get_main_queue(),^{if(completion)completion(zone,moving);});
 });
}
// Final identity check: exact original ID, PID, unique visible geometry and
// focused ordinary AX window. No element-at-position / SwiftUI tree traversal.
- (AXUIElementRef)copyVerifiedReleaseWindow:(SZDragSession *)drag{
 if(!AXIsProcessTrusted())return NULL;
 SZCount(releaseResolutions);
 NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:drag.pid];
 if(!app.active||app.hidden||app.terminated)return NULL;
 NSArray *windows=[self captureWindowMetadata];SZRect now={0};
 for(NSDictionary *info in windows)if(metadataFrame(info,drag.pid,drag.windowID,&now))break;
 if(!SZValid(now)||!visibleGeometry(windows,drag.pid,now))return NULL;
 AXUIElementRef e=focused(drag.pid);SZRect actual;
 if(e&&readWindow(e,SZReadOrdinary,&actual)==SZReadOK&&SZRectNear(actual,now,3)&&movable(e)&&app.active&&!app.hidden&&!app.terminated){
  // Valid only for this synchronous release on the serial queue.
  drag.verifiedFrame=actual;drag.verifiedBinding=[self binding:e];return e;
 }
 if(e)CFRelease(e);return NULL;
}
- (BOOL)finishFixedRegion:(NSString *)zone point:(NSPoint)point drag:(SZDragSession *)drag{
 NSValue *value=self.dragZones[zone];
 if(!value||self.managementPaused||self.liveActive||!AXIsProcessTrusted()||
    CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
  [self message:@"固定区域最大化未执行：区域、权限或鼠标状态不可用"];return NO;
 }
 if(!drag||![[self dropZoneForDrag:drag point:point cornerZone:zone option:NO moving:NULL] isEqualToString:zone]){
  [self message:@"固定区域已命中，但未确认原窗口移动"];return NO;
 }
 AXUIElementRef e=[self copyVerifiedReleaseWindow:drag];
 if(!e){[self message:@"固定区域已命中，但未确认原窗口身份"];return NO;}
 if(CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){CFRelease(e);return NO;}
 SZBinding *binding=drag.verifiedBinding;
 if(drag.crossConfirmed&&binding&&![[self displayForZone:binding.zone] isEqualToString:[self displayForZone:zone]])[self remove:binding];
 [self bindElement:e original:drag.verifiedFrame pid:drag.pid zone:zone target:convert(value.rectValue,self.primaryTop) forceMaximize:YES];
 CFRelease(e);return YES;
}
- (void)endDragAt:(NSPoint)point cornerZone:(NSString *)cornerZone option:(BOOL)option token:(NSUInteger)token{
 dispatch_async(self.queue,^{
  SZDragSession *drag=self.drag;
  if(cornerZone&&self.gestureToken==token){
   // Preserve committed fixed releases before subsequently enqueued cleanup.
   self.crossReleasePending=YES;self.fixedRegionReporting=YES;
   BOOL handled=[self finishFixedRegion:cornerZone point:point drag:(drag&&drag.token==token)?drag:nil];
   self.fixedRegionReporting=NO;
   if(!handled&&drag.crossConfirmed&&drag.verifiedBinding){
    SZBinding *binding=drag.verifiedBinding;NSString *destination=[self displayAt:point];
    if(binding&&destination&&![[self displayForZone:binding.zone] isEqualToString:destination])[self remove:binding];
   }
   self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;[self completePendingInteraction];return;
  }
  if(cornerZone){[self fixedRegionMessage:@"已收到松手，但拖动会话已取消"];[self completePendingInteraction];return;}
  if(!drag||drag.token!=token){[self completePendingInteraction];return;}
  // Final sample after native movement settles. Content and resize gestures
  // have no movement proof and never resolve an AX element.
  self.crossReleasePending=YES;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(drag.titlebarStart?100:55)*NSEC_PER_MSEC),self.queue,^{
   if(self.drag!=drag||drag.token!=token)return;
   BOOL moving=NO;
   [self dropZoneForDrag:drag point:point cornerZone:nil option:option moving:&moving];
   if(moving&&!CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
    AXUIElementRef e=[self copyVerifiedReleaseWindow:drag];
    if(e&&!CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft)){
     BOOL finalMoving=NO;NSString *zone=[self dropZoneForDrag:drag point:point cornerZone:nil option:option moving:&finalMoving];
     SZBinding *binding=drag.verifiedBinding;NSString *destination=[self displayAt:point];
     BOOL cross=finalMoving&&drag.crossConfirmed&&binding&&destination&&![[self displayForZone:binding.zone] isEqualToString:destination];
     if(cross){[self remove:binding];[self message:@"窗口已跨屏，解除原分区绑定"];}
     NSValue *value=zone?self.dragZones[zone]:nil;
     if(value)[self bindElement:e original:drag.verifiedFrame pid:drag.pid zone:zone target:convert(value.rectValue,self.primaryTop) forceMaximize:NO];
    }
    if(e)CFRelease(e);
   }
   self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;[self completePendingInteraction];
  });
 });
}
- (void)cancelDrag{dispatch_async(self.queue,^{self.zoomEpoch++;self.zoomBinding=nil;self.gestureToken=0;self.crossReleasePending=NO;self.drag=nil;[self completePendingInteraction];});}
- (void)bindPID:(pid_t)pid zone:(NSString *)zone frame:(NSRect)r primaryTop:(CGFloat)top{dispatch_async(self.queue,^{
 if(self.managementPaused||![self authorized])return;
 AXUIElementRef e=focused(pid);if(!e){[self message:@"没有可用的前台窗口"];return;}
 SZRect original;
 if(readWindow(e,SZReadOrdinary,&original)==SZReadOK&&movable(e))
  [self bindElement:e original:original pid:pid zone:zone target:convert(r,top) forceMaximize:NO];
 else [self message:@"窗口不可移动或不可调整尺寸"];
 CFRelease(e);
 });}
- (void)bindElement:(AXUIElementRef)e original:(SZRect)original pid:(pid_t)pid zone:(NSString *)zone target:(SZRect)target forceMaximize:(BOOL)forceMaximize{
 if(self.managementPaused||self.liveActive||![self authorized]){if(forceMaximize)[self message:@"固定区域最大化未执行：窗口管理暂停或权限不可用"];return;}
 SZRect actual;if(!SZValid(target)||!SZValid(original)){[self message:@"窗口不可移动或不可调整尺寸"];return;}
 // The placement frame may be smaller than the zone. Keep the zone as the
 // binding's constraint rectangle so future free resizing and reflow still work.
 BOOL maximize=SZShouldMaximizePlacement(self.maximizeNewPlacement,forceMaximize);
 SZRect desired=SZPlacementForZone(original,target,maximize);
 SZBinding *previous=[self binding:e];
 if(previous){SZRect before=previous.target;NSString *oldZone=previous.zone;BOOL oldAvailable=previous.available,oldUnsupported=previous.unsupported;previous.generation++;previous.scheduled=NO;previous.target=target;previous.zone=zone;previous.available=YES;previous.unsupported=NO;previous.layoutPending=NO;previous.pendingInteraction=NO;previous.retryCount=0;previous.deferredChecks=0;
 if(!placeInZone(e,original,desired,target,maximize,&actual)){SZRect now;BOOL readable=frame(e,&now);if(readable)apply(e,now,original,NULL);previous.target=before;previous.zone=oldZone;previous.available=oldAvailable;previous.unsupported=oldUnsupported;previous.pendingInteraction=YES;[self message:readable&& (now.w>target.w+1||now.h>target.h+1)?[NSString stringWithFormat:@"应用尺寸 %.0f×%.0f 超过目标分区 %.0f×%.0f，换区失败",now.w,now.h,target.w,target.h]:@"换区失败：应用未接受目标位置，保留原绑定"];}else {previous.lastFrame=actual;if(forceMaximize)[self verifyCornerPlacement:previous];[self message:maximize&&!SZRectNear(actual,target,1)?@"应用未接受完整分区尺寸，已保留分区内可用尺寸":forceMaximize?@"窗口已最大化到分区":@"窗口已换区"];}return;}
 SZBinding *b=[SZBinding new];b.retainedElement=(__bridge id)e;b.pid=pid;b.zone=zone;b.target=target;b.available=YES;b.lastFrame=original;
 [self.bindings addObject:b];
 if(![self observe:b]){
  [self remove:b];
  // Explicit maximize is useful even for apps that refuse AX notifications.
  // Do not pretend to retain a binding without the required observer.
  if(forceMaximize){
   BOOL placed=placeInZone(e,original,desired,target,YES,&actual);
   if(!placed){SZRect now;if(frame(e,&now))apply(e,now,original,NULL);}
   [self message:placed&&SZRectNear(actual,target,1)?@"固定区域已最大化（应用不支持持续绑定）":placed?@"固定区域已调整（应用限制尺寸，未绑定）":@"固定区域最大化失败：应用拒绝调整尺寸"];
  }else [self message:@"窗口缺少必要的 AX 通知，未绑定"];
  return;
 }
 if(!placeInZone(e,original,desired,target,maximize,&actual)){
 SZRect now;BOOL readable=frame(e,&now);if(readable)apply(e,now,original,NULL);[self remove:b];[self message:readable&&(now.w>target.w+1||now.h>target.h+1)?[NSString stringWithFormat:@"应用尺寸 %.0f×%.0f 超过目标分区 %.0f×%.0f，未绑定",now.w,now.h,target.w,target.h]:@"应用未接受目标位置，未绑定"];return;}
 b.lastFrame=actual;if(forceMaximize)[self verifyCornerPlacement:b];[self message:maximize&&!SZRectNear(actual,target,1)?@"应用未接受完整分区尺寸，已保留分区内可用尺寸":forceMaximize?@"窗口已最大化到分区":@"窗口已绑定"];

}
- (void)verifyCornerPlacement:(SZBinding *)b{
 // One finite read-back after native edge tiling settles, never idle polling.
 NSUInteger generation=b.generation,epoch=self.zoomEpoch;
 NSTimeInterval started=NSProcessInfo.processInfo.systemUptime;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),self.queue,^{
  if(generation!=b.generation||epoch!=self.zoomEpoch||self.gestureToken||self.managementPaused||self.liveActive||![self.bindings containsObject:b]||!AXIsProcessTrusted()||CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState,kCGMouseButtonLeft))return;
  // If the user has resumed typing, never perform a late maximize retry.
  if(CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGEventKeyDown)<NSProcessInfo.processInfo.systemUptime-started)return;
  NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:b.pid];
  if(!app.active||app.hidden||app.terminated)return;
  AXUIElementRef current=focused(b.pid);BOOL same=current&&CFEqual(current,b.element);if(current)CFRelease(current);
  if(!same)return;
  SZRect actual,result;if(readWindow(b.element,SZReadState,&actual)!=SZReadOK||SZRectNear(actual,b.target,1))return;
  if(placeInZone(b.element,actual,b.target,b.target,YES,&result)){
   b.lastFrame=result;[self message:SZRectNear(result,b.target,1)?@"窗口已最大化到分区":@"应用未接受完整分区尺寸，已保留分区内可用尺寸"];
  }else{[self schedule:b delay:40];[self message:@"窗口未接受最大化尺寸，保留原分区约束"];}
 });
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
  self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;self.zoomEpoch++;self.zoomBinding=nil;self.liveToken=token;self.liveActive=YES;
  self.nextLivePass=0;
  BOOL canWrite=self.bindings.count&&!self.managementPaused&&AXIsProcessTrusted();
  NSArray *windows=canWrite?visibleWindowMetadata():@[];
  for(SZBinding *b in self.bindings.copy){
   b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.liveChanged=NO;b.liveFailed=NO;b.liveDeferred=NO;
   b.liveZone=b.target;b.liveAvailable=b.available;b.liveUnsupported=b.unsupported;
   SZRect actual={0};
   b.liveCaptured=canWrite&&b.available&&readVisibleBinding(b,windows,&actual);
   if(b.liveCaptured)b.liveOriginal=actual;
  }
 });
}
- (void)updateLiveLayout:(NSUInteger)token zones:(NSDictionary *)zones primaryTop:(CGFloat)top{
 BOOL schedule=NO;
 @synchronized(self){
  if(self.pendingLiveRequest)SZCount(mergedLayouts);
  self.pendingLiveRequest=@{@"token":@(token),@"zones":[zones copy],@"top":@(top)};
  if(!self.liveDrainScheduled){self.liveDrainScheduled=YES;schedule=YES;}
 }
 if(schedule)dispatch_async(self.queue,^{[self drainLiveRequest];});
}
- (void)drainLiveRequest{
 // Keep the slot occupied across the whole interval, including when the
 // preceding AX pass completed before the next pointer event was delivered.
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(self.nextLivePass>now){
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.nextLivePass-now)*NSEC_PER_SEC)),self.queue,^{[self drainLiveRequest];});
  return;
 }
 NSDictionary *request;
 @synchronized(self){
  request=self.pendingLiveRequest;self.pendingLiveRequest=nil;self.liveDrainScheduled=NO;
 }
 if(!request||!self.liveActive||[request[@"token"] unsignedIntegerValue]!=self.liveToken)return;
 self.nextLivePass=now+liveInterval;
 SZCount(livePasses);
 [self applyLiveZones:request[@"zones"] primaryTop:[request[@"top"] doubleValue] final:NO];
}
- (void)applyLiveZones:(NSDictionary *)zones primaryTop:(CGFloat)top final:(BOOL)final{
 if(self.managementPaused||!self.bindings.count||!AXIsProcessTrusted())return;
 NSArray *windows=nil;BOOL failed=NO;
 for(SZBinding *b in self.bindings.copy){
  NSValue *value=zones[b.zone];if(!value||!b.liveAvailable)continue;
  SZRect target=convert(value.rectValue,top);
  if(!b.liveChanged&&!b.liveFailed&&!b.liveDeferred&&SZRectNear(b.liveZone,target,.5)){b.target=target;continue;}
  if(SZRectNear(b.target,target,.5)&&!b.liveDeferred&&(!final||(!b.liveFailed&&b.liveCaptured)))continue;
  b.target=target;b.available=YES;
  if(!b.liveCaptured){if(final){b.pendingLayoutFrame=SZReflowWindow(b.lastFrame,b.liveZone,target);b.layoutPending=SZValid(b.pendingLayoutFrame);if(b.layoutPending)b.unsupported=NO;}continue;}
  if(b.liveFailed&&!final)continue;
  SZRect actual;
  if(!windows)windows=visibleWindowMetadata();
  if(!readVisibleBinding(b,windows,&actual)){
   b.liveDeferred=YES;
   if(final){b.pendingLayoutFrame=SZReflowWindow(b.liveOriginal,b.liveZone,target);b.layoutPending=YES;b.liveFailed=NO;}continue;
  }
  b.liveDeferred=NO;SZRect desired=SZReflowWindow(b.liveOriginal,b.liveZone,target);
  if(SZRectNear(actual,desired,1)){b.lastFrame=actual;b.liveFailed=NO;b.layoutPending=NO;b.unsupported=NO;continue;}
  b.liveChanged=YES;
  SZRect result;
  if(apply(b.element,actual,desired,&result)&&SZRectNear(result,desired,2)){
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
  NSArray *windows=nil;
  for(SZBinding *b in self.bindings.copy){
   if(!commit){
    b.target=b.liveZone;b.available=b.liveAvailable;b.unsupported=b.liveUnsupported;if(b.liveChanged)b.layoutPending=NO;
    if(b.liveCaptured&&b.liveChanged&&AXIsProcessTrusted()&&!self.managementPaused){
     SZRect actual,result;
     if(!windows)windows=visibleWindowMetadata();
     if(readVisibleBinding(b,windows,&actual)&&apply(b.element,actual,b.liveOriginal,&result)&&SZRectNear(result,b.liveOriginal,2))b.lastFrame=result;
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
  self.displayKeys=[screens.allKeys sortedArrayUsingSelector:@selector(compare:)];
  NSMutableDictionary<NSString *,NSMutableArray *> *groups=[NSMutableDictionary dictionary];
  for(NSString *zone in [zones.allKeys sortedArrayUsingSelector:@selector(compare:)]){
   NSString *display=[self displayForZone:zone];
   if(!groups[display])groups[display]=[NSMutableArray array];
   [groups[display] addObject:zone];
  }
  self.zoneKeysByDisplay=groups;
  for(SZBinding *b in self.bindings.copy){
   NSValue *v=zones[b.zone];b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.retryCount=0;b.deferredChecks=0;b.available=v!=nil;
   if(!v)continue;
   SZRect target=convert(v.rectValue,top);
   if(!SZRectNear(b.target,target,.5)){
    b.pendingLayoutFrame=SZReflowWindow(b.lastFrame,b.target,target);b.layoutPending=SZValid(b.pendingLayoutFrame);
    b.target=target;b.unsupported=NO;
   }
   [self schedule:b delay:40];
  }
 });
}
- (void)setPaused:(BOOL)p{dispatch_async(self.queue,^{self.managementPaused=p;self.drag=nil;self.gestureToken=0;self.crossReleasePending=NO;self.zoomEpoch++;self.zoomBinding=nil;for(SZBinding *b in self.bindings.copy){b.generation++;b.scheduled=NO;b.pendingInteraction=NO;b.retryCount=0;b.deferredChecks=0;if(!p)[self schedule:b delay:40];}});}
- (void)checkPID:(pid_t)pid{
 dispatch_async(self.queue,^{
  if(self.managementPaused||self.liveActive)return;
  // Activation may be part of a mouse-down or a native animation. Merge it
  // with observer work instead of performing immediate AX reads.
  for(SZBinding *b in self.bindings)if(b.pid==pid&&b.available&&!b.unsupported)[self schedule:b delay:90];
 });
}
- (void)removePID:(pid_t)pid{dispatch_async(self.queue,^{if(self.drag.pid==pid){self.drag=nil;self.crossReleasePending=NO;self.gestureToken=0;}for(SZBinding *b in self.bindings.copy)if(b.pid==pid)[self remove:b];});}
@end
