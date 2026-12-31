#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <signal.h>
#include <errno.h>
#include <string.h>
#include <time.h>

static NSString *const kNSRLogPath = @"/var/tmp/nsurlsession-recovery.log";
static const char *const kNSRDisableFlag = "/var/tmp/nsurlsession-recovery.disable";
static const char *const kNSRCcQueueDir = "/private/var/mobile/Library/Caches/nsr-cc-queue";
static const char *const kNSRPkdTriggerPath = "/private/var/mobile/Library/Caches/nsr-cc-queue/pkd";
static const char *const kNSRCcTriggerPath = "/private/var/mobile/Library/Caches/nsr-cc-queue/poke";
static const off_t kNSRMaxLogSize = 65536;
static const double kNSRCooldownSec = 15.0;
static const double kNSRCcPokeCooldownSec = 25.0;
static const double kNSRBootGraceSec = 15.0;
static const double kNSRMinStallSec = 12.0;
static const double kNSRMaxStallSec = 45.0;
static const double kNSRPkdProbeCooldownSec = 60.0;

typedef void (^NSRStateHandler)(NSDictionary *info);

@interface BKSApplicationStateMonitor : NSObject
- (instancetype)init;
- (void)setHandler:(NSRStateHandler)handler;
@end

@interface SpringBoard : UIApplication
- (void)batteryStatusDidChange:(id)info;
@end

@interface NSObject (NSRPkdExtensionProbe)
+ (NSArray *)extensionsWithMatchingAttributes:(NSDictionary *)attributes error:(NSError **)error;
@end

@interface SBMainWorkspace : NSObject
+ (id)sharedInstanceIfExists;
@end

static id gMonitor = nil;
static dispatch_queue_t gNSRQueue = nil;
static NSMutableSet *gSeenForeground = nil;
static NSMutableDictionary *gLaunchingApps = nil;
static CFAbsoluteTime gObserverStartTime = 0;
static CFAbsoluteTime gLastKillTime = 0;
static CFAbsoluteTime gLastCcPokeTime = 0;
static CFAbsoluteTime gLastPkdProbeTime = 0;
static BOOL gPkdProbeInFlight = NO;
static BOOL gNSRWorkspaceReady = NO;
// Workspace initialization can precede the return from applicationDidFinishLaunching:.
static _Atomic(int) gNSRLaunchFinished = 0;
static int gNSRBatteryDeferCount = 0;

static int nsr_find_pkd(void) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) return -1;
    struct kinfo_proc *procs = (struct kinfo_proc *)malloc(size);
    if (!procs) return -1;
    int foundPid = -1;
    if (sysctl(mib, 4, procs, &size, NULL, 0) == 0) {
        size_t count = size / sizeof(struct kinfo_proc);
        for (size_t i = 0; i < count; i++) {
            if (strncmp(procs[i].kp_proc.p_comm, "pkd", MAXCOMLEN) == 0) {
                foundPid = (int)procs[i].kp_proc.p_pid;
                break;
            }
        }
    }
    free(procs);
    return foundPid;
}

static int nsr_find_nsurlsessiond(void) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) return -1;

    struct kinfo_proc *procs = (struct kinfo_proc *)malloc(size);
    if (!procs) return -1;

    int foundPid = -1;
    if (sysctl(mib, 4, procs, &size, NULL, 0) == 0) {
        size_t count = size / sizeof(struct kinfo_proc);
        for (size_t i = 0; i < count; i++) {
            if (strncmp(procs[i].kp_proc.p_comm, "nsurlsessiond", MAXCOMLEN) == 0) {
                foundPid = (int)procs[i].kp_proc.p_pid;
                break;
            }
        }
    }
    free(procs);
    return foundPid;
}

static void nsr_log(NSString *line) {
    struct stat st;
    if (stat(kNSRLogPath.UTF8String, &st) == 0 && st.st_size > kNSRMaxLogSize) {
        FILE *truncFile = fopen(kNSRLogPath.UTF8String, "w");
        if (truncFile) fclose(truncFile);
    }

    time_t now = time(NULL);
    struct tm tmNow;
    localtime_r(&now, &tmNow);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tmNow);

    FILE *f = fopen(kNSRLogPath.UTF8String, "a");
    if (f) {
        fprintf(f, "[%s] %s\n", ts, line.UTF8String);
        fclose(f);
    }
}

