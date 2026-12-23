#include "../Sources/Core/SZGeometry.h"
#include <assert.h>
#include <math.h>
int main(void){
 SZRect z={-1000,-500,800,600},w={-1200,-800,2000,900},r=SZClamp(w,z);
 assert(SZContains(z,r,0));assert(r.w==800&&r.h==600);assert(r.x==-1000&&r.y==-500);
 w=(SZRect){-950,-450,100,120};r=SZClamp(w,z);assert(r.x==w.x&&r.y==w.y&&r.w==w.w&&r.h==w.h);
 assert(!SZValid((SZRect){NAN,0,1,1}));assert(!SZValid((SZRect){0,0,INFINITY,1}));assert(!SZValid((SZRect){0,0,0,1}));
 SZRect a,b;assert(SZSplit(z,false,.5,2,2,&a,&b));assert(a.x+a.w+2==b.x);assert(b.x+b.w==z.x+z.w);
 assert(SZSplit(z,true,.333,2,1,&a,&b));assert(a.y+a.h+2==b.y);assert(b.y+b.h==z.y+z.h);
 assert(!SZSplit(z,true,0,2,2,&a,&b));assert(!SZSplit(z,true,.5,600,2,&a,&b));
 for(int i=1;i<500;i++){w=(SZRect){-1500+i*3,-900+i*2,i*3,i*2};r=SZClamp(w,z);assert(SZContains(z,r,0));SZRect twice=SZClamp(r,z);assert(r.x==twice.x&&r.y==twice.y&&r.w==twice.w&&r.h==twice.h);}
 SZRect prev={100,100,400,300},zone={0,0,800,600};
 r=SZConstrainInteraction(prev,(SZRect){180,160,320,240},zone);assert(r.x==180&&r.y==160&&r.w==320&&r.h==240);
 r=SZConstrainInteraction(prev,(SZRect){-100,100,600,300},zone);assert(r.x==0&&r.w==500);
 r=SZConstrainInteraction(prev,(SZRect){100,100,900,300},zone);assert(r.x==100&&r.w==700);
 r=SZConstrainInteraction(prev,(SZRect){100,-80,400,480},zone);assert(r.y==0&&r.h==400);
 r=SZConstrainInteraction(prev,(SZRect){100,100,400,900},zone);assert(r.y==100&&r.h==500);
 r=SZConstrainInteraction(prev,(SZRect){-250,-200,400,300},zone);assert(r.x==0&&r.y==0&&r.w==400&&r.h==300);
 r=SZConstrainInteraction(prev,(SZRect){-100,-80,600,480},zone);assert(r.x==0&&r.y==0&&r.w==500&&r.h==400);
 // Half-open hit testing: shared boundary belongs to exactly one zone.
 assert(SZPointInZone((SZRect){-800,-300,400,300},-800,-300));
 assert(!SZPointInZone((SZRect){-800,-300,400,300},-400,-100));
 assert(SZPointInZone((SZRect){-400,-300,400,300},-400,-100));
 assert(!SZPointInZone((SZRect){0,0,100,100},NAN,0));
 // Window translation, text/file drag, click, resize and unrelated geometry changes.
 SZRect initial={-500,50,400,300};
 assert(SZIsWindowMove(initial,(SZRect){-200,80,400,300},300,30));
 assert(!SZIsWindowMove(initial,initial,300,30));
 assert(!SZIsWindowMove(initial,(SZRect){-498,50,400,300},2,0));
 assert(!SZIsWindowMove(initial,(SZRect){-200,80,500,300},300,30));
 assert(!SZIsWindowMove(initial,(SZRect){-200,80,400,300},10,300));
 // A filled zone follows both edges when a divider moves, including growth.
 SZRect oldZone={0,0,500,600},newZone={0,0,700,600};
 r=SZReflowWindow(oldZone,oldZone,newZone);assert(SZRectNear(r,newZone,0));
 r=SZReflowWindow((SZRect){500,0,500,600},(SZRect){500,0,500,600},(SZRect){700,0,300,600});assert(SZRectNear(r,(SZRect){700,0,300,600},0));
 // Manually smaller windows do not unexpectedly maximize.
 r=SZReflowWindow((SZRect){50,100,200,200},oldZone,newZone);assert(SZRectNear(r,(SZRect){50,100,200,200},0));
 r=SZReflowWindow((SZRect){300,100,200,200},oldZone,newZone);assert(SZRectNear(r,(SZRect){500,100,200,200},0));
 r=SZReflowWindow((SZRect){100,100,400,300},oldZone,(SZRect){-1000,-500,200,160});assert(SZContains((SZRect){-1000,-500,200,160},r,0));
 // Every live sample derives from the original frame, so reversing returns exactly to it.
 SZRect original={0,0,500,600};
 r=SZReflowWindow(original,oldZone,newZone);assert(SZRectNear(r,newZone,0));
 r=SZReflowWindow(original,oldZone,oldZone);assert(SZRectNear(r,original,0));
 // Delayed AX samples and native constrained motion.
 assert(SZIsWindowMove(initial,(SZRect){-320,50,400,300},300,0));
 assert(!SZIsWindowMove(initial,(SZRect){-500,200,400,300},300,0));
 assert(!SZIsWindowMove(initial,(SZRect){-200,50,420,300},300,0));
 SZRect left={0,0,500,600},right={502,0,500,600};
 SZRect crossing={350,30,420,400};
 assert(SZDropScore(crossing,right,650,80,false)>SZDropScore(crossing,left,650,80,false));
 assert(SZDropScore(crossing,right,501,80,true)>SZDropScore(crossing,left,501,80,false));
 assert(SZDropScore(crossing,left,900,100,false)<0);
 assert(SZDropScore((SZRect){10,10,100,100},right,600,50,false)<0);
 assert(SZDropScore((SZRect){-800,0,600,300},(SZRect){-900,0,800,600},-550,30,false)>0);
 assert(SZPointInset(left,250,30)==30);
 // Binding without maximize keeps the exact drop frame if it already fits.
 SZRect placementZone={502,0,500,600};
 SZRect small={540,70,280,220};
 assert(SZRectNear(SZPlacementForZone(small,placementZone,false),small,0));
 assert(SZRectNear(SZPlacementForZone(small,placementZone,true),placementZone,0));
 // Move an overlapping window inside without changing its size.
 assert(SZRectNear(SZPlacementForZone((SZRect){430,520,280,220},placementZone,false),(SZRect){502,380,280,220},0));
 // Only dimensions exceeding the zone are reduced; never enlarge the other dimension.
 assert(SZRectNear(SZPlacementForZone((SZRect){450,70,800,220},placementZone,false),(SZRect){502,70,500,220},0));
 assert(SZRectNear(SZPlacementForZone((SZRect){540,-100,280,900},placementZone,false),(SZRect){540,0,280,600},0));
 SZRect negativeZone={-900,-700,450,500};
 assert(SZRectNear(SZPlacementForZone((SZRect){-950,-600,250,200},negativeZone,false),(SZRect){-900,-600,250,200},0));
 assert(!SZValid(SZPlacementForZone((SZRect){0,0,0,20},placementZone,false)));
 // Native title-bar Zoom may request the entire screen, even when
 // automatic maximize-on-placement is off. Clamp its result to the bound zone.
 SZRect zoomZone={502,24,500,576},nativeZoom={0,24,1002,576};
 assert(SZRectNear(SZClamp(nativeZoom,zoomZone),zoomZone,0));
 assert(SZRectNear(SZClamp((SZRect){502,40,500,250},zoomZone),(SZRect){502,40,500,250},0));
 assert(SZRectNear(SZClamp((SZRect){-1600,-800,1600,800},(SZRect){-800,-800,800,800}),(SZRect){-800,-800,800,800},0));
 // A cross-display move may resize the window on different work areas.
 SZRect screenA={0,0,1440,900},screenB={1440,0,1920,1080};
 SZRect crossStart={900,80,500,400},crossEnd={1500,60,700,500};
 assert(SZIsCrossDisplayMove(crossStart,crossEnd,screenA,screenB,1050,95,1650,85));
 assert(!SZIsCrossDisplayMove(crossStart,crossStart,screenA,screenB,1050,95,1650,85));
 assert(!SZIsCrossDisplayMove(crossStart,(SZRect){900,80,1000,400},screenA,screenB,1050,95,1650,85));
 assert(!SZIsCrossDisplayMove(crossStart,crossEnd,screenA,screenB,1050,95,1300,85));
 SZRect upper={-800,-1080,1920,1080};
 assert(SZIsCrossDisplayMove((SZRect){100,20,600,400},(SZRect){-300,-900,500,350},screenA,upper,250,35,-150,-880));
 assert(SZIntersectionArea((SZRect){1300,0,300,100},screenB)==16000);
 // Three or more narrow zones: exact cursor hit beats overlap and preview.
 SZRect c1={0,24,478,876},c2={480,24,478,876},c3={960,24,480,876};
 SZRect wide={440,40,850,650};
 assert(SZConfirmedDropScore(wide,c3,961,60,false)>SZConfirmedDropScore(wide,c2,961,60,true));
 assert(SZConfirmedDropScore(wide,c3,1439,60,false)>0);
 assert(SZConfirmedDropScore(wide,c1,1439,60,true)<0);
 assert(SZConfirmedDropScore((SZRect){0,40,900,650},c3,1250,60,false)>=10);
 assert(SZConfirmedDropScore(wide,c3,959,60,true)>0);
 assert(SZConfirmedDropScore(wide,c2,970,60,true)<0);
 assert(SZConfirmedDropScore(wide,c2,480,60,false)>SZConfirmedDropScore(wide,c1,480,60,true));
 SZRect topRight={960,24,480,438},bottomRight={960,464,480,436};
 assert(SZConfirmedDropScore(wide,bottomRight,961,465,false)>SZConfirmedDropScore(wide,topRight,961,465,true));
 // A wide app hits a screen edge and moves less than its pointer.
 assert(SZIsTitlebarMove((SZRect){100,40,1000,700},(SZRect){200,40,1000,700},850,0));
 assert(!SZIsTitlebarMove((SZRect){100,40,1000,700},(SZRect){100,40,1000,700},850,0));
 assert(!SZIsTitlebarMove((SZRect){100,40,1000,700},(SZRect){200,40,900,700},850,0));
 assert(!SZIsTitlebarMove((SZRect){100,40,1000,700},(SZRect){100,100,1000,700},850,0));
 assert(SZRectNear(SZPlacementForZone(wide,c3,false),(SZRect){960,40,480,650},0));
 // Test the four combinations using the same policy as preview and real AX placement.
 assert(!SZShouldMaximizePlacement(false,false));
 assert(SZShouldMaximizePlacement(false,true));
 assert(SZShouldMaximizePlacement(true,false));
 assert(SZShouldMaximizePlacement(true,true));
 for(int preference=0;preference<2;preference++){
  for(int corner=0;corner<2;corner++){
   SZRect result=SZPlacementForZone(small,placementZone,SZShouldMaximizePlacement(preference!=0,corner!=0));
   assert(SZRectNear(result,(preference||corner)?placementZone:small,0));
  }
 }
 // Visibility is independent of the configured hit geometry.
 for(int enabled=0;enabled<2;enabled++)for(int hidden=0;hidden<2;hidden++)for(int drag=0;drag<2;drag++)
  assert(SZShouldShowMaximizeTargets(enabled!=0,hidden!=0,drag!=0)==(enabled&&(!hidden||drag)));
 // Tiny pointer motion from clicks must not schedule metadata samples.
 assert(!SZShouldSampleGesture(0,0,false));
 assert(!SZShouldSampleGesture(3,4,false));
 assert(SZShouldSampleGesture(8,0,false));
 assert(SZShouldSampleGesture(-6,-6,false));
 assert(SZShouldSampleGesture(0,0,true));
 assert(!SZShouldSampleGesture(NAN,0,true));
 // Mouse-up must not confuse a click with an explicit corner drop.
 assert(SZShouldFinishDrag(true,false,0,0));
 assert(SZShouldFinishDrag(true,true,2,2));
 assert(SZShouldFinishDrag(false,true,8,0));
 assert(SZShouldFinishDrag(false,true,-6,-6));
 assert(!SZShouldFinishDrag(false,true,0,0));
 assert(!SZShouldFinishDrag(false,true,3,4));
 assert(!SZShouldFinishDrag(false,false,100,100));
 // Corner placement is explicit and independent of normal maximize-on-placement.
 SZRect hot=SZMaximizeTarget((SZRect){-900,-700,450,500});
 assert(SZRectNear(hot,(SZRect){-892,-692,80,50},0));
 assert(SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-892,-692));
 assert(SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-813,-643));
 assert(!SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-812,-692));
 assert(!SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-892,-642));
 assert(!SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-893,-692));
 assert(!SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-892,-693));
 // The previous top-right target is now an ordinary drop location.
 assert(!SZPointInMaximizeTarget((SZRect){-900,-700,450,500},-500,-680));
 assert(SZRectNear(SZMaximizeTarget((SZRect){100,200,160,120}),(SZRect){108,208,80,50},0));
 // Newly enlarged area is now inside, with no invisible outer margin.
 assert(SZPointInMaximizeTarget((SZRect){100,200,160,120},185,255));
 assert(!SZPointInMaximizeTarget((SZRect){100,200,160,120},188,255));
 assert(!SZPointInMaximizeTarget((SZRect){100,200,160,120},185,258));
 assert(!SZValid(SZMaximizeTarget((SZRect){0,0,10,10})));
 assert(SZAcceptDrop(true,true,false,false,false,true));
 assert(SZAcceptDrop(true,false,false,false,false,true));
 assert(!SZAcceptDrop(true,true,false,true,true,false));
 assert(!SZAcceptDrop(true,false,false,false,false,false));
 assert(SZAcceptDrop(true,false,false,false,true,false));
 assert(SZAcceptDrop(true,false,true,false,false,false));
 assert(SZAcceptDrop(false,false,false,false,false,false));
 for(int autoSnap=0;autoSnap<2;autoSnap++){
  assert(SZAcceptAutomaticDrop(autoSnap!=0,false,false,false,false,false,true));
  assert(SZAcceptAutomaticDrop(autoSnap!=0,true,true,false,false,false,true));
  assert(SZAcceptAutomaticDrop(autoSnap!=0,true,false,false,false,false,true));
  assert(SZAcceptAutomaticDrop(autoSnap!=0,false,false,false,false,false,false)==(autoSnap!=0));
 }
 SZRect moved={20,40,300,240},nativeResize={10,30,500,400},startMove={100,100,300,240};
 assert(SZCornerMoveConfirmed(startMove,moved,-80,-60,true,false));
 assert(SZCornerMoveConfirmed(startMove,nativeResize,-90,-70,true,true));
 assert(!SZCornerMoveConfirmed(startMove,nativeResize,-90,-70,true,false));
 assert(SZCornerMoveConfirmed(startMove,nativeResize,-90,-70,false,true));
 assert(SZCornerMoveConfirmed(startMove,startMove,-90,-70,true,true));
 assert(!SZCornerMoveConfirmed(startMove,startMove,-90,-70,true,false));
 assert(!SZCornerMoveConfirmed(startMove,nativeResize,-90,-70,false,false));
 assert(!SZCornerMoveConfirmed(startMove,nativeResize,0,0,true,true));
 return 0;
}
