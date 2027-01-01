#import "CastPaths.h"

NSURL *CastDirectory(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *marker = [bundle.bundleURL URLByAppendingPathComponent:@"RootHide.marker"];
    if ([files fileExistsAtPath:marker.path]) {
        // The Debian postinstall creates this on the iOS root filesystem.
        // ReplayKit can be launched without the app's RootHide .jbroot view.
        return [NSURL fileURLWithPath:@"/private/var/mobile/Library/dev.corner.cast"
                          isDirectory:YES];
    }
    return [files containerURLForSecurityApplicationGroupIdentifier:@"group.dev.corner.cast"];
}
