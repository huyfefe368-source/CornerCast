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

BOOL ReadCastRegion(NSURL *directory, CGRect *rect, NSInteger *turns) {
    NSData *data = [NSData dataWithContentsOfURL:[directory URLByAppendingPathComponent:@"region.plist"]];
    if (!data) return NO;

    id region = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListImmutable
                                                          format:NULL error:NULL];
    NSArray *coordinates = nil;
    NSInteger rotation = 0;
    if ([region isKindOfClass:NSDictionary.class]) {
        coordinates = region[@"crop"];
        rotation = [region[@"turns"] integerValue];
    } else if ([region isKindOfClass:NSArray.class]) {
        coordinates = region;
    }
    if (![coordinates isKindOfClass:NSArray.class] || coordinates.count != 4) return NO;
    for (id value in coordinates) {
        if (![value isKindOfClass:NSNumber.class] || !isfinite([value doubleValue])) return NO;
    }

    CGRect value = CGRectMake([coordinates[0] doubleValue], [coordinates[1] doubleValue],
                              [coordinates[2] doubleValue], [coordinates[3] doubleValue]);
    if (value.size.width <= 0 || value.size.height <= 0 ||
        !CGRectContainsRect(CGRectMake(0,0,1,1),value)) return NO;
    *rect = value;
    *turns = (rotation % 4 + 4) % 4;
    return YES;
}

BOOL SaveCastRegion(CGRect rect, NSInteger turns) {
    NSURL *url = [CastDirectory() URLByAppendingPathComponent:@"region.plist"];
    if (!url) return NO;
    return [@{@"crop":@[@(rect.origin.x), @(rect.origin.y), @(rect.size.width), @(rect.size.height)],
              @"turns":@(turns)} writeToURL:url atomically:YES];
}

NSInteger ReadCastOrientation(NSURL *directory) {
    NSDictionary *state = [NSDictionary dictionaryWithContentsOfURL:
        [directory URLByAppendingPathComponent:@"orientation.plist"]];
    NSTimeInterval age = NSProcessInfo.processInfo.systemUptime - [state[@"uptime"] doubleValue];
    return age >= 0 && age < 5 ? [state[@"orientation"] integerValue] : 0;
}

void SaveCastOrientation(NSInteger orientation) {
    NSURL *url = [CastDirectory() URLByAppendingPathComponent:@"orientation.plist"];
    if (!url) return;
    [@{@"orientation":@(orientation),
       @"uptime":@(NSProcessInfo.processInfo.systemUptime)} writeToURL:url atomically:YES];
}
