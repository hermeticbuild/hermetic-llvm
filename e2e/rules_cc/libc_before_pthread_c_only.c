#include <fcntl.h>
#include <unistd.h>

int open_and_close(const char *path) {
  int fd = open(path, O_RDONLY);
  if (fd >= 0) {
    close(fd);
  }
  return fd;
}
