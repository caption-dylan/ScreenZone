#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <unistd.h>
#import "../Layout/SZLayout.h"
#import "../Overlay/SZOverlay.h"
#import "../Window/SZWindowManager.h"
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
@end
@implementation SZApp
- (CGFloat)primaryTop{return NSMaxY(NSScreen.screens.firstObject.frame);}
- (void)applicationDidFinishLaunching:(NSNotification *)n{
 self.store=[SZLayoutStore new];self.overlay=[SZOverlay new];self.manager=[SZWindowManager new];self.status=self.store.warning;
 __weak SZApp *weak=self;self.manager.report=^(NSString *s){weak.status=s;weak.item.button.toolTip=s;};
 self.mouseUpMonitor=[NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseUp handler:^(NSEvent *event){[weak.manager finishMouseInteraction];}];
 self.localMouseUpMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseUp handler:^NSEvent *(NSEvent *event){[weak.manager finishMouseInteraction];return event;}];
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
 [self reload];
}
- (void)activated:(NSNotification *)n{NSRunningApplication *a=n.userInfo[NSWorkspaceApplicationKey];if(a.processIdentifier!=getpid()){self.lastPID=a.processIdentifier;[self.manager checkPID:self.lastPID];}}
- (void)terminated:(NSNotification *)n{NSRunningApplication *a=n.userInfo[NSWorkspaceApplicationKey];[self.manager removePID:a.processIdentifier];}
- (void)space:(NSNotification *)n{[self.manager checkPID:self.lastPID];}
- (void)suspend:(NSNotification *)n{self.sleeping=YES;[self.overlay clear];[self.manager setPaused:YES];}
- (void)resume:(NSNotification *)n{self.sleeping=NO;[self reload];[self.manager setPaused:self.paused];}
- (void)screenChanged:(NSNotification *)n{[self reload];}
- (void)reload{[self.overlay clear];NSMutableDictionary *all=[NSMutableDictionary dictionary];for(NSScreen *s in NSScreen.screens){NSString *key=SZDisplayKey(s);NSDictionary *root=[self.store rootForKey:key];if(!root)continue;NSDictionary *zones=SZZones(root,s.visibleFrame,s.backingScaleFactor);if(!zones){self.status=@"显示器尺寸不足，已暂停该布局";continue;}for(NSString *zone in zones)all[[NSString stringWithFormat:@"%@/%@",key,zone]]=zones[zone];if(!self.hidden&&!self.sleeping)[self.overlay showScreen:s zones:zones];}self.zones=all;[self.manager refreshZones:all primaryTop:self.primaryTop];}
- (NSMenuItem *)add:(NSMenu *)m title:(NSString *)title action:(SEL)action object:(id)obj{NSMenuItem *i=[[NSMenuItem alloc]initWithTitle:title action:action keyEquivalent:@""];i.target=self;i.representedObject=obj;[m addItem:i];return i;}
- (void)menuNeedsUpdate:(NSMenu *)menu{[menu removeAllItems];menu.autoenablesItems=NO;
 if(!AXIsProcessTrusted())[self add:menu title:@"授权辅助功能…" action:@selector(authorize:) object:nil];
 if(self.status.length){NSMenuItem *i=[self add:menu title:self.status action:nil object:nil];i.enabled=NO;}
 NSArray *names=@[@"左右二分",@"上下二分",@"三列",@"四宫格",@"主区 + 两副区"];
 for(NSScreen *s in NSScreen.screens){
 NSString *key=SZDisplayKey(s);NSMenu *sub=[NSMenu new];NSMenuItem *screen=[self add:menu title:s.localizedName action:nil object:nil];screen.submenu=sub;
 for(NSInteger i=0;i<5;i++)[self add:sub title:names[i] action:@selector(preset:) object:@[key,@(i)]];
 [self add:sub title:@"编辑分区…" action:@selector(edit:) object:key];
 [self add:sub title:@"停用此屏布局" action:@selector(disable:) object:key];
 }
 [menu addItem:NSMenuItem.separatorItem];
 NSMenu *target=[NSMenu new];NSMenuItem *assign=[self add:menu title:@"将当前窗口放入区域" action:nil object:nil];assign.submenu=target;
 NSArray *keys=[self.zones.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){NSRect x=self.zones[a].rectValue,y=self.zones[b].rectValue;if(NSMinX(x)!=NSMinX(y))return NSMinX(x)<NSMinX(y)?NSOrderedAscending:NSOrderedDescending;return NSMaxY(x)>NSMaxY(y)?NSOrderedAscending:NSMaxY(x)<NSMaxY(y)?NSOrderedDescending:[a compare:b];}];
 NSInteger index=1;for(NSString *k in keys){NSRect r=self.zones[k].rectValue;NSMenuItem *i=[self add:target title:[NSString stringWithFormat:@"区域 %ld · %.0f × %.0f pt · (%.0f, %.0f)",(long)index++,r.size.width,r.size.height,r.origin.x,r.origin.y] action:@selector(assign:) object:k];i.enabled=!self.paused&&AXIsProcessTrusted();}
 [self add:menu title:@"区域最大化" action:@selector(maximize:) object:nil].enabled=AXIsProcessTrusted()&&!self.paused;
 [self add:menu title:@"解除当前窗口绑定" action:@selector(unbind:) object:nil].enabled=AXIsProcessTrusted();
 [self add:menu title:self.paused?@"恢复管理":@"暂停管理" action:@selector(togglePause:) object:nil];
 [self add:menu title:self.hidden?@"显示分割线":@"隐藏分割线" action:@selector(toggleLines:) object:nil];
 [self add:menu title:@"刷新显示器及窗口" action:@selector(refresh:) object:nil];
 [menu addItem:NSMenuItem.separatorItem];[self add:menu title:@"退出 ScreenZone" action:@selector(quit:) object:nil];
}
- (void)authorize:(id)sender{AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});}
- (NSScreen *)screenFor:(NSString *)key{for(NSScreen *s in NSScreen.screens)if([SZDisplayKey(s) isEqual:key])return s;return nil;}
- (BOOL)save:(NSDictionary *)root key:(NSString *)key{NSScreen *s=[self screenFor:key];if(root&&(!s||!SZZones(root,s.visibleFrame,s.backingScaleFactor))){self.status=@"分区不能小于 160 × 120 pt";return NO;}
 NSError *err=nil;if(![self.store saveRoot:root key:key error:&err]){self.status=err.localizedDescription;return NO;}self.status=@"布局已保存";NSDictionary *remaining=root?SZZones(root,s.visibleFrame,s.backingScaleFactor):@{};NSMutableSet *keep=[NSMutableSet set];for(NSString *z in remaining)[keep addObject:[NSString stringWithFormat:@"%@/%@",key,z]];[self.manager removeDeletedZonesForDisplay:key keeping:keep];[self reload];return YES;}
