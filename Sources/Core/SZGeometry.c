#include "SZGeometry.h"
#include <math.h>
bool SZValid(SZRect r){return isfinite(r.x)&&isfinite(r.y)&&isfinite(r.w)&&isfinite(r.h)&&r.w>0&&r.h>0&&isfinite(r.x+r.w)&&isfinite(r.y+r.h);}
SZRect SZClamp(SZRect w,SZRect z){
 if(!SZValid(w)||!SZValid(z))return (SZRect){0};
 w.w=fmin(w.w,z.w);w.h=fmin(w.h,z.h);
 w.x=fmax(z.x,fmin(w.x,z.x+z.w-w.w));w.y=fmax(z.y,fmin(w.y,z.y+z.h-w.h));return w;
}
bool SZShouldMaximizePlacement(bool maximizeOnPlacement,bool corner){return maximizeOnPlacement||corner;}
bool SZShouldShowMaximizeTargets(bool enabled,bool hideDividers,bool confirmedDrag){return enabled&&(!hideDividers||confirmedDrag);}
bool SZShouldSampleGesture(double dx,double dy,bool confirmed){
 return isfinite(dx)&&isfinite(dy)&&(confirmed||hypot(dx,dy)>=8);
}
bool SZShouldFinishDrag(bool receivedDrag,bool corner,double dx,double dy){return receivedDrag||(corner&&isfinite(dx)&&isfinite(dy)&&hypot(dx,dy)>=8);}
SZRect SZPlacementForZone(SZRect w,SZRect z,bool maximize){
 if(!SZValid(w)||!SZValid(z))return (SZRect){0};
 return maximize?z:SZClamp(w,z);
}
static void constrainAxis(double prevOrigin,double prevSize,double origin,double size,double min,double extent,double *outOrigin,double *outSize){
 double end=origin+size,prevEnd=prevOrigin+prevSize,max=min+extent;
 if(fabs(size-prevSize)<=1.5)return;
 if(origin<min&&fabs(end-prevEnd)<=1.5&&end>min&&end<=max){*outOrigin=min;*outSize=end-min;}
 else if(end>max&&fabs(origin-prevOrigin)<=1.5&&origin>=min&&origin<max){*outOrigin=origin;*outSize=max-origin;}
}
SZRect SZConstrainInteraction(SZRect previous,SZRect w,SZRect z){
 if(!SZValid(w)||!SZValid(z))return (SZRect){0};
 if(SZContains(z,w,0))return w;
 SZRect r=SZClamp(w,z);if(!SZValid(previous))return r;
 constrainAxis(previous.x,previous.w,w.x,w.w,z.x,z.w,&r.x,&r.w);
 constrainAxis(previous.y,previous.h,w.y,w.h,z.y,z.h,&r.y,&r.h);
 return SZClamp(r,z);
}
bool SZRectNear(SZRect a,SZRect b,double tolerance){
 return SZValid(a)&&SZValid(b)&&isfinite(tolerance)&&tolerance>=0&&fabs(a.x-b.x)<=tolerance&&fabs(a.y-b.y)<=tolerance&&fabs(a.w-b.w)<=tolerance&&fabs(a.h-b.h)<=tolerance;
}
static void reflowAxis(double origin,double size,double oldOrigin,double oldSize,double newOrigin,double newSize,double *outOrigin,double *outSize){
 double leading=origin-oldOrigin,trailing=oldOrigin+oldSize-origin-size;
 bool anchoredLeading=fabs(leading)<=2,anchoredTrailing=fabs(trailing)<=2;
 if(anchoredLeading&&anchoredTrailing){*outOrigin=newOrigin;*outSize=newSize;return;}
 *outSize=fmin(size,newSize);
 if(anchoredTrailing)*outOrigin=newOrigin+newSize-*outSize;
 else if(anchoredLeading)*outOrigin=newOrigin;
 else *outOrigin=newOrigin+leading;
}
SZRect SZReflowWindow(SZRect w,SZRect oldZone,SZRect newZone){
 if(!SZValid(w)||!SZValid(newZone))return (SZRect){0};
 if(!SZValid(oldZone))return SZClamp(w,newZone);
 SZRect r=w;
 reflowAxis(w.x,w.w,oldZone.x,oldZone.w,newZone.x,newZone.w,&r.x,&r.w);
 reflowAxis(w.y,w.h,oldZone.y,oldZone.h,newZone.y,newZone.h,&r.y,&r.h);
 return SZClamp(r,newZone);
}
double SZIntersectionArea(SZRect a,SZRect b){
 if(!SZValid(a)||!SZValid(b))return 0;
 double width=fmax(0,fmin(a.x+a.w,b.x+b.w)-fmax(a.x,b.x));
 double height=fmax(0,fmin(a.y+a.h,b.y+b.h)-fmax(a.y,b.y));
 return width*height;
}
bool SZIsCrossDisplayMove(SZRect start,SZRect current,SZRect source,SZRect destination,double sx,double sy,double ex,double ey){
 if(!SZValid(start)||!SZValid(current)||!SZValid(source)||!SZValid(destination)||!SZPointInZone(source,sx,sy)||!SZPointInZone(destination,ex,ey)||SZPointInZone(source,ex,ey))return false;
 // Pointer must remain near the actual window, and a meaningful portion of
 // that window must have arrived on the destination display.
 SZRect padded={current.x-32,current.y-32,current.w+64,current.h+64};
 if(!SZPointInZone(padded,ex,ey))return false;
 double dx=ex-sx,dy=ey-sy,mx=current.x-start.x,my=current.y-start.y;
 double distance=hypot(dx,dy);
 if(distance<8||hypot(mx,my)<6)return false;
 // Titlebar anchor can shift when the OS resizes a window on the other screen.
 // Require directional movement, not a constant frame size or exact delta.
 if(mx*dx+my*dy<distance*4)return false;
 double oldArea=SZIntersectionArea(start,destination),newArea=SZIntersectionArea(current,destination);
 double minArea=fmin(current.w*current.h,destination.w*destination.h);
 return minArea>0&&newArea>=minArea*.15&&newArea>oldArea+64;
}
double SZOverlapFraction(SZRect w,SZRect z){
 if(!SZValid(w)||!SZValid(z))return 0;
 double width=fmax(0,fmin(w.x+w.w,z.x+z.w)-fmax(w.x,z.x));
 double height=fmax(0,fmin(w.y+w.h,z.y+z.h)-fmax(w.y,z.y));
 double denom=fmin(w.w*w.h,z.w*z.h);
 return isfinite(denom)&&denom>0?fmin(1,width*height/denom):0;
}
double SZPointInset(SZRect z,double x,double y){
 if(!SZValid(z)||!isfinite(x)||!isfinite(y))return -INFINITY;
 return fmin(fmin(x-z.x,z.x+z.w-x),fmin(y-z.y,z.y+z.h-y));
}
double SZDropScore(SZRect w,SZRect z,double x,double y,bool previous){
 double inset=SZPointInset(z,x,y),overlap=SZOverlapFraction(w,z);
 // Never snap to a distant screen or zone. Allow only a small divider-gap tolerance.
 if(inset < -8 || overlap < .035)return -1;
 bool center=SZPointInZone(z,w.x+w.w/2,w.y+w.h/2);
 // An intentional cursor well inside a zone takes precedence; near a divider
 // actual overlap, center and a small hysteresis favor a stable destination.
 double intent=inset>=12?2:inset>=0?.15:0;
 return intent+overlap+(center?.15:0)+(previous?.10:0);
}
double SZConfirmedDropScore(SZRect w,SZRect z,double x,double y,bool previous){
 if(!SZValid(w)||!SZValid(z)||!isfinite(x)||!isfinite(y))return -1;
 // Exact leaf hit always wins, even if a wide window still covers another
 // leaf or native screen-edge constraints prevent it following the cursor.
 if(SZPointInZone(z,x,y))return 10+SZOverlapFraction(w,z);
 // Only score a nearby gap if the pointer is outside every exact leaf.
 double inset=SZPointInset(z,x,y);
 if(inset < -4)return -1;
 return 1+inset*.1+SZOverlapFraction(w,z)*.25+(previous?.04:0);
}
bool SZIsTitlebarMove(SZRect start,SZRect current,double dx,double dy){
 if(!SZValid(start)||!SZValid(current)||!isfinite(dx)||!isfinite(dy))return false;
 double d=hypot(dx,dy),mx=current.x-start.x,my=current.y-start.y,m=hypot(mx,my);
 // On an edge a window may move only a small fraction of pointer travel.
 // A genuine translation with unchanged size and aligned direction is needed.
 if(d<8||m<6||fabs(current.w-start.w)>3||fabs(current.h-start.h)>3)return false;
 return (mx*dx+my*dy)/(d*m)>=.70&&m<=d*1.5+20;
}
bool SZPointInZone(SZRect z,double x,double y){
 return SZValid(z)&&isfinite(x)&&isfinite(y)&&x>=z.x&&x<z.x+z.w&&y>=z.y&&y<z.y+z.h;
}
SZRect SZMaximizeTarget(SZRect z){
 if(!SZValid(z)||z.w<=16||z.h<=16)return (SZRect){0};
 double w=fmin(80,z.w-16),h=fmin(50,z.h-16);
 return (SZRect){z.x+8,z.y+8,w,h};
}
bool SZPointInMaximizeTarget(SZRect z,double x,double y){return SZPointInZone(SZMaximizeTarget(z),x,y);}
bool SZAcceptDrop(bool bound,bool sameZone,bool cross,bool autoReassign,bool option,bool corner){
 // Corner is an explicit placement gesture, including within the current zone.
 if(corner)return true;
 return !sameZone&&(!bound||cross||autoReassign||option);
}
bool SZAcceptAutomaticDrop(bool autoSnap,bool bound,bool sameZone,bool cross,bool autoReassign,bool option,bool corner){
 return corner||(autoSnap&&SZAcceptDrop(bound,sameZone,cross,autoReassign,option,false));
}
bool SZCornerMoveConfirmed(SZRect start,SZRect current,double dx,double dy,bool titlebarStart,bool confirmed){
 if(!SZValid(start)||!SZValid(current)||!isfinite(dx)||!isfinite(dy))return false;
 if(SZIsWindowMove(start,current,dx,dy)||(titlebarStart&&SZIsTitlebarMove(start,current,dx,dy)))return true;
 // Once real window translation has been proven in this same gesture, native
 // edge tiling or a snap back to the original frame must not erase that proof.
 return confirmed&&hypot(dx,dy)>=8;
}
bool SZIsWindowMove(SZRect start,SZRect current,double dx,double dy){
 if(!SZValid(start)||!SZValid(current)||!isfinite(dx)||!isfinite(dy))return false;
 // Actual translation must track the pointer and preserve size. Reject content drags and resizing.
 double distance=hypot(dx,dy),mx=current.x-start.x,my=current.y-start.y;
 double movement=hypot(mx,my);
 if(distance<8||movement<6||fabs(current.w-start.w)>3||fabs(current.h-start.h)>3)return false;
 double tolerance=fmin(42,fmax(12,distance*.18));
 if(hypot(mx-dx,my-dy)<=tolerance)return true;
 // Native magnetic edges and asynchronous AX samples can shorten a move.
 // Require aligned real translation, not exact pointer displacement.
 double projection=(mx*dx+my*dy)/(distance*distance);
 double cosine=(mx*dx+my*dy)/(distance*movement);
 return cosine>=.80&&projection>=.25&&projection<=1.35&&movement<=distance*1.4+12;
}
bool SZContains(SZRect z,SZRect w,double e){return SZValid(z)&&SZValid(w)&&e>=0&&w.x>=z.x-e&&w.y>=z.y-e&&w.x+w.w<=z.x+z.w+e&&w.y+w.h<=z.y+z.h+e;}
bool SZSplit(SZRect r,bool vertical,double ratio,double gap,double scale,SZRect *a,SZRect *b){
 if(!SZValid(r)||!a||!b||!isfinite(ratio)||ratio<=0||ratio>=1||!isfinite(gap)||gap<0||!isfinite(scale)||scale<=0)return false;
 double origin=vertical?r.y:r.x, length=vertical?r.h:r.w;
 if(gap>=length)return false;
 double cut=round((origin+(length-gap)*ratio)*scale)/scale;
 double next=round((cut+gap)*scale)/scale;
 *a=*b=r;
 if(vertical){a->h=cut-r.y;b->y=next;b->h=r.y+r.h-next;}
 else{a->w=cut-r.x;b->x=next;b->w=r.x+r.w-next;}
 return SZValid(*a)&&SZValid(*b)&&next>=cut;
}
