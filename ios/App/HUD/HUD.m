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
static NSURL *cropFile(void) {
    return [CastDirectory() URLByAppendingPathComponent:@"region.plist"];
}
void SetCrop(CGRect rect) {
    [@[@(rect.origin.x),@(rect.origin.y),@(rect.size.width),@(rect.size.height)] writeToURL:cropFile() atomically:YES];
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
@end

@interface CastWindow : HUDMainWindow
@property(nonatomic,strong) UIView *bubble;
@property(nonatomic,strong) UIView *box;
@property(nonatomic,strong) UIButton *apply;
@property(nonatomic) BOOL editing;
@property(nonatomic) CGPoint start;
@property(nonatomic) CGPoint initialCenter;
@property(nonatomic) unsigned char finger;
@property(nonatomic) NSInteger action;
@property(nonatomic) BOOL moved;
- (void)touchAtScreenPoint:(CGPoint)point finger:(unsigned char)finger phase:(UITouchPhase)phase;
- (void)rotate:(UIInterfaceOrientation)orientation;
@end
@implementation CastWindow
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e {
    return self.editing || CGRectContainsPoint(self.bubble.frame,[self.rootViewController.view convertPoint:p fromView:self]);
}
- (void)edit {
    self.editing=YES;
    self.bubble.hidden=YES;
    NSArray *r=[NSArray arrayWithContentsOfURL:cropFile()];
    if (r.count==4) {
        CGFloat w=self.rootViewController.view.bounds.size.width,h=self.rootViewController.view.bounds.size.height;
        self.box.frame=CGRectMake([r[0] doubleValue]*w,[r[1] doubleValue]*h,[r[2] doubleValue]*w,[r[3] doubleValue]*h);
    }
    self.box.hidden=NO;
    self.apply.hidden=NO;
}
- (void)commit {
    CGRect r=self.box.frame;
    CGFloat w=self.rootViewController.view.bounds.size.width,h=self.rootViewController.view.bounds.size.height;
    if (r.size.width>=16 && r.size.height>=16)
        SetCrop(CGRectMake(r.origin.x/w,r.origin.y/h,r.size.width/w,r.size.height/h));
    self.editing=NO;
    self.bubble.hidden=NO;
    self.box.hidden=YES;
    self.apply.hidden=YES;
}
- (void)rotate:(UIInterfaceOrientation)orientation {
    UIView *view=self.rootViewController.view;
    CGRect bounds=self.bounds;
    CGFloat angle=0;
    switch (orientation) {
        case UIInterfaceOrientationLandscapeLeft: angle=-M_PI_2; break;
        case UIInterfaceOrientationLandscapeRight: angle=M_PI_2; break;
        case UIInterfaceOrientationPortraitUpsideDown: angle=M_PI; break;
        default: break;
    }
    if (UIInterfaceOrientationIsLandscape(orientation))
        bounds.size=CGSizeMake(self.bounds.size.height,self.bounds.size.width);
    view.bounds=bounds;
    view.center=CGPointMake(CGRectGetMidX(self.bounds),CGRectGetMidY(self.bounds));
    view.transform=CGAffineTransformMakeRotation(angle);
    self.finger=0;
    if (self.editing) [self edit];
}
- (void)touchAtScreenPoint:(CGPoint)screenPoint finger:(unsigned char)finger phase:(UITouchPhase)phase {
    UIView *view=self.rootViewController.view;
    CGPoint p=[view convertPoint:screenPoint fromView:self];
    if (phase==UITouchPhaseBegan) {
        if (self.finger) return;
        if (self.editing) self.action=CGRectContainsPoint(self.apply.frame,p) ? 2 : 3;
        else if (CGRectContainsPoint(self.bubble.frame,p)) self.action=1;
        else return;
        self.finger=finger;
        self.start=p;
        self.initialCenter=self.bubble.center;
        self.moved=NO;
        return;
    }
    if (self.finger!=finger) return;
    if (phase==UITouchPhaseCancelled) { self.finger=0; return; }
    CGFloat w=view.bounds.size.width,h=view.bounds.size.height;
    CGFloat dx=p.x-self.start.x,dy=p.y-self.start.y;
    self.moved=self.moved || hypot(dx,dy)>6;
    if (self.action==1 && self.moved)
        self.bubble.center=CGPointMake(MAX(26,MIN(w-26,self.initialCenter.x+dx)),
                                       MAX(28,MIN(h-28,self.initialCenter.y+dy)));
    if (self.action==3 && self.moved) {
        p.x=MAX(0,MIN(w,p.x));
        p.y=MAX(0,MIN(h,p.y));
        self.box.frame=CGRectMake(MIN(p.x,self.start.x),MIN(p.y,self.start.y),fabs(p.x-self.start.x),fabs(p.y-self.start.y));
    }
    if (phase==UITouchPhaseEnded) {
        self.finger=0;
        if (self.action==1 && !self.moved) [self edit];
        if (self.action==2 && CGRectContainsPoint(self.apply.frame,p)) [self commit];
    }
}
- (void)controls {
    UIView *v=self.rootViewController.view;
    v.backgroundColor=UIColor.clearColor;
    self.box=[[UIView alloc] initWithFrame:CGRectMake(0,0,self.bounds.size.width/2,self.bounds.size.height/2)];
    self.box.layer.borderColor=UIColor.systemTealColor.CGColor;
    self.box.layer.borderWidth=3;
    self.box.backgroundColor=[UIColor.systemTealColor colorWithAlphaComponent:.14];
    self.box.hidden=YES;
    [v addSubview:self.box];
    UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];
    b.frame=CGRectMake(12,110,52,52);
    b.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.78];
    b.layer.cornerRadius=26;
    [b setTitle:@"✥" forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:28];
    [v addSubview:b];
    self.bubble=b;
    self.apply=[UIButton buttonWithType:UIButtonTypeCustom];
    self.apply.frame=CGRectMake(20,54,220,44);
    self.apply.backgroundColor=UIColor.systemBlueColor;
    self.apply.layer.cornerRadius=15;
    [self.apply setTitle:@"Kéo chọn vùng • Xong" forState:UIControlStateNormal];
    self.apply.hidden=YES;
    [v addSubview:self.apply];
}
@end

@interface CastDelegate : UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) id host;
@property(nonatomic,strong) FBSOrientationObserver *orientationObserver;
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
