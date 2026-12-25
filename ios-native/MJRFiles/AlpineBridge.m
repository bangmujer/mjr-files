// AlpineBridge.m — implementasi bridge MJR Files ke core iSH.
//
// Kode bridge ini ditulis untuk MJR Files di atas API publik
// core iSH (mount_root, become_first_process,
// become_new_init_child, pty_open_fake, do_execve, tty_input,
// exit_hook). Core iSH sendiri tidak disalin ke repo ini: CI
// meng-clone ish-app/ish pada commit pin MJR_ISH_COMMIT,
// membuild static lib-nya dengan Meson untuk iOS arm64, dan
// me-link ke app. Lisensi core: GPLv3 (sebagian kontribusi
// juga GPLv2) + LICENSE.IOS — lihat THIRD_PARTY_NOTICES.md.
//
// Tanpa header core saat compile, file ini stub jujur yang
// melaporkan core tidak tertanam. Mode Alpine tidak pernah
// diganti interpreter safe lalu dilabeli Alpine.

#import <Foundation/Foundation.h>
#include <string.h>
#include <stdio.h>
#include "AlpineBridge.h"

#if __has_include("kernel/init.h") && __has_include("fs/tty.h")

#define MJR_ALPINE_HAS_CORE 1
#include <resolv.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <unistd.h>
#include "kernel/init.h"
#include "kernel/calls.h"
#include "kernel/task.h"
#include "kernel/fs.h"
#include "kernel/errno.h"
#include "fs/tty.h"
#include "fs/devices.h"
#include "fs/path.h"
#include "fs/real.h"
#include "fs/fd.h"
#include "util/sync.h"

static MJRAlpineOutputCallback mjrOutputCallback = NULL;
static MJRAlpineExitCallback mjrExitCallback = NULL;
static void *mjrCallbackContext = NULL;
static bool mjrBooted = false;
static struct tty *mjrSessionTTY = NULL;
static int mjrSessionPID = 0;

// Driver tty MJR: output init (console) dan sesi shell (pty)
// sama-sama diteruskan ke callback Swift yang me-feed SwiftTerm.
// Input dari Swift masuk lewat tty_input ke pty sesi.
static int mjr_tty_write(struct tty *tty, const void *buf,
                         size_t len, bool blocking) {
    (void)tty; (void)blocking;
    if (mjrOutputCallback != NULL && len > 0) {
        mjrOutputCallback(mjrCallbackContext, (const char *)buf, len);
    }
    return (int)len;
}

static struct tty_driver_ops mjr_tty_ops = {
    .write = mjr_tty_write,
};
DEFINE_TTY_DRIVER(mjr_console_driver, &mjr_tty_ops,
                  TTY_CONSOLE_MAJOR, 64);
static struct tty_driver mjr_pty_driver = {.ops = &mjr_tty_ops};

static void mjr_exit_hook(struct task *task, int code) {
    // Dipanggil dengan pids_lock dipegang core: callback Swift
    // hanya boleh dispatch async, tidak memanggil API kernel.
    int isInit = (task->parent == NULL) ? 1 : 0;
    int pid = (int)task->pid;
    if (pid == mjrSessionPID) {
        mjrSessionPID = 0;
        mjrSessionTTY = NULL;
    }
    if (mjrExitCallback != NULL) {
        mjrExitCallback(mjrCallbackContext, pid, code, isInit);
    }
}

static void mjr_set_error(char *errBuf, size_t errBufLength,
                          const char *what, int err) {
    if (errBuf == NULL || errBufLength == 0) return;
    if (err < 0) err = -err;
    snprintf(errBuf, errBufLength, "%s gagal (error %d: %s)",
             what, err, strerror(err));
}

// Tulis /etc/resolv.conf dari DNS iOS supaya apk bisa resolve
// host di dalam emulasi. Gagal di sini tidak menggagalkan boot:
// resolv.conf bawaan rootfs tetap ada.
static void mjr_write_resolv_conf(void) {
    struct __res_state res;
    if (res_ninit(&res) != 0) return;
    NSMutableString *conf = [NSMutableString new];
    union res_sockaddr_union servers[NI_MAXSERV];
    int found = res_getservers(&res, servers, NI_MAXSERV);
    for (int i = 0; i < found; i++) {
        union res_sockaddr_union server = servers[i];
        if (server.sin.sin_len == 0) continue;
        char address[NI_MAXHOST];
        if (getnameinfo((struct sockaddr *)&server.sin,
                        server.sin.sin_len, address,
                        sizeof(address), NULL, 0,
                        NI_NUMERICHOST) == 0) {
            [conf appendFormat:@"nameserver %s\n", address];
        }
    }
    res_nclose(&res);
    if (conf.length == 0) return;
    struct fd *fd = generic_open("/etc/resolv.conf",
                                 O_WRONLY_ | O_CREAT_ | O_TRUNC_,
                                 0644);
    if (!IS_ERR(fd)) {
        fd->ops->write(fd, conf.UTF8String,
                       [conf lengthOfBytesUsingEncoding:
                           NSUTF8StringEncoding]);
        fd_close(fd);
    }
}

