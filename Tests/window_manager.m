#import <Foundation/Foundation.h>
#import "../Sources/Window/SZWindowManager.h"
#import <stdio.h>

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
  puts("Auto snap queue/state and unmatched zoom regression passed");
 }
 return 0;
}
