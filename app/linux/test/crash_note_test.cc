#include "../runner/crash_note.h"

#include <fcntl.h>
#include <signal.h>
#include <sys/mman.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <thread>

namespace {
volatile int* bad;
void Prior(int) {
  const auto written = write(STDERR_FILENO, "chained", 7);
  (void)written;
}
__attribute__((noinline)) void Fault() { *bad = 1; }
}  // namespace

int main(int argc, char** argv) {
  if (argc != 4) return 1;
  int fd = open(argv[3], O_RDONLY);
  if (fd < 0 || mmap(nullptr, 4096, PROT_READ, MAP_PRIVATE, fd, 0) == MAP_FAILED)
    return 2;
  char stack[] = "private-stack-marker";
  char* heap = strdup("private-heap-marker");
  signal(SIGSEGV, Prior);
  signal(SIGABRT, Prior);
  if (!crash_note::Install(argv[2], "DartPDF crash note 1\nApp: 16.7.1 (65), Snap\n"
                                   "System: Linux 6.8.1, x64\nGraphics: unknown"))
    return 3;
  crash_note::RefreshModules();
  if (!strcmp(argv[1], "thread")) std::thread(Fault).join();
  if (!strcmp(argv[1], "abort")) abort();
  Fault();
  printf("%s %s", stack, heap);
  return 4;
}
