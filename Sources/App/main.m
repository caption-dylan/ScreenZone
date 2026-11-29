#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <unistd.h>
#import <math.h>
#import "../Layout/SZLayout.h"
#import "../Overlay/SZOverlay.h"
#import "../Window/SZWindowManager.h"
// The editor uses logical screen points in top-left coordinates, scaled to a native preview.
static NSDictionary *SZChangeRatio(NSDictionary *node,NSString *identifier,double ratio){
 if([node[@"kind"] isEqual:@"leaf"])return node;
 NSMutableDictionary *copy=[node mutableCopy];
 if([node[@"id"] isEqual:identifier])copy[@"ratio"]=@(ratio);
 else{copy[@"first"]=SZChangeRatio(node[@"first"],identifier,ratio);copy[@"second"]=SZChangeRatio(node[@"second"],identifier,ratio);}
 return copy;
}
@interface SZLayoutCanvas:NSView
@property(nonatomic,copy) NSDictionary *draft;
@property(nonatomic) NSRect screenFrame;
@property(nonatomic) CGFloat screenScale;
@property(nonatomic,copy) NSString *selectedID;
@property(nonatomic,copy) NSDictionary *dragHandle;
@property(nonatomic) NSPoint dragStart;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *handles;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *leaves;
@property(nonatomic,copy) void(^selectionChanged)(void);
@property(nonatomic,copy) void(^layoutChanged)(NSDictionary *draft);
@property(nonatomic,copy) void(^cancelEditing)(void);
@property(nonatomic) BOOL desktopMode;
- (void)splitHorizontal:(id)sender;
- (void)splitVertical:(id)sender;
- (void)merge:(id)sender;
@end
@implementation SZLayoutCanvas
- (BOOL)isFlipped{return YES;}
- (BOOL)mouseDownCanMoveWindow{return NO;}
- (BOOL)acceptsFirstResponder{return YES;}
- (void)cancelOperation:(id)sender{if(self.cancelEditing)self.cancelEditing();else [super cancelOperation:sender];}
- (BOOL)acceptsFirstMouse:(NSEvent *)event{return YES;}
- (CGFloat)previewScale{if(self.desktopMode)return 1;return MIN((NSWidth(self.bounds)-16)/MAX(1,NSWidth(self.screenFrame)),(NSHeight(self.bounds)-16)/MAX(1,NSHeight(self.screenFrame)));}
- (NSRect)previewRect{CGFloat k=self.previewScale;CGFloat w=NSWidth(self.screenFrame)*k,h=NSHeight(self.screenFrame)*k;return NSMakeRect((NSWidth(self.bounds)-w)/2,(NSHeight(self.bounds)-h)/2,w,h);}
- (NSRect)map:(SZRect)r{NSRect p=self.previewRect;CGFloat k=self.previewScale;return NSMakeRect(p.origin.x+(r.x-NSMinX(self.screenFrame))*k,p.origin.y+r.y*k,r.w*k,r.h*k);}
- (void)walk:(NSDictionary *)node rect:(SZRect)r{
 NSRect p=[self map:r];
 if([node[@"kind"] isEqual:@"leaf"]){[self.leaves addObject:@{@"id":node[@"id"],@"rect":[NSValue valueWithRect:p],@"size":[NSValue valueWithSize:NSMakeSize(r.w,r.h)]}];return;}
 BOOL vertical=[node[@"axis"] isEqual:@"y"];double ratio=[node[@"ratio"] doubleValue];SZRect a,b;
 if(!SZSplit(r,vertical,ratio,2,self.screenScale,&a,&b))return;
 NSRect ar=[self map:a],br=[self map:b];
 CGFloat coordinate=vertical?(NSMaxY(ar)+NSMinY(br))/2:(NSMaxX(ar)+NSMinX(br))/2;
 NSRect hit=vertical?NSMakeRect(NSMinX(p),coordinate-6,NSWidth(p),12):NSMakeRect(coordinate-6,NSMinY(p),12,NSHeight(p));
 [self.handles addObject:@{@"id":node[@"id"],@"vertical":@(vertical),@"ratio":@(ratio),@"length":@(vertical?r.h:r.w),@"hit":[NSValue valueWithRect:hit],@"coordinate":@(coordinate)}];
 [self walk:node[@"first"] rect:a];[self walk:node[@"second"] rect:b];
}
- (void)rebuild{
 self.handles=[NSMutableArray array];self.leaves=[NSMutableArray array];
 if(self.draft&&self.previewScale>0)[self walk:self.draft rect:(SZRect){NSMinX(self.screenFrame),0,NSWidth(self.screenFrame),NSHeight(self.screenFrame)}];
 BOOL found=NO;for(NSDictionary *leaf in self.leaves)if([leaf[@"id"] isEqual:self.selectedID])found=YES;
 if(!found)self.selectedID=self.leaves.firstObject[@"id"];
}
- (void)drawRect:(NSRect)dirty{
 [self rebuild];
 if(!self.desktopMode){[NSColor.windowBackgroundColor setFill];NSRectFill(self.bounds);[NSColor.separatorColor setStroke];[[NSBezierPath bezierPathWithRect:self.previewRect] stroke];}else{[[NSColor clearColor] setFill];NSRectFillUsingOperation(dirty,NSCompositingOperationCopy);}
 NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.labelColor};
 NSUInteger index=1;
 for(NSDictionary *leaf in self.leaves){
  if(self.desktopMode)break;
  NSRect p=[leaf[@"rect"] rectValue];BOOL selected=[leaf[@"id"] isEqual:self.selectedID];
  NSColor *fill=selected?[NSColor.controlAccentColor colorWithAlphaComponent:.18]:[NSColor.controlAccentColor colorWithAlphaComponent:.045];
  [fill setFill];NSRectFill(NSInsetRect(p,1,1));
  if(selected){[NSColor.controlAccentColor setStroke];NSBezierPath *outline=[NSBezierPath bezierPathWithRect:NSInsetRect(p,1,1)];outline.lineWidth=1.5;[outline stroke];}
  NSSize size=[leaf[@"size"] sizeValue];NSString *label=[NSString stringWithFormat:@"%lu · %.0f × %.0f",(unsigned long)index++,size.width,size.height];NSSize text=[label sizeWithAttributes:attrs];
  if(text.width+8<NSWidth(p)&&text.height+8<NSHeight(p))[label drawAtPoint:NSMakePoint(NSMidX(p)-text.width/2,NSMidY(p)-text.height/2) withAttributes:attrs];
 }
 for(NSDictionary *handle in self.handles){NSRect hit=[handle[@"hit"] rectValue];BOOL vertical=[handle[@"vertical"] boolValue];CGFloat c=[handle[@"coordinate"] doubleValue];
  NSRect line=vertical?NSMakeRect(NSMinX(hit),c-.75,NSWidth(hit),1.5):NSMakeRect(c-.75,NSMinY(hit),1.5,NSHeight(hit));
  if(self.desktopMode){[[NSColor.controlAccentColor colorWithAlphaComponent:.75] setFill];}else [NSColor.separatorColor setFill];NSRectFill(line);
  NSRect grip=vertical?NSMakeRect(NSMidX(hit)-12,c-3,24,6):NSMakeRect(c-3,NSMidY(hit)-12,6,24);
  if(self.desktopMode)[NSColor.controlAccentColor setFill];else [[NSColor.secondaryLabelColor colorWithAlphaComponent:.7] setFill];[[NSBezierPath bezierPathWithRoundedRect:grip xRadius:3 yRadius:3] fill];
 }
}
- (void)resetCursorRects{[super resetCursorRects];[self rebuild];for(NSDictionary *h in self.handles){NSCursor *c=[h[@"vertical"] boolValue]?NSCursor.resizeUpDownCursor:NSCursor.resizeLeftRightCursor;[self addCursorRect:[h[@"hit"] rectValue] cursor:c];}}
- (void)mouseDown:(NSEvent *)event{
 [self rebuild];NSPoint p=[self convertPoint:event.locationInWindow fromView:nil];
 // Nested divider wins at T intersections.
 for(NSDictionary *h in self.handles.reverseObjectEnumerator)if(NSPointInRect(p,[h[@"hit"] rectValue])){self.dragHandle=h;self.dragStart=p;return;}
 for(NSDictionary *leaf in self.leaves)if(NSPointInRect(p,[leaf[@"rect"] rectValue])){self.selectedID=leaf[@"id"];self.needsDisplay=YES;if(self.selectionChanged)self.selectionChanged();return;}
}
- (void)mouseDragged:(NSEvent *)event{
 if(!self.dragHandle)return;
 NSPoint p=[self convertPoint:event.locationInWindow fromView:nil];BOOL vertical=[self.dragHandle[@"vertical"] boolValue];
 double length=[self.dragHandle[@"length"] doubleValue]-2,k=self.previewScale;
 if(length<=0||k<=0)return;
 double initial=[self.dragHandle[@"ratio"] doubleValue],delta=(vertical?p.y-self.dragStart.y:p.x-self.dragStart.x)/k/length;
 double wanted=MAX(.001,MIN(.999,initial+delta));
 NSString *identifier=self.dragHandle[@"id"];NSDictionary *candidate=SZChangeRatio(self.draft,identifier,wanted);
 if(!SZZones(candidate,self.screenFrame,self.screenScale)){
  // Stop at the furthest valid point, preserving all descendant minimum sizes.
  double good=initial,bad=wanted;
  for(int i=0;i<18;i++){double mid=(good+bad)/2;NSDictionary *attempt=SZChangeRatio(self.draft,identifier,mid);if(SZZones(attempt,self.screenFrame,self.screenScale))good=mid;else bad=mid;}
  candidate=SZChangeRatio(self.draft,identifier,good);
 }
 if(SZZones(candidate,self.screenFrame,self.screenScale)&&![candidate isEqual:self.draft]){self.draft=candidate;self.needsDisplay=YES;if(self.layoutChanged)self.layoutChanged(candidate);}
}
- (void)mouseUp:(NSEvent *)event{self.dragHandle=nil;[self.window invalidateCursorRectsForView:self];}
- (void)performEdit:(NSString *)action{
 if(!self.selectedID)return;
 NSDictionary *candidate=SZEdit(self.draft,self.selectedID,action,.5);
 if(candidate==self.draft||!SZZones(candidate,self.screenFrame,self.screenScale)){NSBeep();return;}
 self.draft=candidate;[self rebuild];self.needsDisplay=YES;[self.window invalidateCursorRectsForView:self];if(self.selectionChanged)self.selectionChanged();if(self.layoutChanged)self.layoutChanged(candidate);
}
- (void)splitHorizontal:(id)sender{[self performEdit:@"x"];}
- (void)splitVertical:(id)sender{[self performEdit:@"y"];}
- (void)merge:(id)sender{[self performEdit:@"merge"];}
@end

