#import "CastPaths.h"
#import <dlfcn.h>

static NSString * const UploadIdentifier = @"dev.corner.cast.upload";

@interface CornerCastPluginProxy : NSObject
+ (instancetype)pluginKitProxyForIdentifier:(NSString *)identifier;
@property (nonatomic, readonly) NSURL *dataContainerURL;
@end

@interface CornerCastPluginContainer : NSObject
+ (instancetype)containerWithIdentifier:(NSString *)identifier
                        createIfNecessary:(BOOL)create
                                   existed:(BOOL *)existed
                                     error:(NSError **)error;
@property (nonatomic, readonly) NSURL *url;
@end

static BOOL IsPluginHome(NSURL *home) {
    return home.isFileURL &&
        [home.URLByDeletingLastPathComponent.lastPathComponent isEqualToString:@"PluginKitPlugin"];
}

static NSURL *RegisteredUploadHome(void) {
    dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
    Class proxyClass = NSClassFromString(@"LSPlugInKitProxy");
    if ([proxyClass respondsToSelector:@selector(pluginKitProxyForIdentifier:)]) {
        CornerCastPluginProxy *proxy = [proxyClass pluginKitProxyForIdentifier:UploadIdentifier];
        if ([proxy respondsToSelector:@selector(dataContainerURL)] && IsPluginHome(proxy.dataContainerURL)) {
            return proxy.dataContainerURL;
        }
    }

    dlopen("/System/Library/PrivateFrameworks/MobileContainerManager.framework/MobileContainerManager", RTLD_LAZY);
    Class containerClass = NSClassFromString(@"MCMPluginKitPluginDataContainer");
    if ([containerClass respondsToSelector:@selector(containerWithIdentifier:createIfNecessary:existed:error:)]) {
        CornerCastPluginContainer *container = [containerClass containerWithIdentifier:UploadIdentifier
                                                                      createIfNecessary:NO
                                                                                 existed:NULL
                                                                                   error:NULL];
        if (IsPluginHome(container.url)) {
            return container.url;
        }
    }
    return nil;
}

NSURL *CastDirectory(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *marker = [bundle.bundleURL URLByAppendingPathComponent:@"RootHide.marker"];
    if (![files fileExistsAtPath:marker.path]) {
        return [files containerURLForSecurityApplicationGroupIdentifier:@"group.dev.corner.cast"];
    }

    NSURL *home = nil;
    if ([bundle.bundleIdentifier isEqualToString:UploadIdentifier]) {
        NSURL *processHome = [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];
        if (IsPluginHome(processHome)) {
            home = processHome;
        }
    }
    if (!home) {
        home = RegisteredUploadHome();
    }
    return [home URLByAppendingPathComponent:@"Library/Application Support/CornerCast" isDirectory:YES];
}