bool mjr_alpine_core_available(void) { return true; }
bool mjr_alpine_booted(void) { return mjrBooted; }
bool mjr_alpine_session_alive(void) {
    return mjrSessionPID > 0 && mjrSessionTTY != NULL;
}

int mjr_alpine_boot(const char *dataPath, const char *sharedPath,
                    MJRAlpineOutputCallback output,
                    MJRAlpineExitCallback exitCallback,
                    void *context,
                    char *errBuf, size_t errBufLength) {
    mjrOutputCallback = output;
    mjrExitCallback = exitCallback;
    mjrCallbackContext = context;
    if (mjrBooted) return 0;
    if (dataPath == NULL) {
        mjr_set_error(errBuf, errBufLength, "path rootfs kosong", 22);
        return -22;
    }

    int err = mount_root(&fakefs, dataPath);
    if (err < 0) {
        mjr_set_error(errBuf, errBufLength, "mount fakefs rootfs", err);
        return err;
    }
    err = become_first_process();
    if (err < 0) {
        mjr_set_error(errBuf, errBufLength, "become_first_process", err);
        return err;
    }

    create_some_device_nodes();
    generic_setattrat(AT_PWD, "/",
                      (struct attr){.type = attr_mode, .mode = 0755},
                      false);
    do_mount(&procfs, "proc", "/proc", "", 0);
    do_mount(&devptsfs, "devpts", "/dev/pts", "", 0);

    // Folder bersama host Documents/MJR Files -> /mnt/mjr.
    // realfs adalah filesystem host iSH; mount ini nyata, file
    // yang ditulis Alpine di /mnt/mjr terlihat di Files dan
    // sebaliknya. Gagal mount tidak menggagalkan boot, tapi
    // dilaporkan lewat output terminal supaya tidak diklaim ada.
    generic_mkdirat(AT_PWD, "/mnt", 0755);
    generic_mkdirat(AT_PWD, "/mnt/mjr", 0755);
    if (sharedPath != NULL) {
        int mountErr = do_mount(&realfs, sharedPath, "/mnt/mjr",
                                "", 0);
        if (mountErr < 0 && mjrOutputCallback != NULL) {
            char note[256];
            int n = snprintf(note, sizeof(note),
                "[MJR] mount /mnt/mjr gagal (error %d), folder "
                "bersama tidak tersedia sesi ini\r\n", -mountErr);
            if (n > 0) {
                mjrOutputCallback(context, note,
                                  (size_t)n < sizeof(note)
                                      ? (size_t)n
                                      : sizeof(note) - 1);
            }
        }
    }

    mjr_write_resolv_conf();

    tty_drivers[TTY_CONSOLE_MAJOR] = &mjr_console_driver;
    set_console_device(TTY_CONSOLE_MAJOR, 1);
    err = create_stdio("/dev/console", TTY_CONSOLE_MAJOR, 1);
    if (err < 0) {
        mjr_set_error(errBuf, errBufLength, "create_stdio console",
                      err);
        return err;
    }
    exit_hook = mjr_exit_hook;

    // Init Alpine. Minirootfs punya /sbin/init (busybox); bila
    // exec gagal, fallback shell login sebagai init supaya sesi
    // tetap bisa dibuka dan kegagalannya terlihat, bukan diam.
    const char *envp =
        "TERM=xterm-256color\0"
        "HOME=/root\0"
        "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:"
        "/sbin:/bin\0"
        "SHELL=/bin/sh\0";
    err = do_execve("/sbin/init", 1, "/sbin/init\0", envp);
    if (err < 0) {
        int initErr = err;
        err = do_execve("/bin/sh", 2, "/bin/sh\0-l\0", envp);
        if (err < 0) {
            mjr_set_error(errBuf, errBufLength,
                          "exec /sbin/init dan /bin/sh", initErr);
            return err;
        }
    }
    task_start(current);
    mjrBooted = true;
    return 0;
}