static void nsr_kill_on_exit(NSString *bundleID) {
    struct stat st;
    if (stat(kNSRDisableFlag, &st) == 0) return;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (gLastKillTime > 0 && (now - gLastKillTime) < kNSRCooldownSec) return;

    int nsPid = nsr_find_nsurlsessiond();
    if (nsPid <= 1) return;

    int rc = kill((pid_t)nsPid, SIGKILL);
    int err = (rc == 0) ? 0 : errno;
    if (rc == 0) gLastKillTime = now;

    nsr_log([NSString stringWithFormat:@"EXIT_KILL app=%@ nsurl=%d rc=%d errno=%d",
             bundleID, nsPid, rc, err]);
}

static void nsr_poke_cc_watchdog(NSString *bundleID, double elapsed) {
    struct stat st;
    if (stat(kNSRDisableFlag, &st) == 0) return;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if ((now - gObserverStartTime) < kNSRBootGraceSec) return;
    if (gLastCcPokeTime > 0 && (now - gLastCcPokeTime) < kNSRCcPokeCooldownSec) return;
    gLastCcPokeTime = now;

    mkdir(kNSRCcQueueDir, 0777);
    FILE *f = fopen(kNSRCcTriggerPath, "w");
    if (f) {
        fprintf(f, "%ld %s\n", (long)time(NULL), bundleID.UTF8String);
        fclose(f);
        nsr_log([NSString stringWithFormat:@"CC_POKE app=%@ stall=%.1fs", bundleID, elapsed]);
    }
}

static void nsr_maybe_probe_pkd(NSString *bundleID) {
    if (gPkdProbeInFlight) return;

    struct stat st;
    if (stat(kNSRDisableFlag, &st) == 0) return;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if ((now - gObserverStartTime) < kNSRBootGraceSec) return;
    if (gLastPkdProbeTime > 0 && (now - gLastPkdProbeTime) < kNSRPkdProbeCooldownSec) return;

    const int pkdPid = nsr_find_pkd();
    if (pkdPid <= 1) return;
    gPkdProbeInFlight = YES;
    gLastPkdProbeTime = now;

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSString *bidCopy = [bundleID copy];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        @autoreleasepool {
            @try {
                Class extCls = NSClassFromString(@"NSExtension");
                if (extCls && [extCls respondsToSelector:@selector(extensionsWithMatchingAttributes:error:)]) {
                    NSError *err = nil;
                    (void)[extCls extensionsWithMatchingAttributes:@{ @"NSExtensionPointName" : @"com.apple.keyboard-service" } error:&err];
                }
            } @catch (__unused NSException *e) {}
        }
        dispatch_semaphore_signal(sem);
        dispatch_async(gNSRQueue, ^{
            gPkdProbeInFlight = NO;
        });
    });

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        BOOL timedOut = (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC))) != 0);
        if (timedOut) {
            dispatch_async(gNSRQueue, ^{
                struct stat disabled;
                if (!gPkdProbeInFlight || stat(kNSRDisableFlag, &disabled) == 0 ||
                    nsr_find_pkd() != pkdPid) return;
                // Publish the complete PID atomically, independently of the CC cooldown.
                mkdir(kNSRCcQueueDir, 0777);
                char tmp[] = "/private/var/mobile/Library/Caches/nsr-pkd.XXXXXX";
                int fd = mkstemp(tmp);
                if (fd < 0) return;
                ssize_t written = write(fd, &pkdPid, sizeof(pkdPid));
                close(fd);
                if (written == sizeof(pkdPid) && rename(tmp, kNSRPkdTriggerPath) == 0) {
                    nsr_log([NSString stringWithFormat:@"PKD_POKE app=%@ pid=%d", bidCopy, pkdPid]);
                } else {
                    unlink(tmp);
                }
            });
        }
    });
}

