#import "EmbeddedLinuxRuntimeLauncher.h"

#include <signal.h>
#include <sqlite3.h>

#include "app/CurrentRoot.h"
#include "fs/devices.h"
#include "fs/path.h"
#include "fs/tty.h"
#include "kernel/calls.h"
#include "kernel/fs.h"
#include "kernel/init.h"
#include "kernel/task.h"

NSNotificationName const EmbeddedLocalShellRuntimeDidProduceOutputNotification = @"EmbeddedLocalShellRuntimeDidProduceOutputNotification";
NSNotificationName const EmbeddedLocalShellRuntimeDidExitNotification = @"EmbeddedLocalShellRuntimeDidExitNotification";

NSString * const EmbeddedLocalShellRuntimeSessionIDKey = @"sessionID";
NSString * const EmbeddedLocalShellRuntimeOutputDataKey = @"outputData";
NSString * const EmbeddedLocalShellRuntimeExitStatusKey = @"exitStatus";
NSString * const EmbeddedLocalShellRuntimeProcessIDKey = @"processID";

static NSString * const EmbeddedRuntimeErrorDomain = @"EmbeddedLocalShellRuntime";

static void embedded_runtime_stderr_log(NSString *message) {
    if (message == nil) {
        return;
    }
    fprintf(stderr, "EmbeddedLocalShellRuntime %s\n", message.UTF8String);
    fflush(stderr);
}

@interface EmbeddedLocalShellSessionBridge : NSObject

@property (nonatomic, readonly) NSUUID *sessionID;
@property (nonatomic, assign) struct tty *tty;
@property (nonatomic, assign) int processID;
@property (nonatomic, assign) BOOL exited;
@property (nonatomic, assign) NSUInteger outputChunkCount;

- (instancetype)initWithSessionID:(NSUUID *)sessionID;
- (void)appendOutputBytes:(const void *)bytes length:(size_t)length;
- (void)notifyExitWithStatus:(int)status;

@end

@implementation EmbeddedLocalShellSessionBridge

- (instancetype)initWithSessionID:(NSUUID *)sessionID {
    self = [super init];
    if (self) {
        _sessionID = sessionID;
    }
    return self;
}

- (void)appendOutputBytes:(const void *)bytes length:(size_t)length {
    if (bytes == NULL || length == 0) {
        return;
    }

    self.outputChunkCount += 1;
    if (self.outputChunkCount <= 8) {
        NSData *previewData = [NSData dataWithBytes:bytes length:MIN(length, (size_t) 160)];
        NSString *preview = [[NSString alloc] initWithData:previewData encoding:NSUTF8StringEncoding];
        if (preview == nil) {
            preview = [NSString stringWithFormat:@"<%zu bytes binary output>", length];
        }
        preview = [[preview stringByReplacingOccurrencesOfString:@"\n" withString:@"\\n"]
            stringByReplacingOccurrencesOfString:@"\r" withString:@"\\r"];
        embedded_runtime_stderr_log([NSString stringWithFormat:@"PTY output session=%@ pid=%d bytes=%zu preview=%@",
                                     self.sessionID.UUIDString,
                                     self.processID,
                                     length,
                                     preview]);
    } else if (self.outputChunkCount == 9) {
        embedded_runtime_stderr_log([NSString stringWithFormat:@"PTY output session=%@ pid=%d further chunks suppressed",
                                     self.sessionID.UUIDString,
                                     self.processID]);
    }

    NSData *data = [NSData dataWithBytes:bytes length:length];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:EmbeddedLocalShellRuntimeDidProduceOutputNotification
                                                            object:nil
                                                          userInfo:@{
                                                              EmbeddedLocalShellRuntimeSessionIDKey: self.sessionID.UUIDString,
                                                              EmbeddedLocalShellRuntimeOutputDataKey: data
                                                          }];
    });
}

