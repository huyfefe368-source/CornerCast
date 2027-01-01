// Adapted from Lessica/TrollSpeed a609be2, HUDApp, HUDHelper and HUDMainApplicationDelegate.
// MIT, see LICENSE-TrollSpeed.txt. This process only manages the visible crop controls.
#import "Bridge.h"
#import "HUDMainWindow.h"
#import "../../Shared/CastPaths.h"
#import <CommonCrypto/CommonKeyDerivation.h>
#import <notify.h>
#import <spawn.h>
#import <dlfcn.h>
#import <crt_externs.h>

NSData *CastKey(NSString *code) {
    NSData *p=[code.precomposedStringWithCanonicalMapping dataUsingEncoding:NSUTF8StringEncoding];
    NSData *salt=[@"CornerCast/v3" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *key=[NSMutableData dataWithLength:16];
    CCKeyDerivationPBKDF(kCCPBKDF2,p.bytes,p.length,salt.bytes,salt.length,kCCPRFHmacAlgSHA256,100000,key.mutableBytes,16);
    return key;
}
void StopHUD(void) { notify_post("dev.corner.cast.dismiss"); }
int StartHUD(void) {
    StopHUD();
    const char *path=NSBundle.mainBundle.executablePath.fileSystemRepresentation;
    char *args[]={(char *)path,"-hud",NULL};
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_setpgroup(&attr,0);
    posix_spawnattr_setflags(&attr,POSIX_SPAWN_SETPGROUP);
    pid_t pid;
    int rc=posix_spawn(&pid,path,NULL,&attr,args,*_NSGetEnviron());
    posix_spawnattr_destroy(&attr);
    return rc;
}

@interface UIApplication (Cast)
- (void)_accessibilityInit;
- (void)__completeAndRunAsPlugin;
@end
@interface UIWindow (Cast)
- (unsigned)_contextId;
@end
@interface NSObject (Cast)
- (void)registerWindowWithContextID:(unsigned)context atLevel:(double)level;
@end
// Touch representation and HID callback from TrollSpeed HUDApp.mm, adapted
// to drive only these controls. No synthetic events are sent to another app.
typedef struct __IOHIDEvent *CastHIDEvent;
typedef struct __IOHIDService *CastHIDService;
@interface CastTouch : NSObject
+ (instancetype)representationWithHIDEvent:(CastHIDEvent)event hidStreamIdentifier:(NSString *)identifier;
@property(nonatomic,readonly) BOOL isTouchDown;
@property(nonatomic,readonly) BOOL isMove;
@property(nonatomic,readonly) BOOL isLift;
@property(nonatomic,readonly) BOOL isCancel;
@property(nonatomic,readonly) CGPoint location;
@property(nonatomic,readonly) id handInfo;
@end
@interface NSObject (CastHand)
- (NSArray *)paths;
- (unsigned char)pathIdentity;
@end
@interface FBSOrientationUpdate : NSObject
- (long long)orientation;
@end
@interface FBSOrientationObserver : NSObject
- (void)setHandler:(void (^)(FBSOrientationUpdate *))handler;
- (long long)activeInterfaceOrientation;
@end

typedef NS_ENUM(NSInteger, CastDrag) {
    CastDragNone, CastDragBubble, CastDragMove, CastDragDraw,
    CastDragTopLeft, CastDragTopRight, CastDragBottomLeft, CastDragBottomRight,
    CastDragSave, CastDragCancel, CastDragFull, CastDragRotate
};

@interface CastWindow : HUDMainWindow
@property(nonatomic,strong) UIButton *bubble;
@property(nonatomic,strong) UIView *box;
@property(nonatomic,strong) NSArray<UIView *> *handles;
@property(nonatomic,strong) CAShapeLayer *shade;
@property(nonatomic,strong) NSArray<UIButton *> *buttons;
@property(nonatomic,strong) UILabel *hint;
@property(nonatomic) BOOL editing;
@property(nonatomic) CGPoint start;
@property(nonatomic) CGPoint initialCenter;
@property(nonatomic) CGRect initialBox;
@property(nonatomic) unsigned char finger;
@property(nonatomic) CastDrag action;
@property(nonatomic) BOOL moved;
@property(nonatomic) NSInteger turns;
@property(nonatomic) UIInterfaceOrientation orientation;
- (void)controls;
- (void)touchAtScreenPoint:(CGPoint)point finger:(unsigned char)finger phase:(UITouchPhase)phase;
- (void)rotate:(UIInterfaceOrientation)orientation;
@end

static CGFloat Clamp(CGFloat value, CGFloat lower, CGFloat upper) {
    return MIN(upper, MAX(lower,value));
}

@implementation CastWindow
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e {
    return self.editing || CGRectContainsPoint(self.bubble.frame,[self.rootViewController.view convertPoint:p fromView:self]);
}

- (void)showBox:(CGRect)box {
    self.box.frame = box;
    CGPoint corners[] = {{CGRectGetMinX(box),CGRectGetMinY(box)},
                         {CGRectGetMaxX(box),CGRectGetMinY(box)},
                         {CGRectGetMinX(box),CGRectGetMaxY(box)},
                         {CGRectGetMaxX(box),CGRectGetMaxY(box)}};
    for (NSUInteger i=0; i<self.handles.count; ++i) self.handles[i].center=corners[i];
    UIBezierPath *mask = [UIBezierPath bezierPathWithRect:self.rootViewController.view.bounds];
    [mask appendPath:[UIBezierPath bezierPathWithRect:box]];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shade.path = mask.CGPath;
    [CATransaction commit];
}

- (void)edit {
    self.editing = YES;
    self.bubble.hidden = YES;
    CGRect region = CGRectMake(0.12,0.12,0.76,0.76);
    NSInteger turns = 0;
    NSURL *url = CastDirectory();
    if (url) ReadCastRegion(url,&region,&turns);
    self.turns = turns;
    CGSize size = self.rootViewController.view.bounds.size;
    [self showBox:CGRectMake(region.origin.x*size.width,region.origin.y*size.height,
                             region.size.width*size.width,region.size.height*size.height)];
    self.box.hidden = self.shade.hidden = self.hint.hidden = NO;
    for (UIView *item in [self.handles arrayByAddingObjectsFromArray:self.buttons]) item.hidden = NO;
    [self updateHint];
}

- (void)updateHint {
    NSString *angle = self.turns ? [NSString stringWithFormat:@" · Xoay %ld°",(long)(self.turns*90)] : @"";
    self.hint.text = [@"Kéo khung hoặc chấm ở góc" stringByAppendingString:angle];
}

- (void)closeEditor {
    self.editing = NO;
    self.finger = 0;
    self.bubble.hidden = NO;
    self.box.hidden = self.shade.hidden = self.hint.hidden = YES;
    for (UIView *item in [self.handles arrayByAddingObjectsFromArray:self.buttons]) item.hidden = YES;
}

- (void)commit {
    CGRect r = self.box.frame;
    CGSize size = self.rootViewController.view.bounds.size;
    CGRect area = CGRectMake(r.origin.x/size.width,r.origin.y/size.height,
                             r.size.width/size.width,r.size.height/size.height);
    if (SaveCastRegion(area,self.turns)) [self closeEditor];
    else self.hint.text = @"Chưa lưu được vùng. Thử lại trong CornerCast.";
}

- (void)layoutControls {
    CGSize size = self.rootViewController.view.bounds.size;
    CGFloat width = MIN(92,(size.width-40)/4);
    CGFloat left = (size.width-width*4-18)/2;
    CGFloat top = size.width > size.height ? 12 : 58;
    for (NSUInteger i=0; i<self.buttons.count; ++i)
        self.buttons[i].frame = CGRectMake(left+i*(width+6),top,width,42);
    self.hint.frame = CGRectMake(0,top+43,size.width,28);
    self.bubble.center = CGPointMake(Clamp(self.bubble.center.x,28,size.width-28),
                                     Clamp(self.bubble.center.y,28,size.height-28));
}

- (void)rotate:(UIInterfaceOrientation)orientation {
    if (orientation < UIInterfaceOrientationPortrait || orientation > UIInterfaceOrientationLandscapeRight) return;
    UIView *view = self.rootViewController.view;
    CGRect previous = view.bounds;
    CGRect draft = self.box.frame;
    CGRect bounds = self.bounds;
    CGFloat angle = 0;
    switch (orientation) {
        case UIInterfaceOrientationLandscapeLeft: angle = -M_PI_2; break;
        case UIInterfaceOrientationLandscapeRight: angle = M_PI_2; break;
        case UIInterfaceOrientationPortraitUpsideDown: angle = M_PI; break;
        default: break;
    }
    if (UIInterfaceOrientationIsLandscape(orientation))
        bounds.size = CGSizeMake(self.bounds.size.height,self.bounds.size.width);
    view.bounds = bounds;
    view.center = CGPointMake(CGRectGetMidX(self.bounds),CGRectGetMidY(self.bounds));
    view.transform = CGAffineTransformMakeRotation(angle);
    self.finger = 0;
    self.orientation = orientation;
    SaveCastOrientation(orientation);
    [self layoutControls];
    if (self.editing && previous.size.width > 0 && previous.size.height > 0) {
        [self showBox:CGRectApplyAffineTransform(draft,CGAffineTransformMakeScale(bounds.size.width/previous.size.width,
                                                                                 bounds.size.height/previous.size.height))];
    }
}

- (CastDrag)actionAt:(CGPoint)point {
    if (!self.editing)
        return CGRectContainsPoint(self.bubble.frame,point) ? CastDragBubble : CastDragNone;

    CastDrag actions[] = {CastDragCancel,CastDragFull,CastDragRotate,CastDragSave};
    for (NSUInteger i=0; i<self.buttons.count; ++i)
        if (CGRectContainsPoint(self.buttons[i].frame,point)) return actions[i];

    CastDrag nearest = CastDragNone;
    CGFloat distance = 27;
    for (NSUInteger i=0; i<self.handles.count; ++i) {
        CGPoint center = self.handles[i].center;
        CGFloat offset = hypot(point.x-center.x,point.y-center.y);
        if (offset < distance) {
            nearest = CastDragTopLeft+i;
            distance = offset;
        }
    }
    if (nearest != CastDragNone) return nearest;
    return CGRectContainsPoint(self.box.frame,point) ? CastDragMove : CastDragDraw;
}

- (void)dragBoxTo:(CGPoint)point {
    CGSize size = self.rootViewController.view.bounds.size;
    CGFloat dx = point.x-self.start.x, dy = point.y-self.start.y;
    CGRect box = self.initialBox;
    if (self.action == CastDragMove) {
        box.origin.x = Clamp(box.origin.x+dx,0,size.width-box.size.width);
        box.origin.y = Clamp(box.origin.y+dy,0,size.height-box.size.height);
    } else if (self.action == CastDragDraw) {
        CGFloat x = Clamp(point.x,0,size.width), y = Clamp(point.y,0,size.height);
        box = CGRectMake(MIN(self.start.x,x),MIN(self.start.y,y),fabs(x-self.start.x),fabs(y-self.start.y));
        if (box.size.width < 22 || box.size.height < 22) return;
    } else {
        CGFloat left = CGRectGetMinX(box), right = CGRectGetMaxX(box);
        CGFloat top = CGRectGetMinY(box), bottom = CGRectGetMaxY(box);
        CGFloat minimumWidth = MIN(box.size.width,22), minimumHeight = MIN(box.size.height,22);
        if (self.action == CastDragTopLeft || self.action == CastDragBottomLeft)
            left = Clamp(left+dx,0,right-minimumWidth);
        else right = Clamp(right+dx,left+minimumWidth,size.width);
        if (self.action == CastDragTopLeft || self.action == CastDragTopRight)
            top = Clamp(top+dy,0,bottom-minimumHeight);
        else bottom = Clamp(bottom+dy,top+minimumHeight,size.height);
        box = CGRectMake(left,top,right-left,bottom-top);
    }
    [self showBox:box];
}

- (void)touchAtScreenPoint:(CGPoint)screenPoint finger:(unsigned char)finger phase:(UITouchPhase)phase {
    UIView *view = self.rootViewController.view;
    CGPoint p = [view convertPoint:screenPoint fromView:self];
    if (phase == UITouchPhaseBegan) {
        if (self.finger) return;
        self.action = [self actionAt:p];
        if (self.action == CastDragNone) return;
        self.finger = finger;
        self.start = p;
        self.initialCenter = self.bubble.center;
        self.initialBox = self.box.frame;
        self.moved = NO;
        return;
    }
    if (self.finger != finger) return;
    if (phase == UITouchPhaseCancelled) { self.finger = 0; return; }
    CGFloat dx = p.x-self.start.x, dy = p.y-self.start.y;
    self.moved = self.moved || hypot(dx,dy)>6;
    CGSize size = view.bounds.size;
    if (self.action == CastDragBubble && self.moved)
        self.bubble.center = CGPointMake(Clamp(self.initialCenter.x+dx,28,size.width-28),
                                         Clamp(self.initialCenter.y+dy,28,size.height-28));
    if (self.moved && self.action >= CastDragMove && self.action <= CastDragBottomRight)
        [self dragBoxTo:p];

    if (phase != UITouchPhaseEnded) return;
    self.finger = 0;
    if (self.moved || self.action != [self actionAt:p]) return;
    switch (self.action) {
        case CastDragBubble: [self edit]; break;
        case CastDragSave: [self commit]; break;
        case CastDragCancel: [self closeEditor]; break;
        case CastDragFull: [self showBox:view.bounds]; break;
        case CastDragRotate: self.turns = (self.turns+2)%4; [self updateHint]; break;
        default: break;
    }
}

- (UIButton *)button:(NSString *)title {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.9];
    button.layer.cornerRadius = 13;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [button setTitle:title forState:UIControlStateNormal];
    [self.rootViewController.view addSubview:button];
    return button;
}

