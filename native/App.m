#import "App.h"

mfc_Model model;
mfc_DisplayFan displayFans[MAX_FANS];
Snapshot latest;
NSString *warning;
static NSStatusItem *status;
static NSPopover *popover;
static NSWindow *qaWindow;
static bool sleeping;
static bool flag(NSString *name) {
  return [NSProcessInfo.processInfo.arguments containsObject:name];
}

static Snapshot demoSnapshot(void) {
  Snapshot s = {
      .count = 2,
      .sensors = 2,
      .complete = true,
      .date = NSDate.timeIntervalSinceReferenceDate,
      .keys = {"Tp01", "Tg0f"},
      .temperatures = {64, 53},
      .fans = {{.low = 2000, .high = 6300, .rpm = 2840}, {.low = 2100, .high = 6800, .rpm = 3020}}};
  return s;
}
static bool readSnapshot(void) {
  latest = model.demo ? demoSnapshot() : snapshot();
  size_t n = MAX(0, latest.count);
  if (!mfc_sample(&model, displayFans, n, latest.fans, n, latest.temperatures, latest.sensors,
                  latest.pressure, latest.count < 0 ? -1 : latest.complete)) {
    latest.count = 0;
    return false;
  }
  return true;
}
static int probe(void) {
  if (!readSnapshot()) return 1;
  NSMutableArray *fans = [NSMutableArray array], *sensors = [NSMutableArray array];
  for (int i = 0; i < latest.count; i++) {
    mfc_Raw f = latest.fans[i];
    [fans addObject:@{
      @"id" : @(i),
      @"rpm" : @(f.rpm),
      @"minimum" : @(f.low),
      @"maximum" : @(f.high),
      @"target" : @(f.target),
      @"mode" : @(f.mode)
    }];
  }
  for (int i = 0; i < latest.sensors; i++)
    [sensors addObject:@{@"id" : @(latest.keys[i]), @"temperature" : @(latest.temperatures[i])}];
  NSDictionary *report = @{
    @"fans" : fans,
    @"sensors" : sensors,
    @"date" : @(latest.date),
    @"thermalState" : @(latest.pressure),
    @"completeSensorReadings" : @(latest.complete)
  };
  NSData *json = [NSJSONSerialization dataWithJSONObject:report
                                                 options:NSJSONWritingSortedKeys
                                                   error:nil];
  if (!json) return 1;
  fwrite(json.bytes, 1, json.length, stdout);
  puts("");
  return 0;
}
void refresh(void) {
  model.registered = !model.demo && installed() && service().status == SMAppServiceStatusEnabled;
  model.login =
      !model.demo && installed() && SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
  model.warning = warning.length > 0;
  NSMutableArray *parts = [NSMutableArray array];
  if (model.demo) [parts addObject:@"Demo"];
  if (model.show_temp && model.temp >= 0)
    [parts addObject:[NSString stringWithFormat:@"%d°", model.temp]];
  if (model.show_rpm && model.rpm >= 0) {
    if (model.both) {
      for (int i = 0; i < latest.count; i++) [parts addObject:@(displayFans[i].rpm).stringValue];
    } else
      [parts addObject:@(model.rpm).stringValue];
  }
  status.button.title =
      parts.count ? [@" " stringByAppendingString:[parts componentsJoinedByString:@"  "]] : @"";
  if (qaWindow.visible || popover.isShown || flag(@"--check-menu")) render();
}
// AppKit dispatches events on the main thread. Blood validates the transition
// against current OS state before the adapter carries out any side effects.
void perform(int code, double value) {
  mfc_Client env = {.installed = installed(),
                    .sleeping = sleeping,
                    .pending = pending,
                    .connected = model.mode != 0,
                    .competitor = competitor()};
  int effect = mfc_reduce(&model, displayFans, latest.count, &env, code, value);
  if (blood_last_trap_code()) {
    disconnect();
    warning = @"Application fault. Restart to reconnect.";
    return;
  }
  if (effect == 4) {
    [NSApp terminate:nil];
    return;
  }
  if (effect == 5) disconnect();
  if (effect == 6 || effect == 105) {
    if (!save()) warning = @"Unable to save settings.";
    if (model.demo) readSnapshot();
  }
  if (effect >= 100 && effect <= 106) sendMode(effect == 106 ? -1 : effect - 100);
  if (effect == 43 || (effect >= 50 && effect <= 52)) manage(effect);
  if (effect < 0)
    warning = effect == -3 ? @"Quit Macs Fan Control before continuing."
                           : @"Control unavailable. Check sensors and helper status.";
  refresh();
}
void update(void) {
  if (sleeping) return;
  bool good = readSnapshot();
  if (!good)
    warning = @"AppleSMC readings unavailable. Retrying…";
  else {
    if ([warning hasPrefix:@"AppleSMC"]) warning = nil;
    if (!recordSample()) warning = @"Local history unavailable.";
    model.history = model.demo || model.sensors || latest.count;
  }
  model.registered = !model.demo && installed() && service().status == SMAppServiceStatusEnabled;
  perform(-1, 0);
}