- (void)notifyExitWithStatus:(int)status {
    if (self.exited) {
        return;
    }
    self.exited = YES;
    embedded_runtime_stderr_log([NSString stringWithFormat:@"Session exit session=%@ pid=%d status=%d",
                                 self.sessionID.UUIDString,
                                 self.processID,
                                 status]);
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:EmbeddedLocalShellRuntimeDidExitNotification
                                                            object:nil
                                                          userInfo:@{
                                                              EmbeddedLocalShellRuntimeSessionIDKey: self.sessionID.UUIDString,
                                                              EmbeddedLocalShellRuntimeExitStatusKey: @(status),
                                                              EmbeddedLocalShellRuntimeProcessIDKey: @(self.processID)
                                                          }];
    });
}

@end

static struct task *embedded_root_task = NULL;
static NSString *embedded_root_path = nil;
static NSMutableDictionary<NSString *, EmbeddedLocalShellSessionBridge *> *embedded_sessions_by_identifier;
static NSMutableDictionary<NSNumber *, EmbeddedLocalShellSessionBridge *> *embedded_sessions_by_pid;
static EmbeddedLocalShellSessionBridge *embedded_pending_bridge = nil;

static NSError *EmbeddedRuntimeError(NSInteger code, NSString *description) {
    return [NSError errorWithDomain:EmbeddedRuntimeErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: description}];
}

static const char *embedded_runtime_schema(void) {
    return
        "create table if not exists meta (id integer unique default 0, db_inode integer);"
        "insert or ignore into meta (id, db_inode) values (0, 0);"
        "create table if not exists stats (inode integer primary key, stat blob);"
        "create table if not exists paths (path blob primary key, inode integer references stats(inode));"
        "create index if not exists inode_to_path on paths (inode, path);"
        "pragma user_version=3;";
}

static int ensure_fakefs_layout(NSString *rootPath) {
    NSString *metaPath = [rootPath stringByAppendingPathComponent:@"meta.db"];
    sqlite3 *db = NULL;
    int err = sqlite3_open_v2(metaPath.fileSystemRepresentation, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL);
    if (err != SQLITE_OK) {
        if (db != NULL) {
            sqlite3_close(db);
        }
        return -1;
    }

    char *message = NULL;
    sqlite3_exec(db, "pragma journal_mode=wal", NULL, NULL, &message);
    if (message != NULL) {
        sqlite3_free(message);
        message = NULL;
    }
    err = sqlite3_exec(db, embedded_runtime_schema(), NULL, NULL, &message);
    if (message != NULL) {
        sqlite3_free(message);
    }
    sqlite3_close(db);
    return err == SQLITE_OK ? 0 : -1;
}

static int ignore_existing_error(int err) {
    return err == _EEXIST ? 0 : err;
}

static int create_runtime_devices(void) {
    int err = 0;
    err = ignore_existing_error(generic_mkdirat(AT_PWD, "/dev", 0755));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mkdirat(AT_PWD, "/dev/pts", 0755));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mkdirat(AT_PWD, "/proc", 0755));
    if (err < 0) return err;

    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/tty", S_IFCHR | 0666, dev_make(TTY_ALTERNATE_MAJOR, DEV_TTY_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/console", S_IFCHR | 0666, dev_make(TTY_ALTERNATE_MAJOR, DEV_CONSOLE_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/ptmx", S_IFCHR | 0666, dev_make(TTY_ALTERNATE_MAJOR, DEV_PTMX_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/null", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_NULL_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/zero", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_ZERO_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/full", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_FULL_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/random", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_RANDOM_MINOR)));
    if (err < 0) return err;
    err = ignore_existing_error(generic_mknodat(AT_PWD, "/dev/urandom", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_URANDOM_MINOR)));
    if (err < 0) return err;

    err = ignore_existing_error(do_mount(&procfs, "proc", "/proc", "", 0));
    if (err < 0) return err;
    err = ignore_existing_error(do_mount(&devptsfs, "devpts", "/dev/pts", "", 0));
    if (err < 0) return err;

    generic_setattrat(AT_PWD, "/", (struct attr) {.type = attr_mode, .mode = 0755}, false);
    return 0;
}

