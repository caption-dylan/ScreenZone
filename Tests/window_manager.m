#import <Foundation/Foundation.h>
#import "../Sources/Window/SZWindowManager.h"
#import <stdio.h>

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
  puts("Auto snap queue/state, unmatched zoom and fixed release ordering regressions passed");
 }
 return 0;
}
