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
