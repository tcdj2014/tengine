#include <fcntl.h>
#include <unistd.h>

int
main(void)
{
    int fd;

    fd = open("/tmp/pwrite-shim-test", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (fd < 0) {
        return 2;
    }

    if (pwrite(fd, "x", 1, 0) != 1) {
        return 3;
    }

    close(fd);
    unlink("/tmp/pwrite-shim-test");

    return 0;
}
