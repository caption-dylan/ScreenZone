#include "SZGeometry.h"
#include <math.h>
bool SZValid(SZRect r){return isfinite(r.x)&&isfinite(r.y)&&isfinite(r.w)&&isfinite(r.h)&&r.w>0&&r.h>0&&isfinite(r.x+r.w)&&isfinite(r.y+r.h);}
SZRect SZClamp(SZRect w,SZRect z){
 if(!SZValid(w)||!SZValid(z))return (SZRect){0};
 w.w=fmin(w.w,z.w);w.h=fmin(w.h,z.h);
 w.x=fmax(z.x,fmin(w.x,z.x+z.w-w.w));w.y=fmax(z.y,fmin(w.y,z.y+z.h-w.h));return w;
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
bool SZPointInZone(SZRect z,double x,double y){
 return SZValid(z)&&isfinite(x)&&isfinite(y)&&x>=z.x&&x<z.x+z.w&&y>=z.y&&y<z.y+z.h;
}
bool SZIsWindowMove(SZRect start,SZRect current,double dx,double dy){
 if(!SZValid(start)||!SZValid(current)||!isfinite(dx)||!isfinite(dy))return false;
 // Actual translation must track the pointer and preserve size. Reject content drags and resizing.
 double distance=hypot(dx,dy),mx=current.x-start.x,my=current.y-start.y;
 if(distance<8||hypot(mx,my)<6||fabs(current.w-start.w)>2||fabs(current.h-start.h)>2)return false;
 double tolerance=fmin(30,fmax(10,distance*.15));
 return hypot(mx-dx,my-dy)<=tolerance;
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