- (void)controls {
    UIView *view = self.rootViewController.view;
    view.backgroundColor = UIColor.clearColor;
    self.shade = [CAShapeLayer layer];
    self.shade.fillRule = kCAFillRuleEvenOdd;
    self.shade.fillColor = [UIColor colorWithWhite:0 alpha:0.47].CGColor;
    [view.layer addSublayer:self.shade];

    self.box = [UIView new];
    self.box.layer.borderColor = UIColor.systemTealColor.CGColor;
    self.box.layer.borderWidth = 2;
    [view addSubview:self.box];
    NSMutableArray *handles = [NSMutableArray array];
    for (NSUInteger i=0; i<4; ++i) {
        UIView *handle = [[UIView alloc] initWithFrame:CGRectMake(0,0,18,18)];
        handle.backgroundColor = UIColor.systemTealColor;
        handle.layer.borderColor = UIColor.whiteColor.CGColor;
        handle.layer.borderWidth = 2;
        handle.layer.cornerRadius = 9;
        [view addSubview:handle];
        [handles addObject:handle];
    }
    self.handles = handles;
    self.bubble = [self button:@"✥"];
    self.bubble.frame = CGRectMake(12,110,52,52);
    self.bubble.layer.cornerRadius = 26;
    self.bubble.titleLabel.font = [UIFont boldSystemFontOfSize:28];
    UIButton *save = [self button:@"Áp dụng"];
    save.backgroundColor = UIColor.systemBlueColor;
    self.buttons = @[[self button:@"Hủy"],[self button:@"Toàn bộ"],[self button:@"Xoay 180°"],save];
    self.hint = [UILabel new];
    self.hint.font = [UIFont boldSystemFontOfSize:13];
    self.hint.textColor = UIColor.whiteColor;
    self.hint.textAlignment = NSTextAlignmentCenter;
    self.hint.layer.shadowColor = UIColor.blackColor.CGColor;
    self.hint.layer.shadowOpacity = 1;
    self.hint.layer.shadowRadius = 3;
    [view addSubview:self.hint];
    [self layoutControls];
    [self closeEditor];
}
@end