static int embedded_tty_init(struct tty *tty) {
    EmbeddedLocalShellSessionBridge *bridge = embedded_pending_bridge;
    if (bridge == nil) {
        return _EINVAL;
    }
    tty->data = (void *) CFBridgingRetain(bridge);
    bridge.tty = tty;
    embedded_runtime_stderr_log([NSString stringWithFormat:@"PTY init session=%@ tty=%d",
                                 bridge.sessionID.UUIDString,
                                 tty->num]);
    return 0;
}

static int embedded_tty_write(struct tty *tty, const void *buf, size_t len, bool UNUSED(blocking)) {
    EmbeddedLocalShellSessionBridge *bridge = (__bridge EmbeddedLocalShellSessionBridge *) tty->data;
    [bridge appendOutputBytes:buf length:len];
    return (int) len;
}

static void embedded_tty_cleanup(struct tty *tty) {
    EmbeddedLocalShellSessionBridge *bridge = CFBridgingRelease(tty->data);
    tty->data = NULL;
    embedded_runtime_stderr_log([NSString stringWithFormat:@"PTY cleanup session=%@ pid=%d tty=%d",
                                 bridge.sessionID.UUIDString,
                                 bridge.processID,
                                 tty->num]);
    bridge.tty = NULL;
}

static struct tty_driver_ops embedded_tty_ops = {
    .init = embedded_tty_init,
    .write = embedded_tty_write,
    .cleanup = embedded_tty_cleanup,
};

static struct tty_driver embedded_pty_driver = {
    .ops = &embedded_tty_ops,
};

static void embedded_exit_handler(struct task *task, int code) {
    if (task == NULL || task->parent == NULL) {
        return;
    }

    NSNumber *pid = @(task->pid);
    EmbeddedLocalShellSessionBridge *bridge = nil;
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        bridge = embedded_sessions_by_pid[pid];
        if (bridge != nil) {
            [embedded_sessions_by_pid removeObjectForKey:pid];
            [embedded_sessions_by_identifier removeObjectForKey:bridge.sessionID.UUIDString];
        }
    }
    [bridge notifyExitWithStatus:code];
}

@implementation EmbeddedLocalShellRuntimeManager

+ (void)initialize {
    if (self == EmbeddedLocalShellRuntimeManager.class) {
        embedded_sessions_by_identifier = [NSMutableDictionary dictionary];
        embedded_sessions_by_pid = [NSMutableDictionary dictionary];
    }
}

+ (instancetype)sharedManager {
    static EmbeddedLocalShellRuntimeManager *manager;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [EmbeddedLocalShellRuntimeManager new];
    });
    return manager;
}

- (BOOL)isBooted {
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        return embedded_root_task != NULL;
    }
}

- (NSString *)bootedRootPath {
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        return embedded_root_path;
    }
}

- (BOOL)bootIfNeededWithRootPath:(NSString *)rootPath error:(NSError **)error {
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        if (embedded_root_task != NULL) {
            if ([embedded_root_path isEqualToString:rootPath]) {
                return YES;
            }
            if (error) {
                *error = EmbeddedRuntimeError(2, @"The Local Shell Runtime is already booted with a different root path.");
            }
            return NO;
        }

        NSString *dataPath = [rootPath stringByAppendingPathComponent:@"data"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:dataPath]) {
            if (error) {
                *error = EmbeddedRuntimeError(3, @"The embedded Linux rootfs data directory is missing.");
            }
            return NO;
        }
        if (ensure_fakefs_layout(rootPath) < 0) {
            if (error) {
                *error = EmbeddedRuntimeError(4, @"Failed to initialize Local Shell Runtime metadata.");
            }
            return NO;
        }

        int err = mount_root(&fakefs, dataPath.fileSystemRepresentation);
        if (err < 0) {
            if (error) {
                *error = EmbeddedRuntimeError(5, [NSString stringWithFormat:@"Failed to mount the embedded Linux rootfs (%d).", err]);
            }
            return NO;
        }
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Boot mounted rootfs path=%@", rootPath]);

        err = become_first_process();
        if (err < 0) {
            if (error) {
                *error = EmbeddedRuntimeError(6, [NSString stringWithFormat:@"Failed to start the embedded Linux kernel task (%d).", err]);
            }
            return NO;
        }
        embedded_runtime_stderr_log(@"Boot created first process");

        err = create_runtime_devices();
        if (err < 0) {
            if (error) {
                *error = EmbeddedRuntimeError(7, [NSString stringWithFormat:@"Failed to initialize embedded runtime devices (%d).", err]);
            }
            return NO;
        }
        embedded_runtime_stderr_log(@"Boot created runtime devices");

        FsInitialize();
        exit_hook = embedded_exit_handler;
        embedded_root_task = current;
        embedded_root_path = [rootPath copy];
        embedded_runtime_stderr_log(@"Boot complete");
        return YES;
    }
}

