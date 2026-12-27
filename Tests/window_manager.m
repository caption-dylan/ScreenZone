#import <Foundation/Foundation.h>
#import "../Sources/Window/SZWindowManager.h"
#import <stdio.h>
#import <unistd.h>
#import <ApplicationServices/ApplicationServices.h>
#import "../Sources/Core/SZGeometry.h"

// Stub only the AX execution boundary. Exercise the real manager queue and
// endDragAt/cancelDrag ordering without accessing any desktop windows.
@interface SZWindowManager (FixedReleaseTest)
- (BOOL)finishFixedRegion:(NSString *)zone point:(NSPoint)point drag:(id)drag;
@end
@interface SZFixedReleaseTestManager:SZWindowManager
@property(nonatomic) NSUInteger committedDrops;
@property(nonatomic,copy) NSString *committedZone;
@end
@implementation SZFixedReleaseTestManager
- (BOOL)finishFixedRegion:(NSString *)zone point:(NSPoint)point drag:(id)drag{
 self.committedDrops++;self.committedZone=zone;return YES;
}
@end
static BOOL testFixedRelease(void){
 SZFixedReleaseTestManager *manager=[SZFixedReleaseTestManager new];
 dispatch_queue_t queue=[manager valueForKey:@"queue"];
 // Reproduce the race: release and immediately enqueue cleanup. The former
 // 55ms dispatch_after returned before invoking the placement boundary.
 for(NSUInteger i=1;i<=100;i++){
  dispatch_sync(queue,^{[manager setValue:@(i) forKey:@"gestureToken"];});
  [manager endDragAt:NSMakePoint(20,20) cornerZone:@"test/left" option:NO token:i];
  [manager cancelDrag];
  __block BOOL ok=NO;
  dispatch_sync(queue,^{
   ok=manager.committedDrops==i&&[manager.committedZone isEqualToString:@"test/left"]&&
      [[manager valueForKey:@"gestureToken"] unsignedIntegerValue]==0&&
      ![[manager valueForKey:@"crossReleasePending"] boolValue];
  });
  if(!ok){fprintf(stderr,"Fixed drop lost to post-release cancellation at iteration %lu\n",(unsigned long)i);return NO;}
 }
 // A gesture canceled BEFORE release must remain canceled.
 dispatch_sync(queue,^{[manager setValue:@101 forKey:@"gestureToken"];});
 [manager cancelDrag];
 [manager endDragAt:NSMakePoint(20,20) cornerZone:@"test/left" option:NO token:101];
 __block BOOL ok=NO;
 dispatch_sync(queue,^{ok=manager.committedDrops==100;});
 return ok;
}