@interface CastDelegate : UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) id host;
@property(nonatomic,strong) FBSOrientationObserver *orientationObserver;
@property(nonatomic,strong) NSTimer *orientationHeartbeat;
@end
@implementation CastDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    CastWindow *w=[[CastWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window=w;
    w.rootViewController=[UIViewController new];
    w.windowLevel=10000010;
    w.backgroundColor=UIColor.clearColor;
    [w makeKeyAndVisible];
    [w controls];
    self.host=[NSClassFromString(@"SBSAccessibilityWindowHostingController") new];
    [self.host registerWindowWithContextID:w._contextId atLevel:w.windowLevel];
    self.orientationObserver=[NSClassFromString(@"FBSOrientationObserver") new];
    __weak CastWindow *weakWindow=w;
    [self.orientationObserver setHandler:^(FBSOrientationUpdate *update) {
        UIInterfaceOrientation orientation=(UIInterfaceOrientation)[update orientation];
        dispatch_async(dispatch_get_main_queue(),^{ [weakWindow rotate:orientation]; });
    }];
    if ([self.orientationObserver respondsToSelector:@selector(activeInterfaceOrientation)]) {
        [w rotate:(UIInterfaceOrientation)self.orientationObserver.activeInterfaceOrientation];
    }
    self.orientationHeartbeat = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        CastWindow *window = weakWindow;
        if (window.orientation) SaveCastOrientation(window.orientation);
    }];
    return YES;
}
@end

