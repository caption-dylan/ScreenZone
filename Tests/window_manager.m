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
- (BOOL)readGestureFrame:(id)drag result:(SZRect *)result;
- (BOOL)canSampleGesturePID:(pid_t)pid;
- (NSString *)dropZoneForDrag:(id)drag point:(NSPoint)point cornerZone:(NSString *)corner option:(BOOL)option moving:(BOOL *)moving;
@end
@interface SZGeometryTestManager:SZWindowManager
@property(nonatomic) SZRect current;
@property(nonatomic) NSUInteger captures,samples;
@property(nonatomic) pid_t fakePID;
@end
@implementation SZGeometryTestManager
- (NSArray *)captureWindowMetadata{
 self.captures++;
 if(NSThread.isMainThread)abort();
 return @[@{(__bridge NSString *)kCGWindowOwnerPID:@(self.fakePID),
            (__bridge NSString *)kCGWindowNumber:@123,
            (__bridge NSString *)kCGWindowLayer:@0,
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
 // Ordinary clicks never sample window geometry or resolve AX. Captures
 // are on the background queue (checked in the injected boundary).
 for(NSUInteger i=1;i<=100;i++){
  [manager beginDragAt:NSMakePoint(150,150) fallbackPID:0 token:i];
  [manager cancelDrag];
  dispatch_sync(queue,^{if([manager valueForKey:@"drag"])abort();});
 }
 if(manager.samples!=0||manager.captures==0||manager.captures>100)return NO;
 [manager beginDragAt:NSMakePoint(150,125) fallbackPID:0 token:101];
 __block BOOL ok=NO;
 dispatch_sync(queue,^{
  id drag=[manager valueForKey:@"drag"];if(!drag)return;
  BOOL moving=YES;manager.current=(SZRect){100,100,400,300};
  if([manager dropZoneForDrag:drag point:NSMakePoint(350,125) cornerZone:@"a/left" option:NO moving:&moving]||moving)return;
  manager.current=(SZRect){100,100,600,300}; // resize, not translate
  if([manager dropZoneForDrag:drag point:NSMakePoint(350,125) cornerZone:nil option:NO moving:&moving]||moving)return;
  manager.current=(SZRect){850,100,400,300}; // actual cross-display move
  NSString *zone=[manager dropZoneForDrag:drag point:NSMakePoint(900,125) cornerZone:@"b/right" option:NO moving:&moving];
  ok=moving&&[zone isEqualToString:@"b/right"];
 });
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
  puts("Auto snap queue/state, unmatched zoom, fixed release ordering and metadata-only gesture regressions passed");
 }
 return 0;
}
