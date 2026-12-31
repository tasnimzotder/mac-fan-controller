#import "App.h"

// Blood emits a complete frame synchronously. Copy label bytes now, then create
// AppKit objects after the export returns. Chart queries also call Blood, so
// running them inside this callback would re-enter the embedding runtime.
@interface Item : NSObject
@property int kind, identifier;
@property NSRect frame;
@property double value;
@property(copy) NSString *text;
@end
@implementation Item
@end
static NSMutableArray<Item *> *items;
void mfc_ui_item(int kind, int ident, int x, int y, int w, int h, double value,
                 const uint8_t *bytes, size_t length) {
  Item *item = [Item new];
  item.kind = kind;
  item.identifier = ident;
  item.frame = NSMakeRect(x, y, w, h);
  item.value = value;
  item.text = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
  [items addObject:item];
}

static NSColor *ink(int light, int dark) {
  int hex =
      [[NSAppearance.currentDrawingAppearance
          bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
          isEqual:NSAppearanceNameDarkAqua]
          ? dark
          : light;
  return [NSColor colorWithSRGBRed:(hex >> 16) / 255.0
                             green:((hex >> 8) & 255) / 255.0
                              blue:(hex & 255) / 255.0
                             alpha:1];
}
#define MINT ink(0x007565, 0x68d7bb)
#define MUTED ink(0x5e636c, 0xa2a4af)
#define RAISED ink(0xeeeef1, 0x1a1a1d)
#define BASE ink(0xfafafb, 0x101012)
#define SELECTED ink(0xe2e5ea, 0x29292e)
#define FG NSColor.labelColor
static void box(NSRect r, double radius, NSColor *color) {
  [color setFill];
  [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
static void text(NSString *s, double x, double y, int size, NSColor *color, bool bold,
                 bool center) {
  NSDictionary *attr = @{
    NSForegroundColorAttributeName : color,
    NSFontAttributeName :
        [NSFont monospacedDigitSystemFontOfSize:size
                                         weight:bold ? NSFontWeightSemibold : NSFontWeightRegular]
  };
  [s drawAtPoint:NSMakePoint(x - (center ? [s sizeWithAttributes:attr].width / 2 : 0), y)
      withAttributes:attr];
}
static void symbol(NSString *name, NSRect frame, NSColor *color) {
  NSImage *img = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil]
      imageWithSymbolConfiguration:[NSImageSymbolConfiguration
                                       configurationWithPaletteColors:@[ color ]]];
  if (!img) return;
  CGFloat scale = MIN(frame.size.width / img.size.width, frame.size.height / img.size.height);
  NSSize sz = NSMakeSize(img.size.width * scale, img.size.height * scale);
  [img drawInRect:NSMakeRect(NSMidX(frame) - sz.width / 2, NSMidY(frame) - sz.height / 2, sz.width,
                             sz.height)
            fromRect:NSZeroRect
           operation:NSCompositingOperationSourceOver
            fraction:1
      respectFlipped:YES
               hints:nil];
}
@interface Canvas : NSView
@property bool base;
@end
@implementation Canvas
- (BOOL)isFlipped {
  return YES;
}
- (void)drawRect:(NSRect)rect {
  box(self.bounds, self.base ? 0 : 11, self.base ? BASE : RAISED);
}
- (void)choose:(NSControl *)control {
  double value = [control isKindOfClass:NSSlider.class] ? control.doubleValue : 0;
  perform((int)control.tag, value);
}
@end
static Canvas *root, *body;
static NSScrollView *scroll;
@interface Choice : NSButton
@property bool selected, hover;
@end
@implementation Choice
- (BOOL)isFlipped {
  return YES;
}
- (void)updateTrackingAreas {
  [super updateTrackingAreas];
  for (NSTrackingArea *area in self.trackingAreas)
    if (area.owner == self) [self removeTrackingArea:area];
  [self addTrackingArea:[[NSTrackingArea alloc]
                            initWithRect:NSZeroRect
                                 options:NSTrackingActiveAlways | NSTrackingInVisibleRect |
                                         NSTrackingMouseEnteredAndExited
                                   owner:self
                                userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)event {
  self.hover = YES;
  self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
  self.hover = NO;
  self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)r {
  NSInteger n = self.tag;
  bool tab = n >= 1 && n <= 3, mode = n >= 10 && n <= 15, key = tab || n == 4;
  bool highlight = self.selected || (self.enabled && (self.hover || self.highlighted));
  if (highlight || !key) box(self.bounds, 7, highlight ? SELECTED : RAISED);
  if (self.selected && !tab) {
    box(self.bounds, 7, ink(0xd6efe9, 0x18342f));
    [[MINT colorWithAlphaComponent:.45] setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, .5, .5) xRadius:7
                                     yRadius:7] stroke];
  }
  NSColor *color =
      !self.enabled ? NSColor.disabledControlTextColor : (highlight || mode ? FG : MUTED);
  if (self.selected && !tab) color = MINT;
  if (tab || mode) {
    NSArray *names = @[
      @"waveform.path.ecg", @"chart.xyaxis.line", @"gearshape", @"apple.logo", @"bolt.fill",
      @"scale.3d", @"moon.fill", @"wind", @"slider.horizontal.3"
    ];
    NSColor *tint = tab || !self.enabled ? color : @[
      MUTED, ink(0xb15019, 0xffac69), MINT, ink(0x285aad, 0x91b6ff), NSColor.systemRedColor, MUTED
    ][n - 10];
    symbol(names[tab ? n - 1 : n - 7], NSMakeRect(10, 8, 16, 16), tint);
  }
  text(self.title,
       tab || mode ? 32
       : key       ? 12
                   : NSMidX(self.bounds),
       8, 13, color, self.selected, !key && !mode);
  if (key) {
    double x = NSWidth(self.bounds) - 39;
    box(NSMakeRect(x, 7, 32, 18), 4, [FG colorWithAlphaComponent:.075]);
    text(n == 4 ? @"⌘Q" : [NSString stringWithFormat:@"⌘%ld", (long)n], x + 16, 9, 11, MUTED, false,
         true);
  }
  if (self.selected && mode) text(@"✓", NSWidth(self.bounds) - 24, 7, 14, MINT, true, false);
}
@end

@interface Graphic : NSView {
 @public
  mfc_Point points[721];
  size_t count;
  mfc_Axis axis;
}
@property(strong) Item *item;
@end
@implementation Graphic
// Keep the hover readout local to the chart. Each data point already has a
// normalized x coordinate, including gaps in the underlying sample history.
- (void)updateTrackingAreas {
  [super updateTrackingAreas];
  if (self.item.kind != 9) return;
  for (NSTrackingArea *area in self.trackingAreas)
    if (area.owner == self) [self removeTrackingArea:area];
  [self addTrackingArea:[[NSTrackingArea alloc]
                            initWithRect:NSZeroRect
                                 options:NSTrackingActiveAlways | NSTrackingInVisibleRect |
                                         NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited
                                   owner:self
                                userInfo:nil]];
}
- (void)mouseMoved:(NSEvent *)event {
  self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
  self.needsDisplay = YES;
}
- (BOOL)isFlipped {
  return YES;
}
- (void)drawRect:(NSRect)rect {
  NSRect b = self.bounds;
  double w = NSWidth(b), h = NSHeight(b), v = self.item.value;
  switch (self.item.kind) {
    case 7:
      box(b, 3, SELECTED);
      b.size.width *= MAX(0, MIN(1, v));
      box(b, 3, MINT);
      return;
    case 11:
      symbol(self.item.text, b,
             self.item.identifier == 5                            ? ink(0xab5412, 0xffae79)
             : self.item.identifier >= 6 || !self.item.identifier ? MINT
                                                                  : MUTED);
      return;
    case 12: {
      for (int i = 0; i < 2; i++) {
        NSBezierPath *arc = [NSBezierPath bezierPath];
        arc.lineWidth = 9;
        arc.lineCapStyle = NSLineCapStyleRound;
        [arc appendBezierPathWithArcWithCenter:NSMakePoint(w / 2, 77)
                                        radius:62
                                    startAngle:140
                                      endAngle:140 + 260 * (i ? MAX(0, MIN(1, v / 100)) : 1)
                                     clockwise:NO];
        [(i ? (v >= 90 ? NSColor.systemOrangeColor : MINT) : RAISED) setStroke];
        [arc stroke];
      }
      text(v < 0 ? @"—" : [NSString stringWithFormat:@"%.0f°", v], w / 2, 52, 35, FG, true, true);
      text(self.item.text, w / 2, 98, 11, MUTED, false, true);
      return;
    }
    case 14: {
      NSColor *color = v == 2 ? NSColor.systemOrangeColor : v == 1 ? ink(0x285aad, 0x91b6ff) : MINT;
      CGFloat width = [self.item.text sizeWithAttributes:@{
                        NSFontAttributeName : [NSFont systemFontOfSize:12
                                                                weight:NSFontWeightSemibold]
                      }]
                          .width +
                      35;
      box(NSMakeRect(w - width, 0, width, h), h / 2, [color colorWithAlphaComponent:.12]);
      box(NSMakeRect(w - width + 10, 9, 7, 7), 3.5, color);
      text(self.item.text, w - width + 23, 5, 12, color, true, false);
      return;
    }
    case 13:
      box(b, 0, [FG colorWithAlphaComponent:.11]);
      return;
  }
  box(b, 12, RAISED);
  text(self.item.text, 14, 11, 13, FG, true, false);
  double left = 49, width = w - 67, top = 43, height = h - 70;
  for (int i = 0; i < 3; i++) {
    double y = top + height * i / 2;
    box(NSMakeRect(left, y, width, 1), 0, [FG colorWithAlphaComponent:.09]);
    text([NSString stringWithFormat:@"%.0f", axis.high - (axis.high - axis.low) * i / 2], 25, y - 7,
         11, MUTED, false, true);
  }
  bool curve = self.item.identifier == 3;
  text(curve ? @"40 °C" : [NSString stringWithFormat:@"%d h ago", model.hours], left, h - 21, 11,
       MUTED, false, false);
  text(curve ? @"95 °C" : @"Now", w - 48, h - 21, 11, MUTED, false, false);
  NSBezierPath *line = [NSBezierPath bezierPath];
  line.lineWidth = 2;
  line.lineJoinStyle = NSLineJoinStyleRound;
  NSColor *color = self.item.identifier == 2 ? ink(0x285aad, 0x91b6ff) : MINT;
  NSPoint mouse = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
  bool hovering = self.window.visible && NSPointInRect(mouse, b);
  CGFloat nearest = 12;
  int selected = -1;
  NSBezierPath *area = [NSBezierPath bezierPath];
  double first = 0;
  // Close each continuous run separately, leaving missing intervals empty.
  for (int i = 0; i < count; i++) {
    mfc_Point p = points[i];
    if (p.value < 0 || p.x < 0) continue;
    NSPoint at = NSMakePoint(left + p.x * width, top + (1 - p.y) * height);
    if (!p.join || !line.elementCount) {
      [line moveToPoint:at];
      first = at.x;
      [area moveToPoint:at];
    } else {
      [line lineToPoint:at];
      [area lineToPoint:at];
    }
    if (i + 1 == count || !points[i + 1].join || points[i + 1].value < 0) {
      [area lineToPoint:NSMakePoint(at.x, top + height)];
      [area lineToPoint:NSMakePoint(first, top + height)];
      [area closePath];
      box(NSMakeRect(at.x - 3, at.y - 3, 6, 6), 3, color);
    }
    CGFloat distance = fabs(at.x - mouse.x);
    if (hovering && distance < nearest) {
      selected = i;
      nearest = distance;
    }
  }
  if (!line.elementCount) {
    text(@"No readings in this range", w / 2, h / 2, 12, MUTED, false, true);
    return;
  }
  NSGradient *fill =
      [[NSGradient alloc] initWithStartingColor:[color colorWithAlphaComponent:.24]
                                    endingColor:[color colorWithAlphaComponent:.015]];
  [fill drawInBezierPath:area angle:90];
  [color setStroke];
  [line stroke];
  if (selected < 0) return;
  mfc_Point p = points[selected];
  double x = left + p.x * width, y = top + (1 - p.y) * height;
  box(NSMakeRect(x - .5, top, 1, height), 0, [color colorWithAlphaComponent:.6]);
  box(NSMakeRect(x - 5, y - 5, 10, 10), 5, RAISED);
  box(NSMakeRect(x - 3.5, y - 3.5, 7, 7), 3.5, color);
  NSString *stamp =
      curve ? [NSString stringWithFormat:@"%.0f °C", p.time]
            : [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:p.time]
                                             dateStyle:model.hours > 24 ? NSDateFormatterShortStyle
                                                                        : NSDateFormatterNoStyle
                                             timeStyle:NSDateFormatterShortStyle];
  NSString *unit = curve ? @"%" : self.item.identifier == 1 ? @"°C" : @"RPM";
  NSString *value =
      [NSString stringWithFormat:self.item.identifier == 2 ? @"%.0f" : @"%.1f", p.value];
  box(NSMakeRect(w - 198, 7, 191, 26), 5, RAISED);
  text([NSString stringWithFormat:@"%@  ·  %@ %@", stamp, value, unit], w - 102, 12, 11, color,
       true, true);
}
@end

