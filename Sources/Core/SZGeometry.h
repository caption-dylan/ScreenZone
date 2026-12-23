#ifndef SZGeometry_h
#define SZGeometry_h
#include <stdbool.h>
typedef struct { double x,y,w,h; } SZRect;
bool SZValid(SZRect r);
SZRect SZClamp(SZRect window,SZRect zone);
// Binding geometry is independent of the assigned zone's constraint rectangle.
SZRect SZPlacementForZone(SZRect window,SZRect zone,bool maximize);
// The ordinary preference never disables an explicit corner maximize.
bool SZShouldMaximizePlacement(bool maximizeOnPlacement,bool corner);
bool SZShouldShowMaximizeTargets(bool enabled,bool hideDividers,bool confirmedDrag);
// Permit a missing intermediate drag event only for a displaced explicit corner drop.
// This is a release candidate, not proof of window movement; AX must still validate it.
bool SZShouldSampleGesture(double dx,double dy,bool confirmed);
bool SZShouldFinishDrag(bool receivedDrag,bool corner,double dx,double dy);
SZRect SZConstrainInteraction(SZRect previous,SZRect window,SZRect zone);
// Reflow a window when its assigned zone changes, preserving edge anchors and free sizes.
SZRect SZReflowWindow(SZRect window,SZRect oldZone,SZRect newZone);
bool SZRectNear(SZRect a,SZRect b,double tolerance);
double SZOverlapFraction(SZRect window,SZRect zone);
double SZPointInset(SZRect zone,double x,double y);
// Only use after actual window translation has been confirmed.
double SZConfirmedDropScore(SZRect window,SZRect zone,double x,double y,bool previous);
bool SZIsTitlebarMove(SZRect start,SZRect current,double dx,double dy);
double SZDropScore(SZRect window,SZRect zone,double x,double y,bool previous);
bool SZPointInZone(SZRect zone,double x,double y);
// Top-left, in top-left (Quartz/AX) coordinates; never overlaps divider hit strips.
SZRect SZMaximizeTarget(SZRect zone);
bool SZPointInMaximizeTarget(SZRect zone,double x,double y);
bool SZAcceptDrop(bool bound,bool sameZone,bool cross,bool autoReassign,bool option,bool corner);
bool SZAcceptAutomaticDrop(bool autoSnap,bool bound,bool sameZone,bool cross,bool autoReassign,bool option,bool corner);
bool SZCornerMoveConfirmed(SZRect start,SZRect current,double dx,double dy,bool titlebarStart,bool confirmed);
// Cross-display moves may include native changes to the window's size.
bool SZIsCrossDisplayMove(SZRect start,SZRect current,SZRect source,SZRect destination,double startX,double startY,double endX,double endY);
double SZIntersectionArea(SZRect a,SZRect b);
bool SZIsWindowMove(SZRect start,SZRect current,double dx,double dy);
bool SZContains(SZRect zone,SZRect window,double tolerance);
bool SZSplit(SZRect r,bool vertical,double ratio,double gap,double scale,SZRect *first,SZRect *second);
#endif
