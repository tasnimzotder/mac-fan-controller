#import <Foundation/Foundation.h>
#import "mfc.h"

#define LABEL @"com.tasnimzotder.mac-fan-controller.helper"
#define MAX_FANS 9
#define MAX_SENSORS 32

typedef struct {
  int count, sensors, pressure;
  bool complete;
  double date, temperatures[MAX_SENSORS];
  char keys[MAX_SENSORS][5];
  mfc_Raw fans[MAX_FANS];
} Snapshot;

// Both peers are arm64 executables pinned to the same signed build. The
// fixed-size payload keeps deserialization bounded. Mode -1 requests status.
typedef struct {
  int mode, count;
  double fractions[MAX_FANS];
} Request;

typedef struct {
  int mode;
  bool failed, recovery;
  mfc_Controller pid;
} Reply;
@protocol FanService
- (void)command:(NSData *)data reply:(void (^)(NSData *))reply;
@end
NSString *requirement(NSString *peer);
int fanCount(void);
double unlockValue(void);
mfc_Reading readFan(int i);
Snapshot snapshot(void);
bool writeFan(int i, double mode);
bool writeTarget(int i, double rpm);
bool writeUnlock(double value);
bool restore(void);
bool automatic(bool allowMissing);
void discover(void);
