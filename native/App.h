#import <Cocoa/Cocoa.h>
#import <ServiceManagement/ServiceManagement.h>
#import "Platform.h"
extern mfc_Model model;
extern mfc_DisplayFan displayFans[MAX_FANS];
extern Snapshot latest;
extern Reply response;
extern NSString *warning;
extern bool pending;
extern NSString *dataPath;
extern bool installed(void), competitor(void);
extern SMAppService *service(void);
void update(void), perform(int code, double value), refresh(void), disconnect(void),
    sendMode(int mode), manage(int id);
int maintenance(NSString *flag);
NSView *panel(void);
void render(void), checkMenu(void);
bool openStore(void), save(void), recordSample(void);
size_t history(mfc_Point *points, int kind, double end);