// Mock only WindowServer and target activation. Exercise the production
// gesture pipeline with no AX permission or actual window needed.
@interface SZWindowManager (GeometryPerformanceTest)
- (NSArray *)captureWindowMetadata;
- (NSArray *)captureWindowID:(CGWindowID)windowID;
- (BOOL)readGestureFrame:(id)drag result:(SZRect *)result;
- (BOOL)canSampleGesturePID:(pid_t)pid;
- (NSString *)dropZoneForDrag:(id)drag point:(NSPoint)point cornerZone:(NSString *)corner option:(BOOL)option moving:(BOOL *)moving;
@end
@interface SZGeometryTestManager:SZWindowManager
@property(nonatomic) SZRect current;
@property(nonatomic) NSUInteger captures,samples,directCaptures;
@property(nonatomic) pid_t fakePID;
@end
@implementation SZGeometryTestManager
- (NSArray *)captureWindowMetadata{
 self.captures++;return [self testMetadata];
}
- (NSArray *)captureWindowID:(CGWindowID)windowID{
 self.directCaptures++;return [self testMetadata];
}
- (NSArray *)testMetadata{
 if(NSThread.isMainThread)abort();
 return @[@{(__bridge NSString *)kCGWindowOwnerPID:@(self.fakePID),
            (__bridge NSString *)kCGWindowNumber:@123,
            (__bridge NSString *)kCGWindowLayer:@0,
            (__bridge NSString *)kCGWindowIsOnscreen:@YES,
            (__bridge NSString *)kCGWindowBounds:@{@"X":@100,@"Y":@100,@"Width":@400,@"Height":@300}}];
}
- (BOOL)readGestureFrame:(id)drag result:(SZRect *)result{
 if(NSThread.isMainThread)abort();
 if([[drag valueForKey:@"windowID"] unsignedIntValue]!=123)abort();
 self.samples++;*result=self.current;return SZValid(*result);
}
- (BOOL)canSampleGesturePID:(pid_t)pid{return pid==self.fakePID;}
@end
static BOOL testMetadataOnlyGestures(void){
 SZGeometryTestManager *manager=[SZGeometryTestManager new];manager.fakePID=getpid()+1;
 dispatch_queue_t queue=[manager valueForKey:@"queue"];
 [manager refreshZones:@{@"a/left":[NSValue valueWithRect:NSMakeRect(0,0,800,900)],
                         @"b/right":[NSValue valueWithRect:NSMakeRect(800,0,800,900)]}
                 screens:@{@"a":[NSValue valueWithRect:NSMakeRect(0,0,800,900)],
                           @"b":[NSValue valueWithRect:NSMakeRect(800,0,800,900)]} primaryTop:900];
 NSString *before=SZPerformanceSummary();
 // Ordinary clicks with a recipient never enumerate the desktop or resolve AX.
 for(NSUInteger i=1;i<=100;i++){
  [manager beginDragAt:NSMakePoint(150,150) windowID:123 token:i];
  [manager cancelDrag];
  dispatch_sync(queue,^{if([manager valueForKey:@"drag"])abort();});
 }
 if(manager.samples!=0||manager.captures!=0||manager.directCaptures!=100)return NO;
 // A known but missing ID must not select another window at the same point.
 [manager beginDragAt:NSMakePoint(150,125) windowID:999 token:100];
 dispatch_sync(queue,^{if([manager valueForKey:@"drag"]||manager.captures)abort();});
 // Events without a window ID retain the conservative visible-list fallback.
 [manager beginDragAt:NSMakePoint(150,125) windowID:0 token:101];
 __block BOOL ok=NO;
 dispatch_async(queue,^{
  id drag=[manager valueForKey:@"drag"];if(!drag||manager.captures!=1)return;
  BOOL moving=YES;manager.current=(SZRect){100,100,400,300};
  if([manager dropZoneForDrag:drag point:NSMakePoint(350,125) cornerZone:@"a/left" option:NO moving:&moving]||moving)return;
  manager.current=(SZRect){100,100,600,300}; // resize, not translate
  if([manager dropZoneForDrag:drag point:NSMakePoint(350,125) cornerZone:nil option:NO moving:&moving]||moving)return;
  manager.current=(SZRect){850,100,400,300}; // actual cross-display move
  NSString *zone=[manager dropZoneForDrag:drag point:NSMakePoint(900,125) cornerZone:@"b/right" option:NO moving:&moving];
  ok=moving&&[zone isEqualToString:@"b/right"];
 });
 dispatch_sync(queue,^{});
 NSString *after=SZPerformanceSummary();
 // All simulated gestures, including a real move preview, must leave AX
 // reads/writes unchanged. Compare the complete AX counter line.
 NSString *(^axLine)(NSString *)=^NSString *(NSString *summary){
  for(NSString *line in [summary componentsSeparatedByString:@"\n"])
   if([line hasPrefix:@"AX attribute reads:"])return line;
  return nil;
 };
 return ok&&axLine(before)&&[axLine(before) isEqualToString:axLine(after)];
}

// Exercise the real notification debounce and live-layout drain. These hooks
// replace the final AX boundary, so the test never manipulates the desktop.
@interface SZBinding:NSObject
@property(nonatomic,strong) id retainedElement;
@property(nonatomic,readonly) AXUIElementRef element;
@property(nonatomic) BOOL available;
@end
@interface SZWindowManager (SchedulingTest)
- (void)event:(AXUIElementRef)e destroyed:(BOOL)destroyed;
- (void)enforce:(SZBinding *)b maximize:(BOOL)maximize;
- (void)applyLiveZones:(NSDictionary *)zones primaryTop:(CGFloat)top final:(BOOL)final;
@end
@interface SZScheduleTestManager:SZWindowManager
@property(nonatomic) NSUInteger checks,passes,lastStep,commits;
@property(nonatomic) NSTimeInterval firstPass;
@property(nonatomic,strong) dispatch_semaphore_t checked,applied;
@end
@implementation SZScheduleTestManager
- (void)enforce:(SZBinding *)b maximize:(BOOL)maximize{
 self.checks++;
 dispatch_semaphore_signal(self.checked);
}
- (void)applyLiveZones:(NSDictionary *)zones primaryTop:(CGFloat)top final:(BOOL)final{
 self.lastStep=[zones[@"step"] unsignedIntegerValue];
 if(final){self.commits++;return;}
 if(!self.passes)self.firstPass=NSProcessInfo.processInfo.systemUptime;
 self.passes++;
 if(self.lastStep==1||self.lastStep==120)dispatch_semaphore_signal(self.applied);
}
@end

