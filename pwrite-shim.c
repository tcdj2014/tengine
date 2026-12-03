/*
 * pwrite shim for restricted container runtimes.
 *
 * Some seccomp/security profiles deny the pwrite64 syscall with EPERM.
 * nginx writes its pid file with pwrite(2), so the master fails to start:
 *   [crit] pwrite() "/run/nginx.pid" failed (1: Operation not permitted)
 *
 * Reimplement pwrite/pwritev on top of lseek(2) + write(2)/writev(2), which
 * those profiles normally allow. Loaded via LD_PRELOAD only for nginx.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <sys/types.h>
#include <sys/uio.h>
#include <unistd.h>

ssize_t
pwrite(int fd, const void *buf, size_t count, off_t offset)
{
    off_t saved, pos;
    ssize_t n;
    int err;

    saved = lseek(fd, 0, SEEK_CUR);
    if (saved == (off_t) -1) {
        return -1;
    }

    pos = lseek(fd, offset, SEEK_SET);
    if (pos == (off_t) -1) {
        return -1;
    }

    n = write(fd, buf, count);
    err = errno;

    if (lseek(fd, saved, SEEK_SET) == (off_t) -1 && n != -1) {
        return -1;
    }

    errno = err;
    return n;
}

ssize_t
pwritev(int fd, const struct iovec *iov, int iovcnt, off_t offset)
{
    off_t saved, pos;
    ssize_t n;
    int err;

    saved = lseek(fd, 0, SEEK_CUR);
    if (saved == (off_t) -1) {
        return -1;
    }

    pos = lseek(fd, offset, SEEK_SET);
    if (pos == (off_t) -1) {
        return -1;
    }

    n = writev(fd, iov, iovcnt);
    err = errno;

    if (lseek(fd, saved, SEEK_SET) == (off_t) -1 && n != -1) {
        return -1;
    }

    errno = err;
    return n;
}
