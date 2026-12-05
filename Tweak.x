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
static const off_t kNSRMaxLogSize = 65536;
static const double kNSRCooldownSec = 15.0;

typedef void (^NSRStateHandler)(NSDictionary *info);

@interface BKSApplicationStateMonitor : NSObject
- (instancetype)init;
- (void)setHandler:(NSRStateHandler)handler;
@end

static id gMonitor = nil;
static NSMutableSet *gSeenForeground = nil;
static CFAbsoluteTime gLastKillTime = 0;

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

static void nsr_start_observer(void) {
    if (gMonitor) return;
    Class cls = NSClassFromString(@"BKSApplicationStateMonitor");
    if (!cls) return;

    gSeenForeground = [[NSMutableSet alloc] init];
    gMonitor = [[cls alloc] init];

    NSRStateHandler handler = ^(NSDictionary *info) {
        NSString *bundleID = info[@"SBApplicationStateDisplayIDKey"];
        if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) return;
        if ([bundleID hasPrefix:@"com.apple."]) return;

        NSNumber *stateNum = info[@"SBApplicationStateKey"];
        int state = stateNum ? stateNum.intValue : -1;

        if (state == 8) { // ForegroundRunning
            [gSeenForeground addObject:bundleID];
        } else if (state == 1) { // Terminated
            if ([gSeenForeground containsObject:bundleID]) {
                [gSeenForeground removeObject:bundleID];
                nsr_kill_on_exit(bundleID);
            }
        }
    };

    [gMonitor setHandler:handler];
    nsr_log([NSString stringWithFormat:@"FG_KILL_READY nsurl=%d", nsr_find_nsurlsessiond()]);
}

%ctor {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        nsr_start_observer();
    });
}
