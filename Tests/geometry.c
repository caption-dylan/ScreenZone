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
 return 0;
}