static void nsr_start_observer(void) {
    if (gMonitor) return;
    Class cls = NSClassFromString(@"BKSApplicationStateMonitor");
    if (!cls) return;

    gNSRQueue = dispatch_queue_create("com.fa8fkwv.nsr.state", DISPATCH_QUEUE_SERIAL);
    gSeenForeground = [[NSMutableSet alloc] init];
    gLaunchingApps = [[NSMutableDictionary alloc] init];
    gObserverStartTime = CFAbsoluteTimeGetCurrent();
    gMonitor = [[cls alloc] init];

    NSRStateHandler handler = ^(NSDictionary *info) {
        NSString *bundleID = info[@"SBApplicationStateDisplayIDKey"];
        if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) return;
        BOOL isApple = [bundleID hasPrefix:@"com.apple."];

        NSNumber *stateNum = info[@"SBApplicationStateKey"];
        int state = stateNum ? stateNum.intValue : -1;
        NSString *bidCopy = [bundleID copy];

        dispatch_async(gNSRQueue, ^{
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (isApple) {
                if (state == 8) {
                    [gSeenForeground addObject:bidCopy];
                } else if (state == 1 && [gSeenForeground containsObject:bidCopy]) {
                    [gSeenForeground removeObject:bidCopy];
                    nsr_maybe_probe_pkd(bidCopy);
                }
                return;
            }
            if (state == 8) { // ForegroundRunning (also fires during splash/scene-create on iOS 9)
                if (!gLaunchingApps[bidCopy] && ![gSeenForeground containsObject:bidCopy] &&
                    (now - gObserverStartTime) >= kNSRBootGraceSec) {
                    gLaunchingApps[bidCopy] = @(now);
                }
                [gSeenForeground addObject:bidCopy];
            } else if (state == 2 || state == 4) { // Launching / BackgroundRunning
                if ((now - gObserverStartTime) >= kNSRBootGraceSec &&
                    ![gSeenForeground containsObject:bidCopy] &&
                    !gLaunchingApps[bidCopy]) {
                    gLaunchingApps[bidCopy] = @(now);
                }
            } else if (state == 1) { // Terminated
                NSNumber *launchStart = gLaunchingApps[bidCopy];
                [gLaunchingApps removeObjectForKey:bidCopy];
                if ([gSeenForeground containsObject:bidCopy]) {
                    [gSeenForeground removeObject:bidCopy];
                    nsr_kill_on_exit(bidCopy);
                    nsr_maybe_probe_pkd(bidCopy);
                }
                if (launchStart) {
                    double elapsed = now - launchStart.doubleValue;
                    if (elapsed >= kNSRMinStallSec && elapsed <= kNSRMaxStallSec) {
                        nsr_poke_cc_watchdog(bidCopy, elapsed);
                    }
                }
            }
        });
    };

    [gMonitor setHandler:handler];
    dispatch_async(gNSRQueue, ^{
        nsr_log([NSString stringWithFormat:@"FG_KILL_READY nsurl=%d", nsr_find_nsurlsessiond()]);
    });
}

%hook SBMainWorkspace
- (instancetype)init {
    id r = %orig;
    if (r) gNSRWorkspaceReady = YES;
    return r;
}
%end

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)app {
    %orig;
    gNSRWorkspaceReady = YES;
    gNSRLaunchFinished = 1;
}

- (void)batteryStatusDidChange:(id)info {
    if (!gNSRWorkspaceReady) {
        Class wsCls = NSClassFromString(@"SBMainWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(sharedInstanceIfExists)] &&
            [wsCls sharedInstanceIfExists] != nil) {
            gNSRWorkspaceReady = YES;
        }
    }
    if (!gNSRWorkspaceReady && gNSRBatteryDeferCount < 15) {
        gNSRBatteryDeferCount++;
        id infoCopy = [info conformsToProtocol:@protocol(NSCopying)] ? [info copy] : info;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self batteryStatusDidChange:infoCopy];
        });
        return;
    }
    %orig;
}
%end

static void nsr_poke_boot_stall(void) {
    struct stat st;
    if (stat(kNSRDisableFlag, &st) == 0) return;
    mkdir(kNSRCcQueueDir, 0777);
    FILE *f = fopen(kNSRCcTriggerPath, "w");
    if (f) {
        fprintf(f, "%ld SpringBoard-boot-stall\n", (long)time(NULL));
        fclose(f);
        nsr_log(@"CC_POKE app=SpringBoard-boot-stall");
    }
}

%ctor {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        nsr_start_observer();
    });
    // Background boot-stall guard: if SpringBoard main thread is blocked in CommCenter during respring,
    // main_queue never runs, so wake nsr-cc-watchdog from a background queue after 10s.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        if (!gNSRLaunchFinished) {
            nsr_poke_boot_stall();
        }
    });
}