- (NSNumber * _Nullable)startSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error {
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        EmbeddedLocalShellSessionBridge *existing = embedded_sessions_by_identifier[sessionID.UUIDString];
        if (existing != nil) {
            return @(existing.processID);
        }
        if (embedded_root_task == NULL) {
            if (error) {
                *error = EmbeddedRuntimeError(8, @"The embedded Local Shell Runtime has not been booted yet.");
            }
            return nil;
        }

        int err = become_new_init_child();
        if (err < 0) {
            if (error) {
                *error = EmbeddedRuntimeError(9, [NSString stringWithFormat:@"Failed to create an embedded shell session (%d).", err]);
            }
            return nil;
        }
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Session %@ created init child pid=%d",
                                     sessionID.UUIDString,
                                     current ? current->pid : -1]);

        EmbeddedLocalShellSessionBridge *bridge = [[EmbeddedLocalShellSessionBridge alloc] initWithSessionID:sessionID];
        embedded_pending_bridge = bridge;
        struct tty *tty = pty_open_fake(&embedded_pty_driver);
        embedded_pending_bridge = nil;
        if (IS_ERR(tty)) {
            current = embedded_root_task;
            if (error) {
                *error = EmbeddedRuntimeError(10, [NSString stringWithFormat:@"Failed to create the embedded pseudo terminal (%d).", (int) PTR_ERR(tty)]);
            }
            return nil;
        }

        struct winsize_ winsize = {.col = 120, .row = 40};
        tty_set_winsize(tty, winsize);

        char stdioPath[64];
        snprintf(stdioPath, sizeof(stdioPath), "/dev/pts/%d", tty->num);
        err = create_stdio(stdioPath, TTY_PSEUDO_SLAVE_MAJOR, tty->num);
        tty_release(tty);
        if (err < 0) {
            current = embedded_root_task;
            if (error) {
                *error = EmbeddedRuntimeError(11, [NSString stringWithFormat:@"Failed to attach stdio to the embedded pseudo terminal (%d).", err]);
            }
            return nil;
        }
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Session %@ attached stdio path=%s",
                                     sessionID.UUIDString,
                                     stdioPath]);

        const char *envp =
            "TERM=xterm-256color\0"
            "HOME=/root\0"
            "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\0"
            "USER=root\0"
            "SHELL=/bin/sh\0"
            "\0";
        const char *argv = "/bin/sh\0-i\0";
        err = do_execve("/bin/sh", 2, argv, envp);
        if (err < 0) {
            current = embedded_root_task;
            if (error) {
                *error = EmbeddedRuntimeError(12, [NSString stringWithFormat:@"Failed to exec the embedded shell (%d).", err]);
            }
            return nil;
        }
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Session %@ execve succeeded pid=%d",
                                     sessionID.UUIDString,
                                     current ? current->pid : -1]);

        bridge.processID = current->pid;
        embedded_sessions_by_identifier[sessionID.UUIDString] = bridge;
        embedded_sessions_by_pid[@(bridge.processID)] = bridge;
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Session %@ calling task_start pid=%d",
                                     sessionID.UUIDString,
                                     bridge.processID]);
        task_start(current);
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Session %@ task_start returned pid=%d",
                                     sessionID.UUIDString,
                                     bridge.processID]);
        current = embedded_root_task;
        return @(bridge.processID);
    }
}

