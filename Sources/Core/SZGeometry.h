#ifndef SZGeometry_h
#define SZGeometry_h
#include <stdbool.h>
typedef struct { double x,y,w,h; } SZRect;
bool SZValid(SZRect r);
SZRect SZClamp(SZRect window,SZRect zone);
SZRect SZConstrainInteraction(SZRect previous,SZRect window,SZRect zone);
bool SZPointInZone(SZRect zone,double x,double y);
bool SZIsWindowMove(SZRect start,SZRect current,double dx,double dy);
bool SZContains(SZRect zone,SZRect window,double tolerance);
bool SZSplit(SZRect r,bool vertical,double ratio,double gap,double scale,SZRect *first,SZRect *second);
#endif
