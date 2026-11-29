#import "SZOverlay.h"
#import <math.h>
@interface SZLineView:NSView
@property(nonatomic,copy) NSArray<NSValue *> *rects;
@property CGFloat scale;
@end
@implementation SZLineView
- (void)drawRect:(NSRect)dirty{
 BOOL dark=[[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
 NSColor *color=dark?[NSColor.whiteColor colorWithAlphaComponent:.12]:[NSColor.blackColor colorWithAlphaComponent:.10];[color setFill];
 CGFloat pixel=1/MAX(1,self.scale);
 // Draw only internal edges on the gap centerline; deduplicate shared segments by using right/bottom edges.
 for(NSValue *value in self.rects){NSRect r=value.rectValue;
 if(NSMaxX(r)<NSWidth(self.bounds)-.5){CGFloat x=floor((NSMaxX(r)+1)*self.scale)/self.scale;NSRectFill(NSMakeRect(x,NSMinY(r),pixel,NSHeight(r)));}
 if(NSMinY(r)>.5){CGFloat y=floor((NSMinY(r)-1)*self.scale)/self.scale;NSRectFill(NSMakeRect(NSMinX(r),y,NSWidth(r),pixel));}
 }
}
- (void)viewDidChangeEffectiveAppearance{[super viewDidChangeEffectiveAppearance];self.needsDisplay=YES;}
@end
@interface SZPreviewView:NSView
@end
@implementation SZPreviewView
- (void)drawRect:(NSRect)dirty{
 NSRect r=NSInsetRect(self.bounds,1,1);
 NSBezierPath *path=[NSBezierPath bezierPathWithRoundedRect:r xRadius:7 yRadius:7];
 [[NSColor.controlAccentColor colorWithAlphaComponent:.08] setFill];[path fill];
 [[NSColor.controlAccentColor colorWithAlphaComponent:.35] setStroke];path.lineWidth=2;[path stroke];
}
@end
@interface SZOverlay ()
@property(nonatomic,strong) NSMutableArray<NSPanel *> *panels;
@property(nonatomic,strong) NSPanel *preview;
@end
@implementation SZOverlay
- (instancetype)init{if((self=[super init]))_panels=[NSMutableArray array];return self;}
- (void)showScreen:(NSScreen *)screen zones:(NSDictionary *)zones{
 if(zones.count<2)return;NSRect f=screen.visibleFrame;
 NSPanel *p=[[NSPanel alloc]initWithContentRect:f styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
 p.opaque=NO;p.backgroundColor=NSColor.clearColor;p.hasShadow=NO;p.ignoresMouseEvents=YES;p.hidesOnDeactivate=NO;p.level=NSFloatingWindowLevel;
 p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
 SZLineView *v=[[SZLineView alloc]initWithFrame:NSMakeRect(0,0,f.size.width,f.size.height)];v.scale=screen.backingScaleFactor;NSMutableArray *rs=[NSMutableArray array];
 for(NSValue *value in zones.allValues){NSRect r=value.rectValue;r.origin.x-=f.origin.x;r.origin.y-=f.origin.y;[rs addObject:[NSValue valueWithRect:r]];}v.rects=rs;p.contentView=v;
 [self.panels addObject:p];[p orderFrontRegardless];
}
- (void)showPreview:(NSRect)rect{
 if(self.preview&&NSEqualRects(self.preview.frame,rect))return;
 if(!self.preview){
  NSPanel *p=[[NSPanel alloc]initWithContentRect:rect styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
  p.opaque=NO;p.backgroundColor=NSColor.clearColor;p.hasShadow=NO;p.ignoresMouseEvents=YES;p.hidesOnDeactivate=NO;p.level=NSFloatingWindowLevel+1;
  p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
  SZPreviewView *view=[[SZPreviewView alloc]initWithFrame:NSMakeRect(0,0,NSWidth(rect),NSHeight(rect))];view.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;p.contentView=view;self.preview=p;
 }
 [self.preview setFrame:rect display:YES];[self.preview orderFrontRegardless];
}
- (void)hidePreview{[self.preview orderOut:nil];self.preview=nil;}
- (void)clear{[self hidePreview];for(NSPanel *p in self.panels)[p orderOut:nil];[self.panels removeAllObjects];}
@end