static NSString *label(Item *item) {
  switch (item.identifier) {
    case 100:
      return warning ?: @"Waiting for confirmation of Apple automatic.";
    case 101: {
      mfc_Controller p = response.pid;
      if (model.demo)
        return @"Simulated fan readings. Live PID telemetry requires the installed helper.";
      if (!p.mode) return @"Waiting for the next control sample…";
      NSString *limit = p.emergency             ? @"Emergency"
                        : p.output_limited      ? @"Output capped"
                        : p.integration_limited ? @"Integration held"
                                                : @"Tracking";
      return [NSString stringWithFormat:@"%.1f °C filtered  ·  %.0f °C setpoint  ·  %.0f%% demand\n"
                                        @"P %+.3f    I %+.3f    D %+.3f\n"
                                        @"Kp %.3f    Ki %.4f    Kd %.3f\n"
                                        @"%+.1f °C error  ·  %.2f °C/s  ·  %.1f s sample\n%@",
                                        p.filtered, p.setpoint, 100 * p.requested, p.proportional,
                                        p.integral, p.derivative, p.kp, p.ki, p.kd,
                                        p.filtered - p.setpoint, p.rate, p.interval, limit];
    }
    case 102:
      return model.demo         ? @"Demo · hardware control disabled"
             : model.registered ? @"Enabled"
             : installed()      ? @"Disabled"
                                : @"Install in Applications to enable control";
    case 103:
      return
          [NSString stringWithFormat:@"Mac Fan Controller  ·  %@",
                                     [NSBundle.mainBundle
                                         objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
                                         ?: @"Development"];
    case 104:
      return @"Waiting for firmware confirmation…";
    case 105:
      return model.demo       ? @"Simulated readings  ·  No hardware writes"
             : model.temp < 0 ? @"Waiting for sensor readings"
                              : @"Live  ·  Updates every 2 seconds";
    case 106:
    case 107: {
      double peak = 0;
      for (int i = 0; i < latest.sensors; i++)
        if ((latest.keys[i][1] == 'g') == (item.identifier == 107))
          peak = MAX(peak, latest.temperatures[i]);
      return peak ? [NSString stringWithFormat:@"%.1f °C", peak] : @"—";
    }
    default:
      return item.text;
  }
}
static void addItem(Item *item) {
  NSRect r = item.frame;
  int kind = item.kind, ident = item.identifier;
  double value = item.value;
  Canvas *parent = root;
  if (r.origin.y < 0)
    r.origin.y += 610;
  else if (r.origin.y >= 106) {
    parent = body;
    r.origin.y -= 106;
  }
  if (kind == 4) {
    [parent addSubview:[[Canvas alloc] initWithFrame:r]];
    return;
  }
  if (kind == 5) {
    Choice *button = [[Choice alloc] initWithFrame:r];
    button.title = item.text;
    button.bordered = NO;
    button.tag = ident;
    button.selected = value > 0;
    button.enabled = value >= 0;
    button.target = root;
    button.action = @selector(choose:);
    [button setAccessibilityLabel:item.text];
    [button setAccessibilityValue:@(button.selected)];
    [parent addSubview:button];
    return;
  }
  if (kind == 6 || kind == 8) {
    NSControl *control;
    if (kind == 6) {
      NSSwitch *toggle = [NSSwitch new];
      toggle.state = value > 0 ? NSControlStateValueOn : NSControlStateValueOff;
      [toggle sizeToFit];
      [toggle setFrameOrigin:NSMakePoint(NSMaxX(r) - NSWidth(toggle.frame),
                                         NSMidY(r) - NSHeight(toggle.frame) / 2)];
      control = toggle;
      r.origin.y += 7;
      r.size.width -= 65;
    } else {
      NSSlider *slider = [NSSlider sliderWithValue:value
                                          minValue:0
                                          maxValue:1
                                            target:nil
                                            action:nil];
      slider.frame = r;
      slider.continuous = NO;
      slider.enabled = !model.busy && !model.recovery;
      control = slider;
    }
    control.tag = ident;
    if (kind == 6) control.enabled = value >= 0;
    control.target = root;
    control.action = @selector(choose:);
    [control setAccessibilityLabel:item.text];
    [parent addSubview:control];
    if (kind == 8) return;
  }
  if (kind == 7 || kind == 9 || kind >= 11) {
    Graphic *g = [[Graphic alloc] initWithFrame:r];
    g.item = item;
    if (kind == 9) {
      double end = NSDate.date.timeIntervalSince1970;
      g->count = history(g->points, ident, end);
      g->axis = mfc_plot(g->points, g->count, ident, end, model.hours, 0);
    }
    [g setAccessibilityLabel:item.text];
    [parent addSubview:g];
    return;
  }
  NSTextField *field = [NSTextField wrappingLabelWithString:label(item)];
  field.frame = r;
  field.font =
      [NSFont monospacedDigitSystemFontOfSize:kind == 0   ? 17
                                              : kind == 3 ? 26
                                              : kind == 2 ? 12
                                                          : 13
                                       weight:kind == 0 || kind == 3 ? NSFontWeightSemibold
                                                                     : NSFontWeightRegular];
  field.textColor = kind == 10  ? NSColor.systemOrangeColor
                    : kind == 2 ? NSColor.secondaryLabelColor
                                : FG;
  if (value == 1 && kind != 6) field.alignment = NSTextAlignmentRight;
  [parent addSubview:field];
}
NSView *panel(void) {
  if (root) return root;
  root = [[Canvas alloc] initWithFrame:NSMakeRect(0, 0, 440, 610)];
  root.base = YES;
  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 106, 440, 464)];
  scroll.drawsBackground = NO;
  scroll.hasVerticalScroller = YES;
  scroll.autohidesScrollers = YES;
  scroll.scrollerStyle = NSScrollerStyleOverlay;
  body = [[Canvas alloc] initWithFrame:scroll.bounds];
  body.base = YES;
  scroll.documentView = body;
  [root addSubview:scroll];
  return root;
}
void render(void) {
  panel();
  static int previous;
  CGFloat offset = previous == model.tab ? scroll.contentView.bounds.origin.y : 0;
  static bool expanded;
  bool showDetails = model.tab == 1 && model.mode >= 1 && model.mode <= 3 && model.details;
  if (showDetails != expanded) offset = showDetails ? 390 : 0;
  expanded = showDetails;
  previous = model.tab;
  items = [NSMutableArray array];
  int bottom = mfc_ui_render(&model, displayFans, latest.count);
  if (!bottom || blood_last_trap_code()) return;
  for (NSView *view in root.subviews.copy)
    if (view != scroll) [view removeFromSuperview];
  body.subviews = @[];
  [body setFrameSize:NSMakeSize(440, MAX(464, bottom - 106))];
  for (Item *item in items) addItem(item);
  [body scrollPoint:NSMakePoint(0, MIN(offset, NSHeight(body.frame) - 464))];
}
static void capture(NSString *name) {
  NSBitmapImageRep *bmp = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
  [root cacheDisplayInRect:root.bounds toBitmapImageRep:bmp];
  NSData *png = [bmp representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  if (![png writeToFile:[dataPath
                            stringByAppendingPathComponent:[name stringByAppendingString:@".png"]]
             atomically:YES])
    abort();
}
void checkMenu(void) {
  NSWindow *window = [[NSWindow alloc] initWithContentRect:panel().frame
                                                 styleMask:NSWindowStyleMaskBorderless
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  window.contentView = root;
  perform(11, 0);
  assert(model.mode == 1);
  capture(@"performance");
  perform(6, 0);
  assert(model.details);
  perform(6, 0);
  assert(!model.details);
  perform(15, 0);
  perform(20, .7);
  assert(model.mode == 5 && displayFans[1].fraction == .7);
  capture(@"manual");
  perform(10, 0);
  perform(2, 0);
  perform(31, 0);
  assert(model.hours == 6);
  capture(@"history");
  perform(3, 0);
  perform(44, 0);
  assert(model.days == 1);
  capture(@"settings");
  model.fanless = true;
  latest.count = 0;
  perform(1, 0);
  capture(@"monitor");
  perform(3, 0);
  capture(@"passive-settings");
  root.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
  perform(1, 0);
  capture(@"light");
  assert(!pending && !warning && !blood_last_trap_code());
  puts("Menu and demo checks passed");
}
