#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Executes an Objective-C block inside an `@try / @catch (NSException *)` guard and converts
/// any thrown `NSException` (such as AVFAudio `InstallTapOnNode` hardware format exceptions)
/// into a standard `NSError` so it never unwinds across Swift Concurrency frames.
BOOL SpikDoumTryObjC(void (NS_NOESCAPE ^block)(void), NSError * _Nullable * _Nullable outError);

NS_ASSUME_NONNULL_END