- (BOOL)sendInput:(NSData *)input toSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error {
    EmbeddedLocalShellSessionBridge *bridge = nil;
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        bridge = embedded_sessions_by_identifier[sessionID.UUIDString];
    }
    if (bridge == nil || bridge.tty == NULL) {
        if (error) {
            *error = EmbeddedRuntimeError(13, @"The embedded shell session could not be found.");
        }
        return NO;
    }
    if (input.length > 0) {
        NSData *previewData = [input subdataWithRange:NSMakeRange(0, MIN(input.length, (NSUInteger) 120))];
        NSString *preview = [[NSString alloc] initWithData:previewData encoding:NSUTF8StringEncoding];
        if (preview == nil) {
            preview = [NSString stringWithFormat:@"<%llu bytes binary input>", (unsigned long long) input.length];
        }
        preview = [[preview stringByReplacingOccurrencesOfString:@"\n" withString:@"\\n"]
            stringByReplacingOccurrencesOfString:@"\r" withString:@"\\r"];
        embedded_runtime_stderr_log([NSString stringWithFormat:@"Input session=%@ pid=%d bytes=%llu preview=%@",
                                     sessionID.UUIDString,
                                     bridge.processID,
                                     (unsigned long long) input.length,
                                     preview]);
    }
    ssize_t written = tty_input(bridge.tty, input.bytes, input.length, false);
    if (written < 0) {
        if (error) {
            *error = EmbeddedRuntimeError(14, [NSString stringWithFormat:@"Failed to send input to the embedded shell (%zd).", written]);
        }
        return NO;
    }
    embedded_runtime_stderr_log([NSString stringWithFormat:@"Input delivered session=%@ pid=%d written=%zd",
                                 sessionID.UUIDString,
                                 bridge.processID,
                                 written]);
    return YES;
}

- (BOOL)resizeSessionWithIdentifier:(NSUUID *)sessionID columns:(NSInteger)columns rows:(NSInteger)rows error:(NSError **)error {
    EmbeddedLocalShellSessionBridge *bridge = nil;
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        bridge = embedded_sessions_by_identifier[sessionID.UUIDString];
    }
    if (bridge == nil || bridge.tty == NULL) {
        if (error) {
            *error = EmbeddedRuntimeError(15, @"The embedded shell session could not be found.");
        }
        return NO;
    }
    struct winsize_ winsize = {
        .col = (word_t) MAX(columns, 1),
        .row = (word_t) MAX(rows, 1),
    };
    embedded_runtime_stderr_log([NSString stringWithFormat:@"Resize session=%@ pid=%d cols=%ld rows=%ld",
                                 sessionID.UUIDString,
                                 bridge.processID,
                                 (long) columns,
                                 (long) rows]);
    lock(&bridge.tty->lock);
    tty_set_winsize(bridge.tty, winsize);
    unlock(&bridge.tty->lock);
    return YES;
}

- (BOOL)interruptSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error {
    uint8_t ctrlC = 3;
    return [self sendInput:[NSData dataWithBytes:&ctrlC length:1] toSessionWithIdentifier:sessionID error:error];
}

- (BOOL)terminateSessionWithIdentifier:(NSUUID *)sessionID error:(NSError **)error {
    EmbeddedLocalShellSessionBridge *bridge = nil;
    @synchronized (EmbeddedLocalShellRuntimeManager.class) {
        bridge = embedded_sessions_by_identifier[sessionID.UUIDString];
    }
    if (bridge == nil || bridge.tty == NULL) {
        if (error) {
            *error = EmbeddedRuntimeError(16, @"The embedded shell session could not be found.");
        }
        return NO;
    }
    embedded_runtime_stderr_log([NSString stringWithFormat:@"Terminate session=%@ pid=%d",
                                 sessionID.UUIDString,
                                 bridge.processID]);
    lock(&bridge.tty->lock);
    tty_hangup(bridge.tty);
    unlock(&bridge.tty->lock);
    return YES;
}

@end