- (void)preset:(NSMenuItem *)i{NSArray *args=i.representedObject;[self save:SZPreset([args[1] integerValue]) key:args[0]];}
- (void)disable:(NSMenuItem *)i{[self save:nil key:i.representedObject];}
- (void)edit:(NSMenuItem *)item{
 NSString *key=item.representedObject;NSScreen *s=[self screenFor:key];if(!s)return;
 NSDictionary *draft=[self.store rootForKey:key]?:SZPreset(0);
 // Native transactional editor; no window changes until Save.
 for(;;){NSDictionary *zones=SZZones(draft,s.visibleFrame,s.backingScaleFactor);if(!zones)return;
 NSArray *ids=[zones.allKeys sortedArrayUsingSelector:@selector(compare:)];NSPopUpButton *choice=[[NSPopUpButton alloc]initWithFrame:NSMakeRect(0,0,330,28) pullsDown:NO];
 for(NSString *z in ids){NSRect r=[zones[z] rectValue];[choice addItemWithTitle:[NSString stringWithFormat:@"%.0f × %.0f pt  (%.0f, %.0f)",r.size.width,r.size.height,r.origin.x,r.origin.y]];}
 NSPopUpButton *operation=[[NSPopUpButton alloc]initWithFrame:NSMakeRect(0,36,330,28) pullsDown:NO];[operation addItemsWithTitles:@[@"左右分割",@"上下分割",@"合并同级叶区",@"父分割比例 30%",@"父分割比例 50%",@"父分割比例 70%"]];
 NSView *view=[[NSView alloc]initWithFrame:NSMakeRect(0,0,330,68)];[view addSubview:choice];[view addSubview:operation];
 NSAlert *alert=[NSAlert new];alert.messageText=@"编辑分区";alert.informativeText=@"选择分区及操作。仅保存时生效，取消丢弃所有草稿。";alert.accessoryView=view;[alert addButtonWithTitle:@"保存"];[alert addButtonWithTitle:@"取消"];[alert addButtonWithTitle:@"应用到草稿"];
 NSModalResponse response=[alert runModal];if(response==NSAlertSecondButtonReturn)return;if(response==NSAlertFirstButtonReturn){[self save:draft key:key];return;}
 NSInteger op=operation.indexOfSelectedItem;NSArray *actions=@[@"x",@"y",@"merge",@"ratio",@"ratio",@"ratio"];double ratio=op==3?.3:op==5?.7:.5;
 NSDictionary *next=SZEdit(draft,ids[choice.indexOfSelectedItem],actions[op],ratio);if(SZZones(next,s.visibleFrame,s.backingScaleFactor))draft=next;else{NSAlert *warning=[NSAlert new];warning.messageText=@"分区尺寸不足或超过布局限制";[warning runModal];}
 }
}
- (void)assign:(NSMenuItem *)i{NSValue *v=self.zones[i.representedObject];if(v)[self.manager bindPID:self.lastPID zone:i.representedObject frame:v.rectValue primaryTop:self.primaryTop];}
- (void)maximize:(id)sender{[self.manager maximizePID:self.lastPID];}
- (void)unbind:(id)sender{[self.manager unbindPID:self.lastPID];}
- (void)togglePause:(id)sender{self.paused=!self.paused;[self.manager setPaused:self.paused||self.sleeping];}
- (void)toggleLines:(id)sender{self.hidden=!self.hidden;[NSUserDefaults.standardUserDefaults setBool:self.hidden forKey:@"hideLines"];[self reload];}
- (void)refresh:(id)sender{[self reload];[self.manager checkPID:self.lastPID];}
- (void)quit:(id)sender{[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)n{if(self.mouseUpMonitor)[NSEvent removeMonitor:self.mouseUpMonitor];if(self.localMouseUpMonitor)[NSEvent removeMonitor:self.localMouseUpMonitor];[self.overlay clear];[NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];[NSNotificationCenter.defaultCenter removeObserver:self];}
@end
int main(int argc,const char *argv[]){@autoreleasepool{NSApplication *app=NSApplication.sharedApplication;__attribute__((objc_precise_lifetime)) SZApp *delegate=[SZApp new];app.delegate=delegate;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];[app run];}return 0;}
