#import <sqlite3.h>
#import "App.h"

// Main-thread only. Blood supplies a closed set of statements. Bind dynamic
// values as parameters and keep simulated history in a separate database.
static sqlite3 *db;
static sqlite3_stmt *stmt;
static bool schema;
NSString *dataPath;
bool mfc_prepare(const uint8_t *sql, size_t len) {
  if (!db) return false;
  if (schema) {
    NSString *text = [[NSString alloc] initWithBytes:sql length:len encoding:NSUTF8StringEncoding];
    return sqlite3_exec(db, text.UTF8String, NULL, NULL, NULL) == SQLITE_OK;
  }
  return sqlite3_prepare_v2(db, (const char *)sql, (int)len, &stmt, NULL) == SQLITE_OK;
}
static bool prepare(int id) {
  sqlite3_finalize(stmt);
  stmt = NULL;
  schema = id == 0;
  return mfc_statement(id);
}
static bool done(void) {
  bool ok = sqlite3_step(stmt) == SQLITE_DONE;
  sqlite3_reset(stmt);
  return ok;
}
bool openStore(void) {
  dataPath =
      NSProcessInfo.processInfo.environment[@"MFC_DATA_DIR"]
          ?: [NSHomeDirectory()
                 stringByAppendingPathComponent:@"Library/Application Support/Mac Fan Controller"];
  if (![NSFileManager.defaultManager createDirectoryAtPath:dataPath
                               withIntermediateDirectories:YES
                                                attributes:nil
                                                     error:nil])
    return false;
  NSString *path = [dataPath
      stringByAppendingPathComponent:model.demo ? @"demo.sqlite3" : @"fan-controller.sqlite3"];
  if (sqlite3_open(path.fileSystemRepresentation, &db) != SQLITE_OK || !prepare(0) || !prepare(1))
    return false;
  int status = sqlite3_step(stmt);
  if (status == SQLITE_DONE) return true;
  if (status != SQLITE_ROW) return false;
  NSData *json = [NSData dataWithBytes:sqlite3_column_blob(stmt, 0)
                                length:sqlite3_column_bytes(stmt, 0)];
  sqlite3_reset(stmt);
  NSDictionary *prefs = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
  if (![prefs isKindOfClass:NSDictionary.class]) return false;
  for (NSString *key in
       @[ @"showTemperature", @"showRPM", @"showBothFans", @"syncFans", @"historyDays" ])
    if (![prefs[key] isKindOfClass:NSNumber.class]) return false;
  model.show_temp = [prefs[@"showTemperature"] boolValue];
  model.show_rpm = [prefs[@"showRPM"] boolValue];
  model.both = [prefs[@"showBothFans"] boolValue];
  model.sync = [prefs[@"syncFans"] boolValue];
  int days = [prefs[@"historyDays"] intValue];
  if (days == 1 || days == 7 || days == 30) model.days = days;
  NSArray *values = prefs[@"manualFractions"];
  if (![values isKindOfClass:NSArray.class]) return false;
  for (int i = 0; i < MIN(values.count, MAX_FANS); i++) {
    if (![values[i] isKindOfClass:NSNumber.class]) return false;
    double v = [values[i] doubleValue];
    if (v >= 0 && v <= 1) displayFans[i].fraction = v;
  }
  return true;
}
bool save(void) {
  NSMutableArray *values = [NSMutableArray array];
  for (int i = 0; i < MAX_FANS; i++) [values addObject:@(displayFans[i].fraction)];
  NSDictionary *prefs = @{
    @"showTemperature" : @(model.show_temp),
    @"showRPM" : @(model.show_rpm),
    @"showBothFans" : @(model.both),
    @"syncFans" : @(model.sync),
    @"historyDays" : @(model.days),
    @"manualFractions" : values
  };
  NSData *json = [NSJSONSerialization dataWithJSONObject:prefs options:0 error:nil];
  if (!json || !prepare(2)) return false;
  sqlite3_bind_text(stmt, 1, json.bytes, (int)json.length, SQLITE_TRANSIENT);
  return done();
}
bool recordSample(void) {
  double t = NSDate.date.timeIntervalSince1970;
  static double last;
  if (t >= last && t - last < 10) return true;
  if (!prepare(3)) return false;
  sqlite3_bind_double(stmt, 1, t);
  if (model.peak >= 0) sqlite3_bind_double(stmt, 2, model.peak);
  sqlite3_bind_double(stmt, 3, MAX(0, model.rpm));
  if (!done() || !prepare(4)) return false;
  sqlite3_bind_double(stmt, 1, t - model.days * 86400);
  if (!done()) return false;
  last = t;
  return true;
}
size_t history(mfc_Point *points, int kind, double end) {
  if (kind == 3 || model.demo) return mfc_series(points, 721, kind, end, &model);
  if (!prepare(5)) return 0;
  sqlite3_bind_double(stmt, 1, ceil(model.hours / 12.0) * 60);
  sqlite3_bind_double(stmt, 2, end - model.hours * 3600);
  sqlite3_bind_double(stmt, 3, end);
  size_t n = 0;
  while (n < 721 && sqlite3_step(stmt) == SQLITE_ROW) {
    points[n++] = (mfc_Point){.time = sqlite3_column_double(stmt, 0),
                              .value = sqlite3_column_type(stmt, kind) == SQLITE_NULL
                                           ? -1
                                           : sqlite3_column_double(stmt, kind)};
  }
  sqlite3_reset(stmt);
  return n;
}
