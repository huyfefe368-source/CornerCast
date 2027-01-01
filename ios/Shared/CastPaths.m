#import "CastPaths.h"

NSURL *CastDirectory(void) {
    NSBundle *bundle=NSBundle.mainBundle;
    NSFileManager *files=NSFileManager.defaultManager;
    if ([bundle URLForResource:@"RootHide" withExtension:@"marker"]) {
        NSURL *path=bundle.bundleURL;
        for (int depth=0; depth<4; ++depth) {
            NSURL *directory=[path URLByAppendingPathComponent:@".jbroot/var/mobile/Library/CornerCast" isDirectory:YES];
            BOOL isDirectory=NO;
            if ([files fileExistsAtPath:directory.path isDirectory:&isDirectory] && isDirectory)
                return directory;
            path=path.URLByDeletingLastPathComponent;
        }
        return nil;
    }
    return [files containerURLForSecurityApplicationGroupIdentifier:@"group.dev.corner.cast"];
}
