#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const EmbeddedLocalShellRuntimeDidProduceOutputNotification;
FOUNDATION_EXPORT NSNotificationName const EmbeddedLocalShellRuntimeDidExitNotification;

FOUNDATION_EXPORT NSString * const EmbeddedLocalShellRuntimeSessionIDKey;
FOUNDATION_EXPORT NSString * const EmbeddedLocalShellRuntimeOutputDataKey;
FOUNDATION_EXPORT NSString * const EmbeddedLocalShellRuntimeExitStatusKey;
FOUNDATION_EXPORT NSString * const EmbeddedLocalShellRuntimeProcessIDKey;

@interface EmbeddedLocalShellRuntimeManager : NSObject

+ (instancetype)sharedManager;

- (BOOL)isBooted;
- (nullable NSString *)bootedRootPath;
- (BOOL)bootIfNeededWithRootPath:(NSString *)rootPath error:(NSError **)error;
- (NSNumber * _Nullable)startSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error;
- (BOOL)sendInput:(NSData *)input toSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error;
- (BOOL)resizeSessionWithIdentifier:(NSUUID *)sessionID columns:(NSInteger)columns rows:(NSInteger)rows error:(NSError **)error;
- (BOOL)interruptSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error;
- (BOOL)terminateSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