static void HUDTouch(void *target, void *context, CastHIDService service, CastHIDEvent event) {
    @autoreleasepool {
        Class representation=NSClassFromString(@"AXEventRepresentation");
        CastTouch *touch=[representation representationWithHIDEvent:event hidStreamIdentifier:@"UIApplicationEvents"];
        unsigned char finger=[[[touch.handInfo paths] firstObject] pathIdentity];
        if (!finger) return;
        UITouchPhase phase;
        if (touch.isTouchDown) phase=UITouchPhaseBegan;
        else if (touch.isMove) phase=UITouchPhaseMoved;
        else if (touch.isCancel) phase=UITouchPhaseCancelled;
        else if (touch.isLift) phase=UITouchPhaseEnded;
        else return;
        CGPoint point=touch.location;
        dispatch_async(dispatch_get_main_queue(), ^{
            CastDelegate *delegate=(CastDelegate *)UIApplication.sharedApplication.delegate;
            [(CastWindow *)delegate.window touchAtScreenPoint:point finger:finger phase:phase];
        });
    }
}

void RunHUD(void) {
    @autoreleasepool {
        int token;
        notify_register_dispatch("dev.corner.cast.dismiss",&token,dispatch_get_main_queue(),^(int t){exit(0);});
        for (NSString *name in @[@"SpringBoardServices",@"GraphicsServices",@"BackBoardServices",@"AccessibilityUtilities",@"FrontBoardServices"]) {
            NSString *path=[NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@",name,name];
            dlopen(path.UTF8String,RTLD_LAZY|RTLD_GLOBAL);
        }
        [UIScreen class];
        CFRunLoopGetCurrent();
        #define CALL(name,type,...) do { void *fn=dlsym(RTLD_DEFAULT,#name); if (!fn) exit(2); ((void (*)type)fn)(__VA_ARGS__); } while (0)
        CALL(GSInitialize,(void));
        CALL(BKSDisplayServicesStart,(void));
        CALL(UIApplicationInitialize,(void));
        CALL(UIApplicationInstantiateSingleton,(id),UIApplication.class);
        static CastDelegate *delegate;
        delegate=[CastDelegate new];
        UIApplication.sharedApplication.delegate=delegate;
        [UIApplication.sharedApplication _accessibilityInit];
        typedef void (*HIDCallback)(void *,void *,CastHIDService,CastHIDEvent);
        CALL(BKSHIDEventRegisterEventCallback,(HIDCallback),HUDTouch);
        CALL(GSEventInitialize,(Boolean),false);
        CALL(GSEventPushRunLoopMode,(CFStringRef),kCFRunLoopDefaultMode);
        [UIApplication.sharedApplication __completeAndRunAsPlugin];
        CFRunLoopRun();
    }
}
