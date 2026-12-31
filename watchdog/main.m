#import <Foundation/Foundation.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <CoreTelephony/CTCarrier.h>
#import <AdSupport/ASIdentifierManager.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <signal.h>
#include <errno.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <stdlib.h>
#include <stdio.h>

static const char *const kNSRLogPath = "/var/tmp/nsurlsession-recovery.log";
static const char *const kNSRDisableFlag = "/var/tmp/nsurlsession-recovery.disable";
static const char *const kNSRCcTriggerPath = "/private/var/mobile/Library/Caches/nsr-cc-queue/poke";
static const char *const kNSRLastKillPath = "/var/tmp/nsr-cc-lastkill";
static const char *const kNSRLastCmKillPath = "/var/tmp/nsr-cm-lastkill";
static const off_t kNSRMaxLogSize = 65536;
static const int64_t kProbeTimeoutSec = 8;
static const time_t kKillCooldownSec = 60;
static const time_t kTriggerFreshSec = 30;

static void nsr_wd_log(const char *msg) {
    struct stat st;
    if (stat(kNSRLogPath, &st) == 0 && st.st_size > kNSRMaxLogSize) {
        FILE *truncFile = fopen(kNSRLogPath, "w");
        if (truncFile) fclose(truncFile);
    }

    time_t now = time(NULL);
    struct tm tmNow;
    localtime_r(&now, &tmNow);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tmNow);

    FILE *f = fopen(kNSRLogPath, "a");
    if (f) {
        fprintf(f, "[%s] %s\n", ts, msg);
        fclose(f);
        chmod(kNSRLogPath, 0666);
    }
}

static int nsr_find_proc(const char *prefix16, const char *altName) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) return -1;

    struct kinfo_proc *procs = (struct kinfo_proc *)malloc(size);
    if (!procs) return -1;

    int foundPid = -1;
    pid_t selfPid = getpid();
    if (sysctl(mib, 4, procs, &size, NULL, 0) == 0) {
        size_t count = size / sizeof(struct kinfo_proc);
        for (size_t i = 0; i < count; i++) {
            pid_t pid = procs[i].kp_proc.p_pid;
            if (pid <= 1 || pid == selfPid) continue;
            // MAXCOMLEN is 16: "CommCenterClassic" -> "CommCenterClassi", "containermanagerd" -> "containermanager".
            if ((prefix16 && strncmp(procs[i].kp_proc.p_comm, prefix16, 16) == 0) ||
                (altName && strncmp(procs[i].kp_proc.p_comm, altName, MAXCOMLEN) == 0)) {
                foundPid = (int)pid;
                break;
            }
        }
    }
    free(procs);
    return foundPid;
}

static int nsr_find_commcenter(void) {
    return nsr_find_proc("CommCenterClassi", "CommCenter");
}

static int nsr_find_containermanager(void) {
    return nsr_find_proc("containermanager", "containermanagerd");
}

static void nsr_kill_daemon(int pidNow, const char *lastKillPath, const char *tag) {
    if (pidNow <= 1) return;
    int rc = kill((pid_t)pidNow, SIGKILL);
    int err = (rc == 0) ? 0 : errno;
    if (rc == 0) {
        FILE *kf = fopen(lastKillPath, "w");
        if (kf) {
            fprintf(kf, "%ld\n", (long)time(NULL));
            fclose(kf);
        }
    }
    char buf[128];
    snprintf(buf, sizeof(buf), "%s pid=%d rc=%d errno=%d", tag, pidNow, rc, err);
    nsr_wd_log(buf);
}

int main(int argc, char *argv[]) {
    (void)argc;
    (void)argv;

    struct stat st;
    time_t now = time(NULL);
    int hasTrigger = (stat(kNSRCcTriggerPath, &st) == 0);
    time_t trigMtime = hasTrigger ? st.st_mtime : 0;
    // Drain queue file immediately so launchd QueueDirectories never loops.
    unlink(kNSRCcTriggerPath);

    if (stat(kNSRDisableFlag, &st) == 0) {
        _exit(0);
    }

    if (!hasTrigger || (now - trigMtime) > kTriggerFreshSec) {
        _exit(0);
    }

    const int ccPid = nsr_find_commcenter();
    const int cmPid = nsr_find_containermanager();
    BOOL checkCC = (ccPid > 1) &&
                   !(stat(kNSRLastKillPath, &st) == 0 && (now - st.st_mtime) < kKillCooldownSec);
    BOOL checkCM = (cmPid > 1) &&
                   !(stat(kNSRLastCmKillPath, &st) == 0 && (now - st.st_mtime) < kKillCooldownSec);

    if (!checkCC && !checkCM) {
        _exit(0);
    }

    dispatch_semaphore_t semCC = nil;
    if (checkCC) {
        semCC = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            @autoreleasepool {
                @try {
                    CTTelephonyNetworkInfo *info = [[CTTelephonyNetworkInfo alloc] init];
                    (void)[info subscriberCellularProvider];
                    (void)[info currentRadioAccessTechnology];
                } @catch (__unused NSException *e) {}
            }
            dispatch_semaphore_signal(semCC);
        });
    }

    dispatch_semaphore_t semCM = nil;
    if (checkCM) {
        semCM = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            @autoreleasepool {
                @try {
                    (void)[[ASIdentifierManager sharedManager] isAdvertisingTrackingEnabled];
                } @catch (__unused NSException *e) {}
            }
            dispatch_semaphore_signal(semCM);
        });
    }

    // Shared deadline: both probes run in parallel within the same 8s budget.
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, kProbeTimeoutSec * NSEC_PER_SEC);
    BOOL ccTimedOut = NO;
    BOOL cmTimedOut = NO;
    if (checkCC) {
        ccTimedOut = (dispatch_semaphore_wait(semCC, deadline) != 0);
    }
    if (checkCM) {
        cmTimedOut = (dispatch_semaphore_wait(semCM, deadline) != 0);
    }

    if (!ccTimedOut && !cmTimedOut) {
        _exit(0);
    }

    // Re-check disable flag and PIDs before killing.
    if (stat(kNSRDisableFlag, &st) == 0) {
        _exit(0);
    }

    if (ccTimedOut && nsr_find_commcenter() == ccPid) {
        nsr_kill_daemon(ccPid, kNSRLastKillPath, "CC_WATCHDOG_KILL");
    }
    if (cmTimedOut && nsr_find_containermanager() == cmPid) {
        nsr_kill_daemon(cmPid, kNSRLastCmKillPath, "CM_WATCHDOG_KILL");
    }

    _exit(0);
}
