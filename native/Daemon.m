#import <fcntl.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import "Platform.h"

// Only the serial controller queue touches firmware or Blood session memory.
// XPC invalidation can interrupt a settling delay from a different thread.
static dispatch_queue_t queue;
// These main-loop objects must outlive main's setup code under ARC.
static dispatch_source_t timer, term;
static NSXPCListener *listener;
static id<NSXPCListenerDelegate> leaseDelegate;
static mfc_Session state;
static mfc_Fan fans[MAX_FANS];
static Request current;
static int directory;
static const char marker[] = "override.pending";
static atomic_bool cancelled;

// Persist ownership before Blood issues the first manual write. Never follow a
// symlink as root. A failed clear deliberately leaves recovery pending.
static bool mark(void) {
  int fd = openat(directory, marker, O_CREAT | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (fd < 0) return false;
  bool ok = write(fd, "1", 1) == 1 && fsync(fd) == 0 && fsync(directory) == 0;
  close(fd);
  return ok;
}
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

// Action numbers are defined in app/session.blood. Only the three override
// operations are cancellable. Restoring Apple control must always be attempted.
void mfc_io(const mfc_Session *s, mfc_Input *in, mfc_Sizes *sizes, mfc_Fan *rows, size_t capacity,
            double *temps, size_t nt, mfc_Reading *reads, size_t nr) {
  if (s->wait > 0) [NSThread sleepForTimeInterval:s->wait];
  int n = fanCount();
  in->ok = true;
  int action = in->reply;
  if (action == 5 || action == 6 || action == 8) {
    in->ok =
        !atomic_load(&cancelled) && now() < s->deadline && n > 0 && s->count == n && s->index < n;
    if (in->ok) {
      if (action == 5) in->ok = writeFan(s->index, 1);
      if (action == 6) in->ok = writeUnlock(1);
      if (action == 8) in->ok = writeTarget(s->index, s->effective);
    }
  } else
    switch (action) {
      case 2:
      case 7: {
        Snapshot sample = snapshot();
        in->ok = sample.count >= 0 && sample.count == n && n <= capacity && sample.sensors <= nt;
        if (!in->ok) break;
        sizes->fans = n;
        sizes->sensors = sample.sensors;
        in->pressure = sample.pressure;
        in->complete = sample.complete;
        in->sample_time = sample.date;
        in->age = NSDate.timeIntervalSinceReferenceDate - sample.date;
        memcpy(temps, sample.temperatures, sizeof(double) * sample.sensors);
        for (int i = 0; i < n; i++) {
          rows[i].low = sample.fans[i].low;
          rows[i].high = sample.fans[i].high;
          rows[i].rpm = sample.fans[i].rpm;
        }
        break;
      }
      case 3:
        in->ok = mark();
        break;
      case 4:
      case 9:
      case 11:
        in->ok = n >= 0 && n <= nr;
        sizes->readings = in->ok ? n : 0;
        for (int i = 0; i < sizes->readings; i++) reads[i] = readFan(i);
        break;
      case 10:
        in->ok = restore();
        break;
      case 12:
        in->ok = (unlinkat(directory, marker, 0) == 0 || errno == ENOENT) && fsync(directory) == 0;
        break;
    }
  in->unlock = unlockValue();
  sizes->count = fanCount();
  in->cancelled = atomic_load(&cancelled);
  in->now = now();
}

static Reply drive(int event) {
  double temps[MAX_SENSORS] = {0};
  mfc_Reading reads[MAX_FANS] = {0};
  mfc_Sizes sizes = {0};
  int result = mfc_drive(&state, &sizes, event, current.mode, current.fractions, current.count,
                         fans, MAX_FANS, temps, MAX_SENSORS, reads, MAX_FANS);
  // A runtime trap cannot be mistaken for a successful release. Leave the
  // marker for the watchdog and make a best-effort hardware release immediately.
  if (result != 1 || blood_last_trap_code()) {
    state = (mfc_Session){.failed = true, .recovery = true, .owned = true};
    restore();
  }
  return (Reply){.mode = state.mode,
                 .failed = state.failed,
                 .recovery = state.recovery,
                 .pid = state.controller};
}

@interface Daemon : NSObject <NSXPCListenerDelegate, FanService>
@property(strong) NSXPCConnection *owner;
@end
@implementation Daemon
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)peer {
  if (!peer.effectiveUserIdentifier) return NO;
  @synchronized(self) {
    if (self.owner) return NO;
    self.owner = peer;
    atomic_store(&cancelled, false);
  }
  peer.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(FanService)];
  peer.exportedObject = self;
  __weak NSXPCConnection *weak = peer;
  peer.invalidationHandler = ^{
    NSXPCConnection *client = weak;
    @synchronized(self) {
      if (!client || self.owner != client || atomic_exchange(&cancelled, true)) return;
    }
    dispatch_async(queue, ^{
      drive(-2);
      @synchronized(self) {
        if (self.owner == client) self.owner = nil;
      }
    });
  };
  peer.interruptionHandler = peer.invalidationHandler;
  [peer resume];
  return YES;
}
- (void)command:(NSData *)data reply:(void (^)(NSData *))reply {
  NSXPCConnection *client = NSXPCConnection.currentConnection;
  dispatch_async(queue, ^{
    if (self.owner != client || atomic_load(&cancelled)) {
      reply([NSData data]);
      return;
    }
    Request r = {0};
    if (data.length == sizeof r) [data getBytes:&r length:sizeof r];
    if (data.length != sizeof r || r.mode < -1 || r.mode > 5 || r.count < 0 || r.count > MAX_FANS) {
      drive(-2);
      reply([NSData data]);
      return;
    }
    if (r.mode >= 0) current = r;
    Reply result = drive(r.mode < 0 ? -3 : 0);
    reply([NSData dataWithBytes:&result length:sizeof result]);
  });
}
@end

int main(void) {
  @autoreleasepool {
    if (getuid() != 0) return 1;
    const char *path = "/Library/Application Support/Mac Fan Controller";
    if (mkdir(path, 0700) && errno != EEXIST) return 1;
    directory = open(path, O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st;
    if (directory < 0 || fstat(directory, &st) || st.st_uid || fchmod(directory, 0700)) return 1;
    state.owned = state.recovery =
        fstatat(directory, marker, &st, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT;
    discover();
    queue = dispatch_queue_create("fan-control", DISPATCH_QUEUE_SERIAL);
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC, 10000000);
    dispatch_source_set_event_handler(timer, ^{
      @autoreleasepool {
        drive(-1);
      }
    });
    dispatch_resume(timer);
    signal(SIGTERM, SIG_IGN);
    term =
        dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(term, ^{
      atomic_store(&cancelled, true);
      dispatch_sync(queue, ^{
        drive(-2);
      });
      exit(state.recovery ? 1 : 0);
    });
    dispatch_resume(term);
    NSString *pin = requirement(@"mac-fan-controller");
    if (!pin) return 1;
    listener = [[NSXPCListener alloc] initWithMachServiceName:LABEL];
    [listener setConnectionCodeSigningRequirement:pin];
    leaseDelegate = [Daemon new];
    listener.delegate = leaseDelegate;
    [listener resume];
  }
  // XPC and signal handlers use dispatch queues. There is no AppKit run loop
  // or guaranteed run-loop input source in the privileged process.
  dispatch_main();
}
