// Adapted from Lessica/TrollSpeed a609be2, HUDApp, HUDHelper and HUDMainApplicationDelegate.
// MIT, see LICENSE-TrollSpeed.txt. This process only manages the visible crop controls.
#import "Bridge.h"
#import "HUDMainWindow.h"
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
    return [[[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:@"group.dev.corner.cast"] URLByAppendingPathComponent:@"region.plist"];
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
// Native event routing adapted from TrollSpeed HUDMainApplication.mm.
// Restrict interaction to our own window. No global input callback.
@interface NSObject (CastEvents)
- (void)_installEventRunLoopSources:(CFRunLoopRef)loop;
@end
@interface CastApplication : UIApplication
@end
@implementation CastApplication
- (instancetype)init {
    self=[super init];
    if (self) {
        @try {
            id dispatcher=[self valueForKey:@"eventDispatcher"];
            if ([dispatcher respondsToSelector:@selector(_installEventRunLoopSources:)]) {
                [dispatcher _installEventRunLoopSources:CFRunLoopGetMain()];
                id fetcher=[NSClassFromString(@"UIEventFetcher") new];
                if (fetcher) {
                    [dispatcher setValue:fetcher forKey:@"eventFetcher"];
                    [fetcher setValue:dispatcher forKey:@"eventFetcherSink"];
                    [self setValue:fetcher forKey:@"eventFetcher"];
                }
            }
        } @catch (NSException *exception) {
            NSLog(@"CornerCast HUD: default event routing");
        }
    }
    return self;
}
@end

@interface CastWindow : HUDMainWindow
@property(nonatomic,strong) UIView *bubble;
@property(nonatomic,strong) UIView *box;
@property(nonatomic,strong) UIButton *apply;
@property(nonatomic) BOOL editing;
@property(nonatomic) CGPoint start;
@end
@implementation CastWindow
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e {
    return self.editing || CGRectContainsPoint(self.bubble.frame,p);
}
- (void)edit {
    self.editing=YES;
    self.bubble.hidden=YES;
    NSArray *r=[NSArray arrayWithContentsOfURL:cropFile()];
    if (r.count==4) {
        CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
        self.box.frame=CGRectMake([r[0] doubleValue]*w,[r[1] doubleValue]*h,[r[2] doubleValue]*w,[r[3] doubleValue]*h);
    }
    self.box.hidden=NO;
    self.apply.hidden=NO;
}
- (void)commit {
    CGRect r=self.box.frame;
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    if (r.size.width>=16 && r.size.height>=16)
        SetCrop(CGRectMake(r.origin.x/w,r.origin.y/h,r.size.width/w,r.size.height/h));
    self.editing=NO;
    self.bubble.hidden=NO;
    self.box.hidden=YES;
    self.apply.hidden=YES;
}
- (void)moveControl:(UIPanGestureRecognizer *)g {
    CGPoint p=[g locationInView:self];
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    if (self.editing) {
        p.x=MAX(0,MIN(w,p.x)); p.y=MAX(0,MIN(h,p.y));
        if (g.state==UIGestureRecognizerStateBegan) self.start=p;
        self.box.frame=CGRectMake(MIN(p.x,self.start.x),MIN(p.y,self.start.y),fabs(p.x-self.start.x),fabs(p.y-self.start.y));
    } else {
        self.bubble.center=CGPointMake(MAX(26,MIN(w-26,p.x)),MAX(55,MIN(h-45,p.y)));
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
    [b addTarget:self action:@selector(edit) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:b];
    self.bubble=b;
    self.apply=[UIButton buttonWithType:UIButtonTypeCustom];
    self.apply.frame=CGRectMake(20,54,220,44);
    self.apply.backgroundColor=UIColor.systemBlueColor;
    self.apply.layer.cornerRadius=15;
    [self.apply setTitle:@"Kéo chọn vùng • Xong" forState:UIControlStateNormal];
    [self.apply addTarget:self action:@selector(commit) forControlEvents:UIControlEventTouchUpInside];
    self.apply.hidden=YES;
    [v addSubview:self.apply];
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveControl:)]];
}
@end

@interface CastDelegate : UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) id host;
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
    return YES;
}
@end

void RunHUD(void) {
    @autoreleasepool {
        int token;
        notify_register_dispatch("dev.corner.cast.dismiss",&token,dispatch_get_main_queue(),^(int t){exit(0);});
        for (NSString *name in @[@"SpringBoardServices",@"GraphicsServices",@"BackBoardServices"]) {
            NSString *path=[NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@",name,name];
            dlopen(path.UTF8String,RTLD_LAZY|RTLD_GLOBAL);
        }
        [UIScreen class];
        CFRunLoopGetCurrent();
        #define CALL(name,type,...) do { void *fn=dlsym(RTLD_DEFAULT,#name); if (!fn) exit(2); ((void (*)type)fn)(__VA_ARGS__); } while (0)
        CALL(GSInitialize,(void));
        CALL(BKSDisplayServicesStart,(void));
        CALL(UIApplicationInitialize,(void));
        CALL(UIApplicationInstantiateSingleton,(id),CastApplication.class);
        static CastDelegate *delegate;
        delegate=[CastDelegate new];
        UIApplication.sharedApplication.delegate=delegate;
        [UIApplication.sharedApplication _accessibilityInit];
        CALL(GSEventInitialize,(Boolean),false);
        CALL(GSEventPushRunLoopMode,(CFStringRef),kCFRunLoopDefaultMode);
        [UIApplication.sharedApplication __completeAndRunAsPlugin];
        CFRunLoopRun();
    }
}
