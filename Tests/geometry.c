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
 return 0;
}
