#import "SZOverlay.h"
#import <math.h>
#import "../Layout/SZLayout.h"
#import "../Core/SZGeometry.h"
// A desktop overlay must never become a screen-sized interactive window.
static BOOL SZSafeDividerFrame(NSRect r,NSRect visible,BOOL horizontal){
 if(!isfinite(r.origin.x)||!isfinite(r.origin.y)||!isfinite(r.size.width)||!isfinite(r.size.height))return NO;
 if(NSWidth(r)<=0||NSHeight(r)<=0||NSIsEmptyRect(visible))return NO;
 CGFloat thickness=horizontal?NSHeight(r):NSWidth(r);
 return thickness<=10&&NSContainsRect(NSInsetRect(visible,-.5,-.5),r);
}
// All overlay panels, including the full-zone preview, must remain non-key.
@interface SZDividerPanel:NSPanel
@end
@implementation SZDividerPanel
- (BOOL)canBecomeKeyWindow{return NO;}
- (BOOL)canBecomeMainWindow{return NO;}
- (BOOL)becomesKeyOnlyIfNeeded{return YES;}
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen{return frame;}
@end
@interface SZDividerView:NSView
@property(nonatomic,copy) NSString *displayKey,*dividerID;
@property(nonatomic) BOOL horizontal,hovered,dragging,interactive;
@property(nonatomic) CGFloat scale;
@property(nonatomic,strong) NSTrackingArea *tracking;
@property(nonatomic,copy) BOOL(^gesture)(NSString *,NSString *,NSInteger,NSPoint);
@end
@implementation SZDividerView
- (BOOL)isOpaque{return NO;}
- (BOOL)mouseDownCanMoveWindow{return NO;}
- (BOOL)acceptsFirstMouse:(NSEvent *)event{return YES;}
- (NSCursor *)resizeCursor{return self.horizontal?NSCursor.resizeUpDownCursor:NSCursor.resizeLeftRightCursor;}
- (void)updateTrackingAreas{
 [super updateTrackingAreas];if(self.tracking)[self removeTrackingArea:self.tracking];
 self.tracking=[[NSTrackingArea alloc]initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect owner:self userInfo:nil];[self addTrackingArea:self.tracking];
}
- (void)resetCursorRects{[super resetCursorRects];if(self.interactive)[self addCursorRect:self.bounds cursor:self.resizeCursor];}
- (void)mouseEntered:(NSEvent *)event{if(!self.interactive)return;self.hovered=YES;[self.resizeCursor set];self.needsDisplay=YES;}
- (void)mouseExited:(NSEvent *)event{self.hovered=NO;if(!self.dragging)[NSCursor.arrowCursor set];self.needsDisplay=YES;}
- (void)drawRect:(NSRect)dirty{
 // A barely nonzero alpha strip is hit-testable; everything outside it is untouched.
 [[NSColor.blackColor colorWithAlphaComponent:.01] setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
 BOOL dark=[[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
 CGFloat scale=MAX(1,self.scale);CGFloat pixel=1/scale;
 BOOL active=self.hovered||self.dragging;
 CGFloat thickness=active?2:pixel;
 NSColor *color=active?[NSColor.controlAccentColor colorWithAlphaComponent:.85]:[NSColor.whiteColor colorWithAlphaComponent:dark?.22:.32];
 [color setFill];
 CGFloat x=floor((NSMidX(self.bounds)-thickness/2)*scale)/scale,y=floor((NSMidY(self.bounds)-thickness/2)*scale)/scale;
 NSRectFill(self.horizontal?NSMakeRect(0,y,NSWidth(self.bounds),thickness):NSMakeRect(x,0,thickness,NSHeight(self.bounds)));
}
- (void)viewDidChangeEffectiveAppearance{[super viewDidChangeEffectiveAppearance];self.needsDisplay=YES;}
- (void)mouseDown:(NSEvent *)event{
 if(!self.interactive||!self.gesture)return;
 self.dragging=self.gesture(self.displayKey,self.dividerID,0,NSEvent.mouseLocation);self.needsDisplay=YES;
}
- (void)mouseDragged:(NSEvent *)event{
 if(self.dragging&&self.gesture){[self.resizeCursor set];self.gesture(self.displayKey,self.dividerID,1,NSEvent.mouseLocation);}
}
- (void)mouseUp:(NSEvent *)event{
 BOOL dragging=self.dragging;self.dragging=NO;self.needsDisplay=YES;
 if(dragging&&self.gesture)self.gesture(self.displayKey,self.dividerID,2,NSEvent.mouseLocation);
}
@end
@interface SZMaximizeTargetView:NSView
@property(nonatomic) BOOL active;
@end
@implementation SZMaximizeTargetView
- (void)drawRect:(NSRect)dirty{
 // Clear the transparent backing before repainting to avoid retaining old color.
 [NSColor.clearColor setFill];NSRectFillUsingOperation(self.bounds,NSCompositingOperationCopy);
 NSRect r=NSInsetRect(self.bounds,1.5,1.5);
 NSBezierPath *outline=[NSBezierPath bezierPathWithRoundedRect:r xRadius:6 yRadius:6];
 NSColor *color=self.active?[NSColor colorWithSRGBRed:.08 green:.78 blue:.32 alpha:1]:[NSColor colorWithSRGBRed:.95 green:.50 blue:.06 alpha:1];
 // Identical translucent treatment in both states; only the fill hue changes.
 [[color colorWithAlphaComponent:.35] setFill];[outline fill];
 [[NSColor.whiteColor colorWithAlphaComponent:.45] setStroke];outline.lineWidth=1.2;[outline stroke];
 CGFloat x=NSMidX(r),y=NSMidY(r);
 NSBezierPath *glyph=[NSBezierPath bezierPath];
 [glyph moveToPoint:NSMakePoint(x-6,y-6)];[glyph lineToPoint:NSMakePoint(x+6,y+6)];
 [glyph moveToPoint:NSMakePoint(x,y+6)];[glyph lineToPoint:NSMakePoint(x+6,y+6)];[glyph lineToPoint:NSMakePoint(x+6,y)];
 [glyph moveToPoint:NSMakePoint(x,y-6)];[glyph lineToPoint:NSMakePoint(x-6,y-6)];[glyph lineToPoint:NSMakePoint(x-6,y)];
 // The dark outline keeps the white glyph legible over bright window content.
 [[NSColor.blackColor colorWithAlphaComponent:.25] setStroke];glyph.lineWidth=2.4;[glyph stroke];
 [[NSColor.whiteColor colorWithAlphaComponent:.7] setStroke];glyph.lineWidth=1.4;[glyph stroke];
}
- (void)viewDidChangeEffectiveAppearance{[super viewDidChangeEffectiveAppearance];self.needsDisplay=YES;}
@end
@interface SZPreviewView:NSView
@property(nonatomic) BOOL maximize;
@end
@implementation SZPreviewView
- (void)drawRect:(NSRect)dirty{
 NSRect r=NSInsetRect(self.bounds,1,1);
 NSBezierPath *path=[NSBezierPath bezierPathWithRoundedRect:r xRadius:7 yRadius:7];
 [[NSColor.controlAccentColor colorWithAlphaComponent:self.maximize?.16:.08] setFill];[path fill];
 [[NSColor.controlAccentColor colorWithAlphaComponent:self.maximize?.85:.35] setStroke];path.lineWidth=self.maximize?3:2;[path stroke];
}
@end
@interface SZOverlay ()
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSPanel *> *panels;
@property(nonatomic,strong) NSPanel *preview;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSPanel *> *maximizeTargets;
@property(nonatomic,copy) NSString *activeCornerZone;
@property(nonatomic) BOOL targetsVisible;
@end
@implementation SZOverlay
- (instancetype)init{if((self=[super init])){_panels=[NSMutableDictionary dictionary];_maximizeTargets=[NSMutableDictionary dictionary];}return self;}
- (void)showDividersForScreen:(NSScreen *)screen root:(NSDictionary *)root key:(NSString *)key interactive:(BOOL)interactive{
 NSString *prefix=[key stringByAppendingString:@"/"];NSMutableSet *keep=[NSMutableSet set];
 // Update existing panels in place: the original view retains mouse capture
 // while the split and its descendant dividers move.
 NSRect visible=screen.visibleFrame;CGFloat scale=screen.backingScaleFactor;
 for(NSDictionary *entry in SZDividers(root,visible,scale)){
  NSString *identifier=entry[@"id"],*panelKey=[prefix stringByAppendingString:identifier];
  NSRect frame=[entry[@"rect"] rectValue];BOOL horizontal=[entry[@"horizontal"] boolValue];
  if(!SZSafeDividerFrame(frame,visible,horizontal))continue;
  [keep addObject:panelKey];
  NSPanel *p=self.panels[panelKey];SZDividerView *v=(SZDividerView *)p.contentView;
  BOOL created=p==nil;
  if(created){
   p=[[SZDividerPanel alloc]initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
   p.ignoresMouseEvents=YES;p.minSize=NSMakeSize(1,1);p.opaque=NO;p.backgroundColor=NSColor.clearColor;p.hasShadow=NO;p.movable=NO;p.movableByWindowBackground=NO;p.hidesOnDeactivate=NO;p.level=NSFloatingWindowLevel;
   p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
   v=[[SZDividerView alloc]initWithFrame:NSMakeRect(0,0,NSWidth(frame),NSHeight(frame))];v.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
   v.displayKey=key;v.dividerID=identifier;p.contentView=v;self.panels[panelKey]=p;
  }
  BOOL changed=created||v.horizontal!=horizontal||v.interactive!=interactive||v.scale!=scale;
  if(!changed&&NSEqualRects(p.frame,frame))continue;
  v.horizontal=horizontal;v.interactive=interactive;v.scale=scale;v.gesture=self.dividerGesture;
  if(!interactive){v.hovered=NO;p.ignoresMouseEvents=YES;}
  BOOL resized=!NSEqualSizes(p.frame.size,frame.size);
  if(!NSEqualRects(p.frame,frame))[p setFrame:frame display:NO];
  if(!SZSafeDividerFrame(p.frame,visible,horizontal)){
   p.ignoresMouseEvents=YES;v.interactive=NO;[p orderOut:nil];[self.panels removeObjectForKey:panelKey];continue;
  }
  if(p.ignoresMouseEvents==interactive)p.ignoresMouseEvents=!interactive;
  if(changed||resized){[p invalidateCursorRectsForView:v];v.needsDisplay=YES;}
  if(created)[p orderFrontRegardless];
 }
 for(NSString *k in self.panels.allKeys)if([k hasPrefix:prefix]&&![keep containsObject:k]){NSPanel *panel=self.panels[k];panel.ignoresMouseEvents=YES;[panel orderOut:nil];[self.panels removeObjectForKey:k];}
}
- (void)configureMaximizeTargets:(NSDictionary<NSString *,NSValue *> *)zones visible:(BOOL)visible{
 [self hideMaximizeTargets];
 for(NSString *key in zones){
  NSRect zone=zones[key].rectValue;
  // Local top-left geometry mirrors the AX hit test without needing a screen origin.
  SZRect hit=SZMaximizeTarget((SZRect){0,0,NSWidth(zone),NSHeight(zone)});
  if(!SZValid(hit))continue;
  NSRect r=NSMakeRect(NSMinX(zone)+hit.x,NSMaxY(zone)-hit.y-hit.h,hit.w,hit.h);
  NSPanel *p=[[SZDividerPanel alloc]initWithContentRect:r styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
  p.ignoresMouseEvents=YES;p.opaque=NO;p.backgroundColor=NSColor.clearColor;p.hasShadow=NO;p.movable=NO;p.movableByWindowBackground=NO;p.hidesOnDeactivate=NO;p.level=NSFloatingWindowLevel+2;
  p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
  p.contentView=[[SZMaximizeTargetView alloc]initWithFrame:NSMakeRect(0,0,hit.w,hit.h)];
  [p setFrame:r display:NO];self.maximizeTargets[key]=p;
 }
 [self setMaximizeTargetsVisible:visible];
}
- (void)setMaximizeTargetsVisible:(BOOL)visible{
 if(self.targetsVisible==visible)return;
 self.targetsVisible=visible;
 for(NSPanel *p in self.maximizeTargets.allValues){if(visible)[p orderFrontRegardless];else [p orderOut:nil];}
}
- (NSString *)maximizeZoneAtScreenPoint:(NSPoint)point{
 // AppKit screen points on both sides; no Quartz conversion or guessed hit box.
 for(NSString *key in self.maximizeTargets){
  NSPanel *p=self.maximizeTargets[key];
  if(NSPointInRect(point,p.frame))return key;
 }
 return nil;
}
- (void)highlightCorner:(NSString *)zone{
 if(zone&&!self.maximizeTargets[zone])zone=nil;
 if(self.activeCornerZone==zone||(zone&&[self.activeCornerZone isEqualToString:zone]))return;
 // Redraw only the old and new targets, never every panel per mouse sample.
 SZMaximizeTargetView *old=self.activeCornerZone?(SZMaximizeTargetView *)self.maximizeTargets[self.activeCornerZone].contentView:nil;
 old.active=NO;old.needsDisplay=YES;
 self.activeCornerZone=zone;
 SZMaximizeTargetView *next=zone?(SZMaximizeTargetView *)self.maximizeTargets[zone].contentView:nil;
 next.active=YES;next.needsDisplay=YES;
}
- (void)hideMaximizeTargets{[self setMaximizeTargetsVisible:NO];[self highlightCorner:nil];[self.maximizeTargets removeAllObjects];}
- (void)showPreview:(NSRect)rect maximize:(BOOL)maximize{
 SZPreviewView *existing=(SZPreviewView *)self.preview.contentView;
 if(self.preview&&NSEqualRects(self.preview.frame,rect)&&existing.maximize==maximize)return;
 if(!self.preview){
  NSPanel *p=[[SZDividerPanel alloc]initWithContentRect:rect styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
  p.opaque=NO;p.backgroundColor=NSColor.clearColor;p.hasShadow=NO;p.ignoresMouseEvents=YES;p.hidesOnDeactivate=NO;p.movable=NO;p.movableByWindowBackground=NO;p.level=NSFloatingWindowLevel+1;
  p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
  SZPreviewView *view=[[SZPreviewView alloc]initWithFrame:NSMakeRect(0,0,NSWidth(rect),NSHeight(rect))];view.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;p.contentView=view;self.preview=p;
 }
 SZPreviewView *view=(SZPreviewView *)self.preview.contentView;
 view.maximize=maximize;view.needsDisplay=YES;
 if(!NSEqualRects(self.preview.frame,rect))[self.preview setFrame:rect display:YES];
 [self.preview orderFrontRegardless];
}
- (void)hidePreview{[self.preview orderOut:nil];self.preview=nil;}
- (void)clear{[self hidePreview];[self hideMaximizeTargets];for(NSPanel *p in self.panels.allValues){p.ignoresMouseEvents=YES;[p orderOut:nil];}[self.panels removeAllObjects];}
@end
