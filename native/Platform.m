#import "Platform.h"
#import <Security/Security.h>
#import <mach-o/dyld.h>
#import <sys/sysctl.h>
#import "CSMC.h"

NSString *requirement(NSString *peer) {
  char path[PATH_MAX], resolved[PATH_MAX];
  uint32_t len = sizeof(path);
  if (_NSGetExecutablePath(path, &len) || !realpath(path, resolved)) return nil;
  NSURL *url = [[[NSURL fileURLWithPath:@(resolved)] URLByDeletingLastPathComponent]
      URLByAppendingPathComponent:peer];
  SecStaticCodeRef code = NULL;
  CFDictionaryRef info = NULL;
  if (SecStaticCodeCreateWithPath((__bridge CFURLRef)url, 0, &code)) return nil;
  OSStatus err = SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info);
  CFRelease(code);
  if (err) return nil;
  NSDictionary *dict = CFBridgingRelease(info);
  NSData *hash = dict[(__bridge NSString *)kSecCodeInfoUnique];
  if (hash.length != 20) return nil;
  NSMutableString *r = [NSMutableString stringWithString:@"cdhash H\""];
  const uint8_t *p = hash.bytes;
  for (int i = 0; i < 20; i++) [r appendFormat:@"%02x", p[i]];
  [r appendString:@"\""];
  return r;
}

static uint32_t connection;
// SMC floats are native-endian. Integer and fixed-point keys are big-endian.
// Keep missing or malformed values distinct from a valid stopped fan.
static double number(const char *key) {
  uint8_t b[32] = {0};
  uint32_t size, type;
  if (!connection && mfc_open(&connection)) return NAN;
  if (mfc_read(connection, key, b, &size, &type)) return NAN;
  uint16_t word = b[0] * 256 + b[1];
  switch (type) {
    case 'flt ': {
      float f;
      memcpy(&f, b, 4);
      return size == 4 ? f : NAN;
    }
    case 'ui8 ':
      return size == 1 ? b[0] : NAN;
    case 'ui16':
      return size == 2 ? word : NAN;
    case 'ui32':
      return size == 4 ? word * 65536.0 + b[2] * 256 + b[3] : NAN;
    case 'sp78':
      return size == 2 ? (int16_t)word / 256.0 : NAN;
    case 'fpe2':
      return size == 2 ? word / 4.0 : NAN;
    default:
      return NAN;
  }
}
static bool put(const char *key, double v) {
  uint8_t b[32];
  uint32_t size, type;
  if (!connection || !isfinite(v) || v < 0 || v >= 15000 ||
      mfc_read(connection, key, b, &size, &type))
    return false;
  if (type == 'ui8 ' && size == 1 && v <= 255)
    b[0] = v;
  else if (type == 'flt ' && size == 4) {
    float f = v;
    memcpy(b, &f, 4);
  } else if (type == 'fpe2' && size == 2) {
    uint16_t n = round(v * 4);
    b[0] = n >> 8;
    b[1] = n & 255;
  } else
    return false;
  return !mfc_write(connection, key, b, size);
}
static const char *key(int i, const char *suffix) {
  static _Thread_local char buf[5];
  snprintf(buf, sizeof buf, "F%d%s", i, suffix);
  return buf;
}
static const char *modeKey(int i) { return key(i, isnan(number(key(i, "md"))) ? "Md" : "md"); }
int fanCount(void) {
  double n = number("FNum");
  if (isnan(n)) {
    char model[128] = {0};
    size_t len = sizeof model;
    if (!sysctlbyname("hw.model", model, &len, NULL, 0) &&
        [@[ @"Mac14,2", @"Mac14,15", @"Mac15,12", @"Mac15,13" ] containsObject:@(model)])
      return 0;
  }
  return n >= 0 && n <= MAX_FANS && n == floor(n) ? (int)n : -1;
}
double unlockValue(void) {
  double v = number("Ftst");
  return isnan(v) ? -1 : v;
}
mfc_Reading readFan(int i) {
  mfc_Reading r = {0};
  r.mode = number(modeKey(i));
  r.target = number(key(i, "Tg"));
  r.maximum = number(key(i, "Mx"));
  return r;
}
bool writeFan(int i, double mode) { return i >= 0 && i < MAX_FANS && put(modeKey(i), mode); }
bool writeTarget(int i, double rpm) { return i >= 0 && i < MAX_FANS && put(key(i, "Tg"), rpm); }
bool writeUnlock(double v) { return put("Ftst", v); }
// Release every mode even if one write fails. Never zero the target register.
// Firmware owns it once automatic mode takes effect.
bool restore(void) {
  int count = fanCount();
  bool ok = count >= 0;
  for (int i = 0; i < count; i++) ok &= writeFan(i, 0);
  double u = unlockValue();
  if (u != -1 && u != 0) ok &= writeUnlock(0);
  return ok;
}
bool automatic(bool missing) {
  int count = fanCount();
  mfc_Reading rows[MAX_FANS];
  if (count < 0) return false;
  for (int i = 0; i < count; i++) rows[i] = readFan(i);
  return mfc_verify(count, unlockValue(), missing, rows, count);
}

static char keys[MAX_SENSORS][5];
static int found;
// Called before entering the Blood hardware loop, never recursively from
// mfc_io.
void discover(void) {
  if (found) return;
  char name[128] = {0};
  size_t len = sizeof name;
  int generation = 0;
  if (sysctlbyname("machdep.cpu.brand_string", name, &len, NULL, 0) ||
      sscanf(name, "Apple M%d", &generation) != 1)
    return;
  for (int i = 0; i < MAX_SENSORS; i++) {
    uint32_t code = htonl(mfc_sensor(generation, i));
    if (!code) break;
    memcpy(keys[found], &code, 4);
    if (isfinite(number(keys[found]))) found++;
  }
}
Snapshot snapshot(void) {
  Snapshot s = {.count = fanCount(),
                .complete = found > 0,
                .date = NSDate.timeIntervalSinceReferenceDate,
                .pressure = NSProcessInfo.processInfo.thermalState};
  for (int i = 0; i < s.count; i++) {
    mfc_Reading r = readFan(i);
    s.fans[i] = (mfc_Raw){.rpm = number(key(i, "Ac")),
                          .low = number(key(i, "Mn")),
                          .high = r.maximum,
                          .mode = r.mode,
                          .target = r.target};
  }
  for (int i = 0; i < found; i++) {
    double t = number(keys[i]);
    if (!(t > 0 && t < 125)) {
      s.complete = false;
      continue;
    }
    memcpy(s.keys[s.sensors], keys[i], 5);
    s.temperatures[s.sensors++] = t;
  }
  return s;
}
