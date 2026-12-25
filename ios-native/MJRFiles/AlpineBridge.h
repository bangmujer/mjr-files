// AlpineBridge.h — jembatan MJR Files ke core emulator iSH.
//
// Mode Alpine adalah Alpine Linux i386 yang diemulasi core iSH
// (usermode x86 emulation + syscall translation), BUKAN shell
// native iOS dan BUKAN root iOS: uid 0 di dalam Alpine adalah
// root emulasi di dalam sandbox app. Core iSH di-clone + dibuild
// di CI dari commit pin di bawah; lisensi GPLv3 (kontribusi
// sesudah commit tertentu juga GPLv2) + LICENSE.IOS, lihat
// THIRD_PARTY_NOTICES.md di root repo.
//
// Bila header core tidak ada saat compile (build lokal tanpa
// langkah CI Alpine), bridge menjadi stub jujur:
// mjr_alpine_core_available() == false dan boot mengembalikan
// error. Tidak ada interpreter pengganti yang dilabeli Alpine.

#ifndef MJR_ALPINE_BRIDGE_H
#define MJR_ALPINE_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Pin upstream yang dipakai CI. Naikkan hanya sesudah build +
// tes perangkat dengan pin baru.
#define MJR_ISH_COMMIT "35bf43d137364ebbbc155be7d1d7aa980b49333d"
#define MJR_ALPINE_VERSION "3.19.1"
#define MJR_ALPINE_ARCH "x86"
#define MJR_ALPINE_SHA256 \
    "2467f8ba0fc1539f1d6f4143dac02e8c573e88ee18a4e0024a66adc26202a82b"

typedef void (*MJRAlpineOutputCallback)(void *context,
                                        const char *bytes,
                                        size_t length);
// isInit != 0: proses init Alpine keluar, kernel emulasi tidak
// bisa di-boot ulang dalam proses app yang sama (restart app).
typedef void (*MJRAlpineExitCallback)(void *context, int pid,
                                      int code, int isInit);

bool mjr_alpine_core_available(void);
bool mjr_alpine_booted(void);
bool mjr_alpine_session_alive(void);

// Boot kernel emulasi sekali per proses app. dataPath = folder
// "data" fakefs rootfs persisten, sharedPath = folder host yang
// dimount realfs ke /mnt/mjr di dalam Alpine (boleh NULL).
// Return 0 sukses, negatif = error iSH/POSIX, pesan di errBuf.
int mjr_alpine_boot(const char *dataPath, const char *sharedPath,
                    MJRAlpineOutputCallback output,
                    MJRAlpineExitCallback exitCallback,
                    void *context,
                    char *errBuf, size_t errBufLength);

// Mulai sesi shell login root emulasi (/bin/login -f root,
// fallback /bin/sh -l) di pty baru. Return pid emulasi > 0,
// atau negatif bila gagal.
int mjr_alpine_start_session(int cols, int rows,
                             char *errBuf, size_t errBufLength);

void mjr_alpine_send_input(const char *bytes, size_t length);
void mjr_alpine_resize(int cols, int rows);
// Putus sesi shell sekarang (tty hangup). Kernel tetap booted,
// sesi baru bisa dimulai tanpa restart app.
void mjr_alpine_hangup(void);

#ifdef __cplusplus
}
#endif

#endif