static BOOL received(dispatch_semaphore_t signal){
 return dispatch_semaphore_wait(signal,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC))==0;
}
static BOOL testScheduling(void){
 SZScheduleTestManager *m=[SZScheduleTestManager new];
 m.checked=dispatch_semaphore_create(0);m.applied=dispatch_semaphore_create(0);
 dispatch_queue_t queue=[m valueForKey:@"queue"];
 SZBinding *b=[SZBinding new];b.retainedElement=CFBridgingRelease(AXUIElementCreateApplication(getpid()));b.available=YES;
 dispatch_sync(queue,^{[[m valueForKey:@"bindings"] addObject:b];});
 // Span the former 40 ms throttle. Events that arrive within the quiet
 // period must postpone, not duplicate, the pending check.
 for(int i=0;i<12;i++){[m event:b.element destroyed:NO];usleep(10000);}
 if(!received(m.checked))return NO;
 __block BOOL ok=NO;
 dispatch_sync(queue,^{ok=m.checks==1;});
 if(!ok)return NO;
 // Destroying an element must invalidate a check already waiting to fire.
 [m event:b.element destroyed:NO];[m event:b.element destroyed:YES];
 dispatch_sync(queue,^{ok=[[m valueForKey:@"bindings"] count]==0;});
 if(!ok)return NO;
 [m beginLiveLayout:10];
 [m updateLiveLayout:10 zones:@{@"step":@1} primaryTop:900];
 if(!received(m.applied))return NO;
 for(NSUInteger i=2;i<=120;i++){
  [m updateLiveLayout:10 zones:@{@"step":@(i)} primaryTop:900];
  dispatch_sync(queue,^{});
 }
 if(!received(m.applied))return NO;
 dispatch_sync(queue,^{
  NSTimeInterval elapsed=NSProcessInfo.processInfo.systemUptime-m.firstPass;
  ok=m.lastStep==120&&m.passes>=2&&elapsed+.002>=(m.passes-1)*.050;
 });
 if(!ok)return NO;
 [m updateLiveLayout:10 zones:@{@"step":@121} primaryTop:900];
 [m endLiveLayout:10 zones:@{@"step":@122} primaryTop:900 commit:YES];
 usleep(120000);
 dispatch_sync(queue,^{ok=m.commits==1&&m.lastStep==122&&m.checks==1;});
 return ok;
}

// Read queue-owned state only after previously submitted commands have completed.
// No AX permissions, windows, or active desktop are needed.
static BOOL expectState(SZWindowManager *manager, dispatch_queue_t queue, BOOL expected){
 __block BOOL actual=NO;
 dispatch_sync(queue, ^{actual=[[manager valueForKey:@"autoSnapEnabled"] boolValue];});
 if(actual!=expected){fprintf(stderr,"Auto snap: expected %d, got %d\n",(int)expected,(int)actual);return NO;}
 return YES;
}
int main(void){
 @autoreleasepool {
  SZWindowManager *manager=[SZWindowManager new];
  dispatch_queue_t queue=[manager valueForKey:@"queue"];
  if(!expectState(manager,queue,YES))return 1;
  // The former recursive setter never applied NO, even after a queue barrier.
  for(int i=0;i<100;i++){
   [manager setAutoSnapEnabled:NO];
   if(!expectState(manager,queue,NO))return 1;
   [manager setAutoSnapEnabled:YES];
   if(!expectState(manager,queue,YES))return 1;
  }
  for(int i=0;i<100;i++)[manager setAutoSnapEnabled:i%2==0];
  if(!expectState(manager,queue,NO))return 1;
  [manager setAutoSnapEnabled:YES];
  if(!expectState(manager,queue,YES))return 1;
  // A double-click without a captured window must never start zoom probes.
  [manager verifyNativeZoomToken:123];
  dispatch_sync(queue, ^{
   if([manager valueForKey:@"zoomBinding"]||[[manager valueForKey:@"gestureToken"] unsignedIntegerValue]!=0)abort();
  });
  if(!testFixedRelease())return 1;
  if(!testMetadataOnlyGestures()){fprintf(stderr,"Metadata-only gesture regression failed\n");return 1;}
  if(!testScheduling()){fprintf(stderr,"Observer or live layout coalescing failed\n");return 1;}
  puts("Queue, zoom, release, window capture, observer and layout scheduling checks passed");
 }
 return 0;
}
