#ifndef SZGeometry_h
#define SZGeometry_h
#include <stdbool.h>
typedef struct { double x,y,w,h; } SZRect;
bool SZValid(SZRect r);
SZRect SZClamp(SZRect window,SZRect zone);
// Binding geometry is independent of the assigned zone's constraint rectangle.
SZRect SZPlacementForZone(SZRect window,SZRect zone,bool maximize);
SZRect SZToggleZoneZoom(SZRect window,SZRect zone,SZRect restore,bool hasRestore);
SZRect SZConstrainInteraction(SZRect previous,SZRect window,SZRect zone);
// Reflow a window when its assigned zone changes, preserving edge anchors and free sizes.
SZRect SZReflowWindow(SZRect window,SZRect oldZone,SZRect newZone);
bool SZRectNear(SZRect a,SZRect b,double tolerance);
double SZOverlapFraction(SZRect window,SZRect zone);
double SZPointInset(SZRect zone,double x,double y);
double SZDropScore(SZRect window,SZRect zone,double x,double y,bool previous);
bool SZPointInZone(SZRect zone,double x,double y);
bool SZIsWindowMove(SZRect start,SZRect current,double dx,double dy);
bool SZContains(SZRect zone,SZRect window,double tolerance);
bool SZSplit(SZRect r,bool vertical,double ratio,double gap,double scale,SZRect *first,SZRect *second);
#endif
