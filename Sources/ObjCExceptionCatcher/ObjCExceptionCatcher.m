#import "ObjCExceptionCatcher.h"

BOOL SpikDoumTryObjC(void (NS_NOESCAPE ^block)(void), NSError * _Nullable * _Nullable outError) {
    @try {
        block();
        return YES;
    } @catch (NSException *exception) {
        if (outError != NULL) {
            NSString *reason = exception.reason ?: exception.name ?: @"Unknown Objective-C exception";
            NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
            userInfo[NSLocalizedDescriptionKey] = reason;
            if (exception.name) {
                userInfo[@"NSExceptionName"] = exception.name;
            }
            *outError = [NSError errorWithDomain:@"dev.spikdoum.ObjCException"
                                            code:-1
                                        userInfo:userInfo];
        }
        return NO;
    }
}
