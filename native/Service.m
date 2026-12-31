#import "App.h"

static NSXPCConnection *connection;
static unsigned epoch;
bool pending;
Reply response;
bool installed(void) {
  return [NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath.path
      isEqualToString:@"/Applications/Mac Fan Controller.app"];
}
bool competitor(void) {
  return [NSRunningApplication
             runningApplicationsWithBundleIdentifier:@"com.crystalidea.macsfancontrol"]
             .count > 0;
}
SMAppService *service(void) { return [SMAppService daemonServiceWithPlistName:LABEL @".plist"]; }

// Pin both ends to this exact signed bundle. A bundle identifier alone can
// be copied, and a different revision might interpret the wire layout differently.
static NSXPCConnection *connectPeer(void) {
  NSString *pin = requirement(@"mfc-helper");
  if (!installed() || !pin) return nil;
  NSXPCConnection *peer =
      [[NSXPCConnection alloc] initWithMachServiceName:LABEL options:NSXPCConnectionPrivileged];
  peer.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(FanService)];
  [peer setCodeSigningRequirement:pin];
  [peer resume];
  return peer;
}
static Reply exchange(NSXPCConnection *peer, Request request) {
  dispatch_semaphore_t wait = dispatch_semaphore_create(0);
  __block Reply result = {.failed = true, .recovery = true};
  id<FanService> proxy = [peer remoteObjectProxyWithErrorHandler:^(NSError *error) {
    dispatch_semaphore_signal(wait);
  }];
  [proxy command:[NSData dataWithBytes:&request length:sizeof request]
           reply:^(NSData *data) {
             if (data.length == sizeof result) [data getBytes:&result length:sizeof result];
             dispatch_semaphore_signal(wait);
           }];
  if (!proxy || dispatch_semaphore_wait(wait, dispatch_time(DISPATCH_TIME_NOW, 22 * NSEC_PER_SEC)))
    return (Reply){.failed = true, .recovery = true};
  return result;
}
void disconnect(void) {
  epoch++;
  pending = false;
  [connection invalidate];
  connection = nil;
}
void sendMode(int mode) {
  if (pending || model.demo || !installed()) return;
  if (!connection) connection = connectPeer();
  NSXPCConnection *peer = connection;
  Request request = {.mode = mode, .count = MAX(0, latest.count)};
  for (int i = 0; i < request.count; i++) request.fractions[i] = displayFans[i].fraction;
  unsigned ticket = ++epoch;
  pending = true;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    Reply result = exchange(peer, request);
    dispatch_async(dispatch_get_main_queue(), ^{
      // Sleep, cancellation and termination retire a lease. Ignore late replies.
      if (ticket != epoch) return;
      pending = false;
      response = result;
      if (result.recovery || result.failed || (mode >= 0 && result.mode != mode)) {
        warning = result.recovery ? @"Waiting for confirmation of Apple automatic."
                                  : @"Fan request failed. Check the helper and sensor readings.";
        perform(result.recovery ? -5 : -3, 0);
      } else {
        warning = nil;
        perform(-2, result.mode);
        if (!result.mode) disconnect();
      }
    });
  });
}
static bool run(NSString *tool, NSArray *args) {
  NSTask *task = [NSTask new];
  task.executableURL = [NSURL fileURLWithPath:tool];
  task.arguments = args;
  task.standardOutput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
  if (![task launchAndReturnError:nil]) return false;
  [task waitUntilExit];
  return task.terminationStatus == 0;
}
static bool enable(SMAppService *svc, bool retry) {
  for (int i = 0; i < (retry ? 5 : 1); i++) {
    if (i) sleep(1);
    [svc registerAndReturnError:nil];
    if (svc.status == SMAppServiceStatusEnabled) return true;
    if (svc.status == SMAppServiceStatusRequiresApproval) {
      [SMAppService openSystemSettingsLoginItems];
      return true;
    }
  }
  return false;
}
// Never tear down a watchdog while firmware ownership is ambiguous.
static bool changeService(int id) {
  if (!installed()) return false;
  SMAppService *svc = service();
  if (id == 43) {
    SMAppService *login = SMAppService.mainAppService;
    return login.status == SMAppServiceStatusEnabled ? [login unregisterAndReturnError:nil]
                                                     : enable(login, false);
  }
  if (id == 50) return enable(svc, false);
  bool active =
      svc.status == SMAppServiceStatusEnabled || svc.status == SMAppServiceStatusRequiresApproval;
  if (!active && id == 52) return true;
  if (!automatic(id != 52)) {
    if (id != 52 || !active) return false;
    NSXPCConnection *peer = connectPeer();
    Reply r = exchange(peer, (Request){0});
    [peer invalidate];
    if (r.failed || r.recovery || r.mode || !automatic(true)) return false;
  }
  if (active && ![svc unregisterAndReturnError:nil]) return false;
  if (id != 51) return true;
  // launchd can retain an old signature constraint after unregistering.
  sleep(2);
  if (run(@"/bin/launchctl", @[ @"print", @"system/" LABEL ]) && !run(@"/usr/bin/osascript", @[
        @"-e", @"do shell script \"/bin/launchctl bootout system/" LABEL
               @"\" with administrator privileges"
      ]))
    return false;
  return enable(svc, true);
}
void manage(int id) {
  if (model.demo || pending || model.busy) return;
  if (!installed()) {
    warning = @"Install in Applications first.";
    return;
  }
  if (id != 43) {
    if (model.mode || model.recovery) {
      warning = @"Return to Apple automatic first.";
      return;
    }
    disconnect();
  }
  if (!changeService(id))
    warning = @"Could not change the service. Check Apple automatic and Login Items.";
  else if (service().status == SMAppServiceStatusRequiresApproval)
    warning = @"Approve the helper in System Settings → Login Items.";
  else
    warning = nil;
}
static bool verifyPresets(bool all) {
  if (competitor()) return false;
  NSXPCConnection *peer = connectPeer();
  if (!peer) return false;
  int modes[] = {3, 2, 1, 4};
  bool ok = true;
  for (int i = 0; i < (all ? 4 : 1) && ok; i++) {
    int mode = all ? modes[i] : 1;
    for (int cycle = 0; cycle < (all ? 2 : 10) && ok; cycle++) {
      Reply r = exchange(peer, (Request){.mode = mode});
      ok = !r.failed && !r.recovery && r.mode == mode;
      if (all && cycle && mode < 4)
        ok &= r.pid.mode == mode && NSDate.timeIntervalSinceReferenceDate - r.pid.time < 6 &&
              isfinite(r.pid.requested);
      if (!ok) break;
      sleep(2);
      Snapshot s = snapshot();
      ok = s.count > 0 && s.complete;
      for (int j = 0; j < s.count; j++) {
        mfc_Raw f = s.fans[j];
        ok &= f.mode == 1 && f.target >= f.low && f.target <= f.high &&
              (mode != 4 || fabs(f.target - f.high) < 100);
        printf("Mode %d fan %d %.0f RPM target %.0f\n", mode, j + 1, f.rpm, f.target);
      }
    }
  }
  Reply release = exchange(peer, (Request){0});
  [peer invalidate];
  return ok && !release.failed && !release.recovery && !release.mode && automatic(true);
}
int maintenance(NSString *flag) {
  if ([flag isEqual:@"--restore-automatic"]) {
    if (getuid()) return 1;
    for (int i = 0; i < 3; i++) {
      restore();
      usleep(1500000);
      if (automatic(true)) return 0;
    }
    return 1;
  }
  if (!installed()) return 1;
  for (int i = 0; i < 51; i++) {
    bool other = false;
    for (NSRunningApplication *app in [NSRunningApplication
             runningApplicationsWithBundleIdentifier:NSBundle.mainBundle.bundleIdentifier])
      if (app.processIdentifier != getpid()) other = true;
    if (!other) break;
    if (i == 50) return 1;
    usleep(100000);
  }
  if ([flag hasPrefix:@"--verify-"]) return !verifyPresets([flag isEqual:@"--verify-presets"]);
  return !changeService([flag isEqual:@"--repair-helper"]    ? 51
                        : [flag isEqual:@"--prepare-update"] ? 53
                                                             : 52);
}
