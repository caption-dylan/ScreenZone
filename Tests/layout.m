#import "../Sources/Layout/SZLayout.h"
#import <assert.h>
#import <math.h>
#import <stdio.h>

int main(void){
 @autoreleasepool {
  NSRect screen=NSMakeRect(-1920,900,1920,1080);
  for(int scale=1;scale<=2;scale++){
   for(int preset=0;preset<5;preset++){
    NSDictionary *root=SZPreset(preset);
    NSDictionary *original=SZZones(root,screen,scale);
    NSArray *dividers=SZDividers(root,screen,scale);
    assert(original.count==dividers.count+1);
    for(NSDictionary *handle in dividers){
     NSString *identifier=handle[@"id"];
     double initial=[handle[@"ratio"] doubleValue];
     NSRect strip=[handle[@"rect"] rectValue];
     assert(NSContainsRect(screen,strip));
     assert(([handle[@"horizontal"] boolValue]?NSHeight(strip):NSWidth(strip))==8);
     assert(SZMoveDivider(root,identifier,initial,initial,screen,scale)==root);
     assert(SZMoveDivider(root,identifier,initial,NAN,screen,scale)==root);
     for(int i=-1;i<=11;i++){
      NSDictionary *draft=SZMoveDivider(root,identifier,initial,i/10.,screen,scale);
      NSDictionary *zones=SZZones(draft,screen,scale);
      assert(zones.count==original.count);
      for(NSString *key in original){
       NSRect r=[zones[key] rectValue];
       assert(NSContainsRect(screen,r)&&NSWidth(r)>=160&&NSHeight(r)>=120);
      }
      assert([SZZones(root,screen,scale) isEqual:original]);
     }
    }
   }
  }
  NSDictionary *root=SZPreset(4);
  NSDictionary *edited=SZMoveDivider(root,root[@"second"][@"id"],.5,0,screen,2);
  assert(edited!=root&&edited[@"first"]==root[@"first"]);
  NSString *upper=root[@"second"][@"first"][@"id"];
  NSRect r=[SZZones(edited,screen,2)[upper] rectValue];
  assert(NSMaxY(r)==NSMaxY(screen)&&NSHeight(r)==120);
  assert(SZMoveDivider(root,@"missing",.5,.25,screen,2)==root);
  assert(!SZZones(root,NSMakeRect(0,0,180,100),2));
  assert(!SZDividers(root,NSMakeRect(0,0,180,100),2).count);
  puts("Layout geometry, clamping, shared subtrees and draft isolation passed");
 }
 return 0;
}