int mjr_alpine_start_session(int cols, int rows,
                             char *errBuf, size_t errBufLength) {
    if (!mjrBooted) {
        mjr_set_error(errBuf, errBufLength,
                      "kernel Alpine belum boot", 22);
        return -22;
    }
    if (mjr_alpine_session_alive()) return mjrSessionPID;

    int err = become_new_init_child();
    if (err < 0) {
        mjr_set_error(errBuf, errBufLength,
                      "become_new_init_child", err);
        return err;
    }
    struct tty *tty = pty_open_fake(&mjr_pty_driver);
    if (IS_ERR(tty)) {
        err = (int)PTR_ERR(tty);
        mjr_set_error(errBuf, errBufLength, "pty_open_fake", err);
        return err;
    }
    char stdioFile[64];
    snprintf(stdioFile, sizeof(stdioFile), "/dev/pts/%d", tty->num);
    err = create_stdio(stdioFile, TTY_PSEUDO_SLAVE_MAJOR, tty->num);
    if (err < 0) {
        mjr_set_error(errBuf, errBufLength, "create_stdio pty", err);
        return err;
    }
    lock(&tty->lock);
    tty_set_winsize(tty, (struct winsize_){
        .col = (word_t)(cols > 0 ? cols : 80),
        .row = (word_t)(rows > 0 ? rows : 24),
    });
    unlock(&tty->lock);
    tty_release(tty);

    const char *envp =
        "TERM=xterm-256color\0"
        "HOME=/root\0"
        "USER=root\0"
        "LOGNAME=root\0"
        "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:"
        "/sbin:/bin\0"
        "SHELL=/bin/sh\0";
    err = do_execve("/bin/login", 3, "/bin/login\0-f\0root\0", envp);
    if (err < 0) {
        err = do_execve("/bin/sh", 2, "/bin/sh\0-l\0", envp);
    }
    if (err < 0) {
        mjr_set_error(errBuf, errBufLength,
                      "exec /bin/login dan /bin/sh", err);
        return err;
    }
    mjrSessionTTY = tty;
    mjrSessionPID = (int)current->pid;
    task_start(current);
    return mjrSessionPID;
}

void mjr_alpine_send_input(const char *bytes, size_t length) {
    if (mjrSessionTTY == NULL || bytes == NULL || length == 0) return;
    tty_input(mjrSessionTTY, bytes, length, false);
}

void mjr_alpine_resize(int cols, int rows) {
    if (mjrSessionTTY == NULL) return;
    lock(&mjrSessionTTY->lock);
    tty_set_winsize(mjrSessionTTY, (struct winsize_){
        .col = (word_t)(cols > 0 ? cols : 80),
        .row = (word_t)(rows > 0 ? rows : 24),
    });
    unlock(&mjrSessionTTY->lock);
}

void mjr_alpine_hangup(void) {
    if (mjrSessionTTY == NULL) return;
    struct tty *tty = mjrSessionTTY;
    mjrSessionTTY = NULL;
    mjrSessionPID = 0;
    lock(&tty->lock);
    tty_hangup(tty);
    unlock(&tty->lock);
}

#else // core iSH tidak tertanam di build ini: stub jujur

bool mjr_alpine_core_available(void) { return false; }
bool mjr_alpine_booted(void) { return false; }
bool mjr_alpine_session_alive(void) { return false; }

int mjr_alpine_boot(const char *dataPath, const char *sharedPath,
                    MJRAlpineOutputCallback output,
                    MJRAlpineExitCallback exitCallback,
                    void *context,
                    char *errBuf, size_t errBufLength) {
    (void)dataPath; (void)sharedPath; (void)output;
    (void)exitCallback; (void)context;
    if (errBuf != NULL && errBufLength > 0) {
        snprintf(errBuf, errBufLength,
                 "core Alpine (iSH) tidak tertanam di build ini; "
                 "build CI resmi menanamnya, mode Native tetap jalan");
    }
    return -95; // ENOTSUP
}

int mjr_alpine_start_session(int cols, int rows,
                             char *errBuf, size_t errBufLength) {
    (void)cols; (void)rows;
    if (errBuf != NULL && errBufLength > 0) {
        snprintf(errBuf, errBufLength,
                 "core Alpine (iSH) tidak tertanam di build ini");
    }
    return -95;
}

void mjr_alpine_send_input(const char *bytes, size_t length) {
    (void)bytes; (void)length;
}
void mjr_alpine_resize(int cols, int rows) { (void)cols; (void)rows; }
void mjr_alpine_hangup(void) {}

#endif