@interface App : NSObject <NSApplicationDelegate>
@end
@implementation App
- (void)toggle:(id)sender {
  if (qaWindow) {
    [qaWindow makeKeyAndOrderFront:nil];
    [NSApp activate];
    return;
  }
  if (popover.shown) {
    [popover performClose:nil];
    return;
  }
  refresh();
  render();
  [popover showRelativeToRect:status.button.bounds
                       ofView:status.button
                preferredEdge:NSRectEdgeMinY];
  [NSApp activate];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
  for (NSRunningApplication *app in [NSRunningApplication
           runningApplicationsWithBundleIdentifier:NSBundle.mainBundle.bundleIdentifier])
    if (app.processIdentifier != getpid()) {
      [app activateWithOptions:0];
      [NSApp terminate:nil];
      return;
    }
  status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
  status.button.image = [NSImage imageWithSystemSymbolName:@"fanblades.fill"
                                  accessibilityDescription:@"Mac Fan Controller"];
  status.button.target = self;
  status.button.action = @selector(toggle:);
  popover = [NSPopover new];
  popover.behavior = NSPopoverBehaviorTransient;
  NSViewController *vc = [NSViewController new];
  vc.view = panel();
  if (flag(@"--qa-window")) {
    qaWindow =
        [[NSWindow alloc] initWithContentRect:vc.view.frame
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    qaWindow.releasedWhenClosed = NO;
    qaWindow.contentViewController = vc;
    qaWindow.title = @"Mac Fan Controller";
    [qaWindow center];
    [qaWindow makeKeyAndOrderFront:nil];
  } else {
    popover.contentViewController = vc;
  }
  [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
                                                     selector:@selector(sleep:)
                                                         name:NSWorkspaceWillSleepNotification
                                                       object:nil];
  [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
                                                     selector:@selector(wake:)
                                                         name:NSWorkspaceDidWakeNotification
                                                       object:nil];
  [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                        handler:^NSEvent *(NSEvent *e) {
                                          if ((popover.shown || qaWindow.visible) &&
                                              (e.modifierFlags & NSEventModifierFlagCommand)) {
                                            NSInteger n =
                                                e.charactersIgnoringModifiers.integerValue;
                                            if (n >= 1 && n <= 3) {
                                              perform((int)n, 0);
                                              return nil;
                                            }
                                            if ([e.charactersIgnoringModifiers isEqual:@"q"]) {
                                              perform(4, 0);
                                              return nil;
                                            }
                                          }
                                          return e;
                                        }];
  update();
  // A one-shot launch request still goes through the standard Blood action
  // guard. Login and wake always start in automatic mode.
  if (flag(@"--performance") && installed() && !model.demo) perform(11, 0);
  [NSTimer scheduledTimerWithTimeInterval:2
                                  repeats:YES
                                    block:^(NSTimer *timer) {
                                      update();
                                    }];
  if (flag(@"--show") || model.demo || qaWindow) [self toggle:nil];
}
- (void)sleep:(NSNotification *)note {
  sleeping = true;
  perform(-4, 0);
}
- (void)wake:(NSNotification *)note {
  sleeping = false;
  update();
}
- (void)applicationWillTerminate:(NSNotification *)note {
  disconnect();
}
@end
int main(void) {
  @autoreleasepool {
    bool demo = flag(@"--demo");
    model = mfc_start(demo);
    for (int i = 0; i < MAX_FANS; i++) displayFans[i].fraction = .5;
    if (!demo) discover();
    if (flag(@"--probe")) return probe();
    for (NSString *name in @[
           @"--verify-presets", @"--verify-performance", @"--restore-automatic", @"--repair-helper",
           @"--prepare-update", @"--unregister-helper"
         ])
      if (flag(name)) {
        if (demo || maintenance(name)) {
          fprintf(stderr, "Could not complete %s. Check installation, helper and firmware state.\n",
                  name.UTF8String);
          return 1;
        }
        puts("Maintenance complete.");
        return 0;
      }
    [NSApplication sharedApplication];
    if (!openStore()) warning = @"Could not load local settings.";
    if (flag(@"--check-menu")) {
      if (!demo || !getenv("MFC_DATA_DIR")) return 1;
      update();
      checkMenu();
      return 0;
    }
    __attribute__((objc_precise_lifetime)) App *delegate = [App new];
    NSApp.delegate = delegate;
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [NSApp run];
    return 0;
  }
}