@interface SZLivePanel:NSPanel
@end
@implementation SZLivePanel
- (BOOL)canBecomeKeyWindow{return YES;}
- (BOOL)canBecomeMainWindow{return NO;}
@end

@interface SZApp : NSObject<NSApplicationDelegate,NSMenuDelegate>
@property(nonatomic,strong) NSStatusItem *item;
@property(nonatomic,strong) SZLayoutStore *store;
@property(nonatomic,strong) SZOverlay *overlay;
@property(nonatomic,strong) SZWindowManager *manager;
@property(nonatomic,strong) NSDictionary<NSString *,NSValue *> *zones;
@property pid_t lastPID;
@property BOOL paused,hidden,sleeping;
@property(nonatomic,strong) NSString *status;
@property(nonatomic,strong) id mouseUpMonitor,localMouseUpMonitor;
@property(nonatomic) BOOL autoSnap,autoReassign,maximizeOnPlacement,trackingDrag,samplePending,zoomClick;
@property(nonatomic) BOOL directDivider;
@property(nonatomic,assign) CFMachPortRef zoomTap;
@property(nonatomic,assign) CFRunLoopSourceRef zoomTapSource;
@property(nonatomic) BOOL suppressZoomUp;
@property(nonatomic,strong) id preparedZoom,pressedZoom;
@property(nonatomic) NSUInteger zoomPrepareToken;
@property(nonatomic) pid_t preparedZoomPID;
@property(nonatomic) NSPoint preparedZoomPoint;
@property(nonatomic,copy) NSDictionary *directHandle;
@property(nonatomic) NSPoint directStart;
@property(nonatomic) NSUInteger dragToken;
@property(nonatomic) NSTimeInterval lastDragSample;
@property(nonatomic) BOOL permissionKnown,permissionGranted,layoutEditing;
@property(nonatomic,strong) NSTimer *permissionTimer;
@property(nonatomic) NSTimeInterval permissionDeadline;
@property(nonatomic,strong) SZLivePanel *livePanel;
@property(nonatomic,strong) SZLayoutCanvas *liveCanvas;
@property(nonatomic,copy) NSString *liveKey;
@property(nonatomic) NSUInteger layoutToken;
- (void)updatePermission;
- (void)installGlobalMouseMonitor;
- (void)watchPermission;
- (void)finishLayoutEditingSaving:(BOOL)save;
- (void)cancelLayoutEditing;
- (void)handleMouse:(NSEvent *)event;
- (void)cancelTracking;
- (void)installZoomTap;
- (void)removeZoomTap;
- (CGEventRef)handleZoomTap:(CGEventType)type event:(CGEventRef)event;
- (BOOL)handleDivider:(NSString *)display divider:(NSString *)divider phase:(NSInteger)phase point:(NSPoint)point;
@end
static CGEventRef SZZoomTapCallback(CGEventTapProxy proxy,CGEventType type,CGEventRef event,void *context){
 SZApp *app=(__bridge SZApp *)context;return [app handleZoomTap:type event:event];
}
@implementation SZApp
- (CGFloat)primaryTop{return NSMaxY(NSScreen.screens.firstObject.frame);}
- (void)applicationDidFinishLaunching:(NSNotification *)n{
 self.store=[SZLayoutStore new];self.overlay=[SZOverlay new];self.manager=[SZWindowManager new];self.status=self.store.warning;
 __weak SZApp *weak=self;self.manager.report=^(NSString *s){weak.status=s;weak.item.button.toolTip=s;};
 self.autoSnap=![NSUserDefaults.standardUserDefaults boolForKey:@"disableAutoSnap"];[self.manager setAutoSnapEnabled:self.autoSnap];
 self.autoReassign=![NSUserDefaults.standardUserDefaults boolForKey:@"disableAutoReassign"];[self.manager setAutoReassign:self.autoReassign];
 self.maximizeOnPlacement=![NSUserDefaults.standardUserDefaults boolForKey:@"disableMaximizeOnPlacement"];[self.manager setMaximizeOnPlacement:self.maximizeOnPlacement];
 self.overlay.dividerGesture=^BOOL(NSString *display,NSString *divider,NSInteger phase,NSPoint point){return [weak handleDivider:display divider:divider phase:phase point:point];};
 self.localMouseUpMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown|NSEventMaskLeftMouseUp handler:^NSEvent *(NSEvent *event){[weak cancelTracking];if(event.type==NSEventTypeLeftMouseUp)[weak.manager finishMouseInteraction];return event;}];
 self.lastPID=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
 self.hidden=[NSUserDefaults.standardUserDefaults boolForKey:@"hideLines"];
 self.item=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
 NSImage *icon=[NSImage imageWithSystemSymbolName:@"rectangle.split.2x2" accessibilityDescription:@"ScreenZone"];icon.template=YES;self.item.button.image=icon;self.item.button.toolTip=@"ScreenZone";
 self.item.menu=[NSMenu new];self.item.menu.delegate=self;
 NSNotificationCenter *workspace=NSWorkspace.sharedWorkspace.notificationCenter;
 [workspace addObserver:self selector:@selector(activated:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
 [workspace addObserver:self selector:@selector(terminated:) name:NSWorkspaceDidTerminateApplicationNotification object:nil];
 [workspace addObserver:self selector:@selector(space:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
 [workspace addObserver:self selector:@selector(suspend:) name:NSWorkspaceWillSleepNotification object:nil];
 [workspace addObserver:self selector:@selector(resume:) name:NSWorkspaceDidWakeNotification object:nil];
 [workspace addObserver:self selector:@selector(suspend:) name:NSWorkspaceSessionDidResignActiveNotification object:nil];
 [workspace addObserver:self selector:@selector(resume:) name:NSWorkspaceSessionDidBecomeActiveNotification object:nil];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(screenChanged:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
 [self reload];[self updatePermission];if(!self.permissionGranted)[self watchPermission];
}
- (void)installGlobalMouseMonitor{
 if(self.mouseUpMonitor){[NSEvent removeMonitor:self.mouseUpMonitor];self.mouseUpMonitor=nil;}
 if(!self.permissionGranted)return;
 NSEventMask mask=NSEventMaskLeftMouseDown|NSEventMaskLeftMouseDragged|NSEventMaskLeftMouseUp;
 __weak SZApp *weak=self;
 self.mouseUpMonitor=[NSEvent addGlobalMonitorForEventsMatchingMask:mask handler:^(NSEvent *event){[weak handleMouse:event];}];
}
- (void)removeZoomTap{
 self.zoomPrepareToken++;self.preparedZoom=nil;self.pressedZoom=nil;self.suppressZoomUp=NO;
 if(self.zoomTapSource){CFRunLoopRemoveSource(CFRunLoopGetMain(),self.zoomTapSource,kCFRunLoopCommonModes);CFRelease(self.zoomTapSource);self.zoomTapSource=NULL;}
 if(self.zoomTap){CGEventTapEnable(self.zoomTap,false);CFMachPortInvalidate(self.zoomTap);CFRelease(self.zoomTap);self.zoomTap=NULL;}
}
- (void)installZoomTap{
 if(self.zoomTap||!self.permissionGranted)return;
 CGEventMask mask=CGEventMaskBit(kCGEventLeftMouseDown)|CGEventMaskBit(kCGEventLeftMouseUp)|CGEventMaskBit(kCGEventLeftMouseDragged);
 CFMachPortRef tap=CGEventTapCreate(kCGSessionEventTap,kCGHeadInsertEventTap,kCGEventTapOptionDefault,mask,SZZoomTapCallback,(__bridge void *)self);
 if(!tap)return;
 CFRunLoopSourceRef source=CFMachPortCreateRunLoopSource(kCFAllocatorDefault,tap,0);
 if(!source){CFRelease(tap);return;}
 self.zoomTap=tap;self.zoomTapSource=source;
 CFRunLoopAddSource(CFRunLoopGetMain(),source,kCFRunLoopCommonModes);CGEventTapEnable(tap,true);
}
- (CGEventRef)handleZoomTap:(CGEventType)type event:(CGEventRef)event{
 if(type==kCGEventTapDisabledByTimeout||type==kCGEventTapDisabledByUserInput){
  self.suppressZoomUp=NO;self.pressedZoom=nil;self.preparedZoom=nil;self.zoomPrepareToken++;
  if(self.zoomTap&&self.permissionGranted)CGEventTapEnable(self.zoomTap,true);return event;
 }
 if(self.suppressZoomUp){
  if(type==kCGEventLeftMouseDragged)return NULL;
  if(type==kCGEventLeftMouseUp){
   id candidate=self.pressedZoom;self.pressedZoom=nil;self.suppressZoomUp=NO;
   if(candidate&&!self.paused&&!self.sleeping&&!self.layoutEditing)[self.manager performZoneZoom:candidate];
   return NULL;
  }
 }
 if(type==kCGEventLeftMouseDragged){self.zoomPrepareToken++;self.preparedZoom=nil;return event;}
 if(type!=kCGEventLeftMouseDown)return event;
 if(!self.permissionGranted||self.paused||self.sleeping||self.layoutEditing||!self.zones.count)return event;
 NSString *action=[NSUserDefaults.standardUserDefaults stringForKey:@"AppleActionOnDoubleClick"];
 if(action.length&&([action caseInsensitiveCompare:@"Minimize"]==NSOrderedSame||[action caseInsensitiveCompare:@"None"]==NSOrderedSame))return event;
 // Respect modified clicks (including Option) and leave controls/document text alone.
 CGEventFlags flags=CGEventGetFlags(event);
 if(flags&(kCGEventFlagMaskCommand|kCGEventFlagMaskControl|kCGEventFlagMaskAlternate|kCGEventFlagMaskShift))return event;
 pid_t pid=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
 if(pid<=0||pid==getpid())return event;
 CGPoint p=CGEventGetLocation(event);NSPoint point=NSMakePoint(p.x,p.y);
 int64_t clicks=CGEventGetIntegerValueField(event,kCGMouseEventClickState);
 if(clicks==1){
  self.preparedZoom=nil;self.preparedZoomPID=pid;self.preparedZoomPoint=point;
  NSUInteger token=++self.zoomPrepareToken;__weak SZApp *weak=self;
  [self.manager prepareZoneZoomAt:point pid:pid completion:^(id candidate){SZApp *app=weak;if(app&&app.zoomPrepareToken==token)app.preparedZoom=candidate;}];
  return event;
 }
 if(clicks!=2)return event;
 id candidate=nil;
 if(self.preparedZoomPID==pid&&hypot(point.x-self.preparedZoomPoint.x,point.y-self.preparedZoomPoint.y)<=5)candidate=self.preparedZoom;
 self.preparedZoom=nil;self.zoomPrepareToken++;
 if(!candidate)candidate=[self.manager zoneZoomCandidateAt:point pid:pid];
 if(!candidate)return event;
 // Consume the complete second click pair before AppKit receives it.
 self.pressedZoom=candidate;self.suppressZoomUp=YES;[self cancelTracking];
 return NULL;
}
- (void)updatePermission{
 BOOL granted=AXIsProcessTrusted();
 BOOL changed=!self.permissionKnown||self.permissionGranted!=granted;
 self.permissionKnown=YES;self.permissionGranted=granted;
 if(changed){
  [self cancelTracking];[self installGlobalMouseMonitor];if(granted)[self installZoomTap];else[self removeZoomTap];[self.manager permissionChanged];
  if(granted){self.status=@"辅助功能已授权，窗口管理可用";[self.manager checkPID:self.lastPID];}
  else{self.status=@"辅助功能未授权";if(self.layoutEditing)[self cancelLayoutEditing];}
  self.item.button.toolTip=self.status;
 }else if(granted){if(!self.mouseUpMonitor)[self installGlobalMouseMonitor];if(!self.zoomTap)[self installZoomTap];}
 if(granted&&self.permissionTimer){[self.permissionTimer invalidate];self.permissionTimer=nil;}
}
- (void)permissionTick:(NSTimer *)timer{
 [self updatePermission];
 if(self.permissionTimer&&NSProcessInfo.processInfo.systemUptime>=self.permissionDeadline){[self.permissionTimer invalidate];self.permissionTimer=nil;}
}
- (void)watchPermission{
 [self.permissionTimer invalidate];self.permissionTimer=nil;
 if(self.permissionGranted)return;
 self.permissionDeadline=NSProcessInfo.processInfo.systemUptime+120;
 self.permissionTimer=[NSTimer timerWithTimeInterval:1 target:self selector:@selector(permissionTick:) userInfo:nil repeats:YES];
 self.permissionTimer.tolerance=.2;[NSRunLoop.mainRunLoop addTimer:self.permissionTimer forMode:NSRunLoopCommonModes];
}
- (void)cancelTracking{
 self.trackingDrag=NO;self.samplePending=NO;self.zoomClick=NO;self.dragToken++;
 [self.overlay hidePreview];[self.manager cancelDrag];[self.manager cancelZoomVerification];
}
- (NSPoint)quartzPoint:(NSEvent *)event{
 CGEventRef cg=event.CGEvent;if(cg){CGPoint p=CGEventGetLocation(cg);return NSMakePoint(p.x,p.y);}
 NSPoint p=NSEvent.mouseLocation;return NSMakePoint(p.x,self.primaryTop-p.y);
}
- (void)handleMouse:(NSEvent *)event{
 if(event.type==NSEventTypeLeftMouseDown){
  [self cancelTracking];
  if(self.layoutEditing||self.paused||self.sleeping||!self.zones.count||!self.permissionGranted||!AXIsProcessTrusted())return;
  // Do not interpret the second click of a title-bar Zoom as a drag.
  if(event.clickCount>=2){self.zoomClick=YES;return;}
  // Even when auto-bind is disabled, track cross-display escape of existing bindings.
  self.trackingDrag=YES;self.lastDragSample=0;
  [self.manager beginDragAt:[self quartzPoint:event] fallbackPID:NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier token:self.dragToken];return;
 }
 if(event.type==NSEventTypeLeftMouseUp){
  BOOL active=self.trackingDrag;NSUInteger token=self.dragToken;
  BOOL zoom=self.zoomClick||(!active&&event.clickCount>=2);
  self.trackingDrag=NO;self.samplePending=NO;self.zoomClick=NO;self.dragToken++;[self.overlay hidePreview];
  if(zoom&&!self.layoutEditing&&!self.paused&&!self.sleeping&&self.permissionGranted&&self.zones.count){
   [self.manager verifyNativeZoomPID:NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier];return;
  }
  if(active)[self.manager endDragAt:[self quartzPoint:event] option:(event.modifierFlags&NSEventModifierFlagOption)!=0 token:token];
  else [self.manager finishMouseInteraction];return;
 }
 if(!self.trackingDrag)return;
 if(!AXIsProcessTrusted()){[self cancelTracking];return;}
 // At most one in-flight AX sample and at most 20 samples per second.
 if(self.samplePending||event.timestamp-self.lastDragSample<.05)return;
 self.samplePending=YES;self.lastDragSample=event.timestamp;NSUInteger token=self.dragToken;
 __weak SZApp *weak=self;
 [self.manager sampleDragAt:[self quartzPoint:event] option:(event.modifierFlags&NSEventModifierFlagOption)!=0 token:token completion:^(NSString *zone){
  SZApp *app=weak;if(!app||!app.trackingDrag||app.dragToken!=token)return;app.samplePending=NO;
  NSValue *v=zone?app.zones[zone]:nil;if(v)[app.overlay showPreview:v.rectValue];else[app.overlay hidePreview];
 }];
}
- (void)activated:(NSNotification *)n{[self updatePermission];NSRunningApplication *a=n.userInfo[NSWorkspaceApplicationKey];if(a.processIdentifier!=getpid()){self.lastPID=a.processIdentifier;[self.manager checkPID:self.lastPID];}}
- (void)terminated:(NSNotification *)n{NSRunningApplication *a=n.userInfo[NSWorkspaceApplicationKey];[self.manager removePID:a.processIdentifier];}
- (void)space:(NSNotification *)n{[self cancelLayoutEditing];[self cancelTracking];[self.manager checkPID:self.lastPID];}
- (void)suspend:(NSNotification *)n{[self cancelLayoutEditing];self.sleeping=YES;[self cancelTracking];[self.overlay clear];[self.manager setPaused:YES];}
- (void)resume:(NSNotification *)n{self.sleeping=NO;[self updatePermission];[self reload];[self.manager setPaused:self.paused];}
- (void)screenChanged:(NSNotification *)n{[self cancelLayoutEditing];[self reload];}
- (void)reload{[self cancelTracking];[self.overlay clear];NSMutableDictionary *all=[NSMutableDictionary dictionary],*screens=[NSMutableDictionary dictionary];for(NSScreen *s in NSScreen.screens){NSString *key=SZDisplayKey(s);screens[key]=[NSValue valueWithRect:s.frame];NSDictionary *root=[self.store rootForKey:key];if(!root)continue;NSDictionary *zones=SZZones(root,s.visibleFrame,s.backingScaleFactor);if(!zones){self.status=@"显示器尺寸不足，已暂停该布局";continue;}for(NSString *zone in zones)all[[NSString stringWithFormat:@"%@/%@",key,zone]]=zones[zone];if(!self.hidden&&!self.sleeping)[self.overlay showDividersForScreen:s root:root key:key interactive:!self.paused];}self.zones=all;[self.manager refreshZones:all screens:screens primaryTop:self.primaryTop];}
- (NSMenuItem *)add:(NSMenu *)m title:(NSString *)title action:(SEL)action object:(id)obj{NSMenuItem *i=[[NSMenuItem alloc]initWithTitle:title action:action keyEquivalent:@""];i.target=self;i.representedObject=obj;[m addItem:i];return i;}
- (void)menuNeedsUpdate:(NSMenu *)menu{[self updatePermission];[menu removeAllItems];menu.autoenablesItems=NO;
 NSMenuItem *permission=[self add:menu title:self.permissionGranted?@"辅助功能：已授权":@"辅助功能：未授权" action:nil object:nil];permission.enabled=NO;
 if(!self.permissionGranted)[self add:menu title:@"授权辅助功能…" action:@selector(authorize:) object:nil];
 [self add:menu title:@"重新检测授权" action:@selector(recheckPermission:) object:nil];
 if(self.layoutEditing){
  [menu addItem:NSMenuItem.separatorItem];
  if(self.livePanel||self.directDivider){[self add:menu title:@"保存并结束实时调整" action:@selector(saveLive:) object:nil];[self add:menu title:@"取消实时调整" action:@selector(cancelLive:) object:nil];}
  return;
 }
 if(self.status.length){NSMenuItem *i=[self add:menu title:self.status action:nil object:nil];i.enabled=NO;}
 NSArray *names=@[@"左右二分",@"上下二分",@"三列",@"四宫格",@"主区 + 两副区"];
 for(NSScreen *s in NSScreen.screens){
 NSString *key=SZDisplayKey(s);NSMenu *sub=[NSMenu new];NSMenuItem *screen=[self add:menu title:s.localizedName action:nil object:nil];screen.submenu=sub;
 for(NSInteger i=0;i<5;i++)[self add:sub title:names[i] action:@selector(preset:) object:@[key,@(i)]];
 [self add:sub title:@"编辑分区…" action:@selector(edit:) object:key];
 [self add:sub title:@"实时调整分割线（桌面）" action:@selector(editLive:) object:key].enabled=[self.store rootForKey:key]!=nil;
 [self add:sub title:@"停用此屏布局" action:@selector(disable:) object:key];
 }
 [menu addItem:NSMenuItem.separatorItem];
 NSMenu *target=[NSMenu new];NSMenuItem *assign=[self add:menu title:@"将当前窗口放入区域" action:nil object:nil];assign.submenu=target;
 NSArray *keys=[self.zones.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){NSRect x=self.zones[a].rectValue,y=self.zones[b].rectValue;if(NSMinX(x)!=NSMinX(y))return NSMinX(x)<NSMinX(y)?NSOrderedAscending:NSOrderedDescending;return NSMaxY(x)>NSMaxY(y)?NSOrderedAscending:NSMaxY(x)<NSMaxY(y)?NSOrderedDescending:[a compare:b];}];
 NSInteger index=1;for(NSString *k in keys){NSRect r=self.zones[k].rectValue;NSMenuItem *i=[self add:target title:[NSString stringWithFormat:@"区域 %ld · %.0f × %.0f pt · (%.0f, %.0f)",(long)index++,r.size.width,r.size.height,r.origin.x,r.origin.y] action:@selector(assign:) object:k];i.enabled=!self.paused&&self.permissionGranted;}
 [self add:menu title:@"区域最大化" action:@selector(maximize:) object:nil].enabled=self.permissionGranted&&!self.paused;
 [self add:menu title:@"解除当前窗口绑定" action:@selector(unbind:) object:nil].enabled=self.permissionGranted;
 NSMenuItem *autoItem=[self add:menu title:@"拖入分区自动绑定" action:@selector(toggleAutoSnap:) object:nil];autoItem.state=self.autoSnap?NSControlStateValueOn:NSControlStateValueOff;
 NSMenuItem *reassign=[self add:menu title:@"拖入其他分区自动换区" action:@selector(toggleAutoReassign:) object:nil];reassign.state=self.autoReassign?NSControlStateValueOn:NSControlStateValueOff;
 NSMenuItem *fill=[self add:menu title:@"移入分区时自动最大化" action:@selector(toggleMaximizeOnPlacement:) object:nil];fill.state=self.maximizeOnPlacement?NSControlStateValueOn:NSControlStateValueOff;
 if(self.permissionGranted){BOOL active=self.zoomTap&&CGEventTapIsEnabled(self.zoomTap);NSMenuItem *zoomStatus=[self add:menu title:active?@"分区双击控制：已启用":@"分区双击拦截不可用（仅事后约束）" action:nil object:nil];zoomStatus.enabled=NO;}
 if(self.permissionGranted&&!self.mouseUpMonitor){NSMenuItem *warning=[self add:menu title:@"全局鼠标监听不可用，请使用手动分配" action:nil object:nil];warning.enabled=NO;}
 [self add:menu title:self.paused?@"恢复管理":@"暂停管理" action:@selector(togglePause:) object:nil];
 [self add:menu title:self.hidden?@"显示分割线":@"隐藏分割线" action:@selector(toggleLines:) object:nil];
 [self add:menu title:@"刷新显示器及窗口" action:@selector(refresh:) object:nil];
 [menu addItem:NSMenuItem.separatorItem];[self add:menu title:@"退出 ScreenZone" action:@selector(quit:) object:nil];
}
- (void)authorize:(id)sender{
 [self updatePermission];if(self.permissionGranted)return;
 AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
 [self updatePermission];if(!self.permissionGranted)[self watchPermission];
}
- (void)recheckPermission:(id)sender{
 [self updatePermission];
 if(self.permissionGranted){[self installGlobalMouseMonitor];[self removeZoomTap];[self installZoomTap];self.status=@"辅助功能已授权";[self.manager checkPID:self.lastPID];}
 else{self.status=@"系统尚未授予当前 ScreenZone 实例权限";[self watchPermission];}
 self.item.button.toolTip=self.status;
}
- (NSScreen *)screenFor:(NSString *)key{for(NSScreen *s in NSScreen.screens)if([SZDisplayKey(s) isEqual:key])return s;return nil;}
- (BOOL)save:(NSDictionary *)root key:(NSString *)key{NSScreen *s=[self screenFor:key];if(root&&(!s||!SZZones(root,s.visibleFrame,s.backingScaleFactor))){self.status=@"分区不能小于 160 × 120 pt";return NO;}
 NSError *err=nil;if(![self.store saveRoot:root key:key error:&err]){self.status=err.localizedDescription;return NO;}self.status=@"布局已保存";NSDictionary *remaining=root?SZZones(root,s.visibleFrame,s.backingScaleFactor):@{};NSMutableSet *keep=[NSMutableSet set];for(NSString *z in remaining)[keep addObject:[NSString stringWithFormat:@"%@/%@",key,z]];[self.manager removeDeletedZonesForDisplay:key keeping:keep];[self reload];return YES;}
- (void)preset:(NSMenuItem *)i{NSArray *args=i.representedObject;[self save:SZPreset([args[1] integerValue]) key:args[0]];}
- (void)disable:(NSMenuItem *)i{[self save:nil key:i.representedObject];}
- (NSDictionary<NSString *,NSValue *> *)combinedZonesForCanvas:(SZLayoutCanvas *)canvas key:(NSString *)key{
 NSDictionary *local=SZZones(canvas.draft,canvas.screenFrame,canvas.screenScale);if(!local)return nil;
 NSMutableDictionary *all=[self.zones mutableCopy]?:[NSMutableDictionary dictionary];NSString *prefix=[key stringByAppendingString:@"/"];
 for(NSString *existing in all.allKeys)if([existing hasPrefix:prefix])[all removeObjectForKey:existing];
 for(NSString *zone in local)all[[prefix stringByAppendingString:zone]]=local[zone];
 return all;
}
- (void)beginLayoutEditingForKey:(NSString *)key canvas:(SZLayoutCanvas *)canvas{
 [self cancelTracking];self.layoutEditing=YES;self.liveKey=key;self.liveCanvas=canvas;self.layoutToken++;
 if(!self.directDivider)[self.overlay clear];[self.manager beginLiveLayout:self.layoutToken];
 __weak SZApp *weak=self;
 canvas.layoutChanged=^(NSDictionary *draft){
  SZApp *app=weak;if(!app||!app.layoutEditing)return;
  NSDictionary *zones=[app combinedZonesForCanvas:app.liveCanvas key:app.liveKey];
  if(zones)[app.manager updateLiveLayout:app.layoutToken zones:zones primaryTop:app.primaryTop];
 };
}
- (void)finishLayoutEditingSaving:(BOOL)save{
 if(!self.layoutEditing)return;
 SZLayoutCanvas *canvas=self.liveCanvas;NSString *key=self.liveKey;NSUInteger token=self.layoutToken;
 NSDictionary *zones=[self combinedZonesForCanvas:canvas key:key];
 NSScreen *screen=[self screenFor:key];NSError *error=nil;
 BOOL commit=save&&zones&&screen&&NSEqualRects(screen.visibleFrame,canvas.screenFrame)&&[self.store saveRoot:canvas.draft key:key error:&error];
 self.layoutEditing=NO;self.directDivider=NO;self.directHandle=nil;canvas.layoutChanged=nil;canvas.cancelEditing=nil;
 [self.livePanel orderOut:nil];self.livePanel=nil;self.liveCanvas=nil;self.liveKey=nil;
 [self.manager endLiveLayout:token zones:commit?zones:self.zones primaryTop:self.primaryTop commit:commit];
 if(commit){
  NSString *prefix=[key stringByAppendingString:@"/"];NSMutableSet *keep=[NSMutableSet set];for(NSString *zone in zones)if([zone hasPrefix:prefix])[keep addObject:zone];
  [self.manager removeDeletedZonesForDisplay:key keeping:keep];self.status=@"实时布局已保存";
 }else if(save)self.status=error.localizedDescription?:@"屏幕或布局已变化，已取消编辑";
 else self.status=@"已取消布局调整";
 [self reload];
}
- (void)cancelLayoutEditing{
 if(!self.layoutEditing)return;
 if(!self.livePanel&&!self.directDivider&&NSApp.modalWindow)[NSApp abortModal];
 [self finishLayoutEditingSaving:NO];
}
- (BOOL)handleDivider:(NSString *)display divider:(NSString *)divider phase:(NSInteger)phase point:(NSPoint)point{
 if(phase==0){
  if(self.layoutEditing||self.paused||self.sleeping||self.hidden)return NO;
  NSScreen *screen=[self screenFor:display];NSDictionary *root=[self.store rootForKey:display];
  if(!screen||!root)return NO;
  NSDictionary *handle=nil;for(NSDictionary *entry in SZDividers(root,screen.visibleFrame,screen.backingScaleFactor))if([entry[@"id"] isEqual:divider]){handle=entry;break;}
  if(!handle)return NO;
  SZLayoutCanvas *canvas=[[SZLayoutCanvas alloc]initWithFrame:NSZeroRect];canvas.draft=root;canvas.screenFrame=screen.visibleFrame;canvas.screenScale=screen.backingScaleFactor;
  self.directDivider=YES;self.directHandle=handle;self.directStart=point;
  [self beginLayoutEditingForKey:display canvas:canvas];return YES;
 }
 if(!self.directDivider||!self.layoutEditing||![self.liveKey isEqual:display]||![self.directHandle[@"id"] isEqual:divider])return NO;
 SZLayoutCanvas *canvas=self.liveCanvas;NSScreen *screen=[self screenFor:display];
 if(!screen||!NSEqualRects(screen.visibleFrame,canvas.screenFrame)){[self cancelLayoutEditing];return NO;}
 BOOL horizontal=[self.directHandle[@"horizontal"] boolValue];double length=[self.directHandle[@"length"] doubleValue]-2;
 double initial=[self.directHandle[@"ratio"] doubleValue];
 if(length>0){
  double delta=horizontal?self.directStart.y-point.y:point.x-self.directStart.x;
  double wanted=MAX(.001,MIN(.999,initial+delta/length));
  NSDictionary *candidate=SZChangeRatio(canvas.draft,divider,wanted);
  if(!SZZones(candidate,canvas.screenFrame,canvas.screenScale)){
   double good=initial,bad=wanted;
   for(int i=0;i<18;i++){double mid=(good+bad)/2;NSDictionary *attempt=SZChangeRatio(canvas.draft,divider,mid);if(SZZones(attempt,canvas.screenFrame,canvas.screenScale))good=mid;else bad=mid;}
   candidate=SZChangeRatio(canvas.draft,divider,good);
  }
  if(SZZones(candidate,canvas.screenFrame,canvas.screenScale)&&![candidate isEqual:canvas.draft]){
   canvas.draft=candidate;[self.overlay showDividersForScreen:screen root:candidate key:display interactive:YES];
   if(canvas.layoutChanged)canvas.layoutChanged(candidate);
  }
 }
 if(phase==2)[self finishLayoutEditingSaving:YES];
 return YES;
}
- (void)saveLive:(id)sender{[self finishLayoutEditingSaving:YES];}
- (void)cancelLive:(id)sender{[self cancelLayoutEditing];}
- (void)editLive:(NSMenuItem *)item{
 if(self.layoutEditing)return;
 NSString *key=item.representedObject;NSScreen *screen=[self screenFor:key];NSDictionary *root=[self.store rootForKey:key];
 if(!screen||!root||!SZZones(root,screen.visibleFrame,screen.backingScaleFactor)){self.status=@"请先创建有效分区";return;}
 NSRect frame=screen.visibleFrame;
 SZLayoutCanvas *canvas=[[SZLayoutCanvas alloc]initWithFrame:NSMakeRect(0,0,NSWidth(frame),NSHeight(frame))];
 canvas.desktopMode=YES;canvas.draft=root;canvas.screenFrame=frame;canvas.screenScale=screen.backingScaleFactor;
 [self beginLayoutEditingForKey:key canvas:canvas];
 SZLivePanel *panel=[[SZLivePanel alloc]initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
 panel.opaque=NO;panel.backgroundColor=NSColor.clearColor;panel.hasShadow=NO;panel.movable=NO;panel.movableByWindowBackground=NO;panel.hidesOnDeactivate=NO;panel.level=NSFloatingWindowLevel+2;
 panel.collectionBehavior=NSWindowCollectionBehaviorMoveToActiveSpace|NSWindowCollectionBehaviorIgnoresCycle;
 panel.contentView=canvas;self.livePanel=panel;
 __weak SZApp *weak=self;canvas.cancelEditing=^{[weak cancelLayoutEditing];};
 [panel makeFirstResponder:canvas];[panel makeKeyAndOrderFront:nil];
 self.item.button.toolTip=@"实时调整：拖动蓝色分割线，菜单栏保存或取消";
}
- (void)edit:(NSMenuItem *)item{
 if(self.layoutEditing)return;
 NSString *key=item.representedObject;NSScreen *screen=[self screenFor:key];if(!screen)return;
 NSDictionary *draft=[self.store rootForKey:key]?:SZPreset(0);
 if(!SZZones(draft,screen.visibleFrame,screen.backingScaleFactor)){self.status=@"分区尺寸不足，请先选择新的布局";return;}
 NSView *container=[[NSView alloc]initWithFrame:NSMakeRect(0,0,560,350)];
 SZLayoutCanvas *canvas=[[SZLayoutCanvas alloc]initWithFrame:NSMakeRect(0,42,560,308)];
 canvas.draft=draft;canvas.screenFrame=screen.visibleFrame;canvas.screenScale=screen.backingScaleFactor;
 [container addSubview:canvas];
 NSArray *labels=@[@"左右分割",@"上下分割",@"合并同级"];
 SEL actions[]={@selector(splitHorizontal:),@selector(splitVertical:),@selector(merge:)};
 for(NSUInteger i=0;i<labels.count;i++){NSButton *button=[NSButton buttonWithTitle:labels[i] target:canvas action:actions[i]];button.frame=NSMakeRect(4+i*105,5,102,30);[container addSubview:button];}
 NSTextField *hint=[NSTextField labelWithString:@"选中区块 · 拖动分割线"];hint.frame=NSMakeRect(324,10,230,20);hint.textColor=NSColor.secondaryLabelColor;[container addSubview:hint];
 NSAlert *alert=[NSAlert new];alert.messageText=@"编辑屏幕分区";alert.informativeText=@"直接拖动分割线调整任意比例。最小区域 160 × 120 pt；保存后才应用。";alert.accessoryView=container;
 [alert addButtonWithTitle:@"保存"];NSButton *cancel=[alert addButtonWithTitle:@"取消"];cancel.keyEquivalent=@"\033";
 alert.window.movable=NO;alert.window.movableByWindowBackground=NO;
 [self beginLayoutEditingForKey:key canvas:canvas];
 NSModalResponse result=[alert runModal];[self finishLayoutEditingSaving:result==NSAlertFirstButtonReturn];
}
- (void)assign:(NSMenuItem *)i{NSValue *v=self.zones[i.representedObject];if(v)[self.manager bindPID:self.lastPID zone:i.representedObject frame:v.rectValue primaryTop:self.primaryTop];}
- (void)maximize:(id)sender{[self.manager maximizePID:self.lastPID];}
- (void)unbind:(id)sender{[self.manager unbindPID:self.lastPID];}
- (void)toggleAutoSnap:(id)sender{self.autoSnap=!self.autoSnap;[NSUserDefaults.standardUserDefaults setBool:!self.autoSnap forKey:@"disableAutoSnap"];[self.manager setAutoSnapEnabled:self.autoSnap];[self cancelTracking];}
- (void)toggleMaximizeOnPlacement:(id)sender{
 self.maximizeOnPlacement=!self.maximizeOnPlacement;
 [NSUserDefaults.standardUserDefaults setBool:!self.maximizeOnPlacement forKey:@"disableMaximizeOnPlacement"];
 [self.manager setMaximizeOnPlacement:self.maximizeOnPlacement];[self cancelTracking];
}
- (void)toggleAutoReassign:(id)sender{self.autoReassign=!self.autoReassign;[NSUserDefaults.standardUserDefaults setBool:!self.autoReassign forKey:@"disableAutoReassign"];[self.manager setAutoReassign:self.autoReassign];[self cancelTracking];}
- (void)togglePause:(id)sender{self.paused=!self.paused;[self cancelTracking];[self.manager setPaused:self.paused||self.sleeping];[self reload];}
- (void)toggleLines:(id)sender{self.hidden=!self.hidden;[NSUserDefaults.standardUserDefaults setBool:self.hidden forKey:@"hideLines"];[self reload];}
- (void)refresh:(id)sender{[self reload];[self.manager checkPID:self.lastPID];}
- (void)quit:(id)sender{[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)n{[self removeZoomTap];[self.permissionTimer invalidate];self.permissionTimer=nil;[self cancelLayoutEditing];[self cancelTracking];if(self.mouseUpMonitor)[NSEvent removeMonitor:self.mouseUpMonitor];if(self.localMouseUpMonitor)[NSEvent removeMonitor:self.localMouseUpMonitor];[self.overlay clear];[NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];[NSNotificationCenter.defaultCenter removeObserver:self];}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;__attribute__((objc_precise_lifetime)) SZApp *delegate=[SZApp new];app.delegate=delegate;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];[app run];}return 0;}
