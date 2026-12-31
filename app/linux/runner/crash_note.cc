#include "crash_note.h"

#include <dlfcn.h>
#include <fcntl.h>
#include <limits.h>
#include <link.h>
#include <signal.h>
#include <ucontext.h>
#include <unistd.h>

#include <atomic>
#include <cstdint>
#include <cstring>
#include <regex>

namespace crash_note {
namespace {
struct Segment {
  uintptr_t start, end, base;
  char name[90];
};
struct Table {
  Segment segments[512];
  size_t count;
};
// Publish immutable snapshots. The second one includes late-loaded plugins.
Table initial, refreshed;
std::atomic<Table*> modules{nullptr};
static_assert(ATOMIC_POINTER_LOCK_FREE == 2, "signal-safe publication");
std::atomic_flag writing = ATOMIC_FLAG_INIT;
struct sigaction previous[NSIG];
alignas(16) unsigned char alternate[128 * 1024];
char path[PATH_MAX], header[512], line[128];
size_t header_size;

int Collect(dl_phdr_info* info, size_t, void* data) {
  auto& table = *static_cast<Table*>(data);
  const char* name = info->dlpi_name;
  if (!name || !*name) {
    name = "dart_pdf_editor_app";
  } else if (const char* slash = strrchr(name, '/')) {
    name = slash + 1;
  }
  static const std::regex allowed(
      R"(^(dart_pdf_editor_app|[a-zA-Z0-9_.+-]{1,64}\.so(\.[0-9]{1,4}){0,4})$)");
  if (strlen(name) >= sizeof(Segment::name) || !std::regex_match(name, allowed))
    name = "other";
  for (int i = 0; i < info->dlpi_phnum; ++i) {
    const auto& p = info->dlpi_phdr[i];
    if (p.p_type != PT_LOAD || !(p.p_flags & PF_X)) continue;
    if (table.count == 512) return 1;
    auto& s = table.segments[table.count++];
    s.base = info->dlpi_addr;
    s.start = s.base + p.p_vaddr;
    s.end = s.start + p.p_memsz;
    strcpy(s.name, name);
  }
  return 0;
}

const char* Reason(int sig) {
  switch (sig) {
    case SIGSEGV: return "SIGSEGV";
    case SIGBUS: return "SIGBUS";
    case SIGABRT: return "SIGABRT";
    case SIGILL: return "SIGILL";
    case SIGFPE: return "SIGFPE";
    case SIGTRAP: return "SIGTRAP";
    default: return nullptr;
  }
}

bool Write(int fd, const char* bytes, size_t length) {
  while (length) {
    const ssize_t n = write(fd, bytes, length);
    if (n <= 0) return false;
    length -= n;
    bytes += n;
  }
  return true;
}

bool Frame(int fd, const Table* table, uintptr_t pc, bool first) {
  const char* name = "other";
  uint32_t offset = 0;
  for (size_t i = 0; i < table->count; ++i) {
    const auto& s = table->segments[i];
    if (pc < s.start || pc >= s.end) continue;
    if (pc - s.base <= UINT32_MAX) {
      name = s.name;
      offset = static_cast<uint32_t>(pc - s.base);
    }
    break;
  }
  // Never substitute an absolute PC for an unknown allocation base.
  if (!first && !offset && !strcmp(name, "other")) return false;
  size_t n = 0;
  line[n++] = '\n';
  while (*name) line[n++] = *name++;
  line[n++] = '+';
  line[n++] = '0';
  line[n++] = 'x';
  bool started = false;
  for (int shift = 28; shift >= 0; shift -= 4) {
    const auto digit = (offset >> shift) & 15;
    if (digit || started || !shift) {
      line[n++] = "0123456789abcdef"[digit];
      started = true;
    }
  }
  return Write(fd, line, n);
}

void Capture(int sig, const ucontext_t* context) {
  uintptr_t pc, fp, sp;
#if defined(__x86_64__)
  pc = context->uc_mcontext.gregs[REG_RIP];
  fp = context->uc_mcontext.gregs[REG_RBP];
  sp = context->uc_mcontext.gregs[REG_RSP];
#elif defined(__aarch64__)
  pc = context->uc_mcontext.pc;
  fp = context->uc_mcontext.regs[29];
  sp = context->uc_mcontext.sp;
#elif defined(__arm__)
  pc = context->uc_mcontext.arm_pc;
  fp = context->uc_mcontext.arm_fp;
  sp = context->uc_mcontext.arm_sp;
#else
  return;
#endif
  const auto* table = modules.load(std::memory_order_acquire);
  const int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0600);
  if (fd < 0) return;
  const char* reason = Reason(sig);
  if (Write(fd, header, header_size) && Write(fd, reason, strlen(reason)) &&
      Write(fd, "\nWhere:", 7) && Frame(fd, table, pc, true)) {
    // pread fails cleanly on an unmapped frame pointer. Only read the two
    // frame-chain words, never dereference a stack pointer in the handler.
    const int mem = open("/proc/self/mem", O_RDONLY | O_CLOEXEC);
    if (mem >= 0) {
      for (int i = 1; i < 32; ++i) {
        if (fp < sp || fp - sp > 8 * 1024 * 1024 || fp % sizeof(uintptr_t)) break;
        uintptr_t pair[2];
        if (pread(mem, pair, sizeof(pair), static_cast<off_t>(fp)) != sizeof(pair)) break;
        if (!pair[1] || !Frame(fd, table, pair[1], false) || pair[0] <= fp) break;
        fp = pair[0];
      }
      close(mem);
    }
  }
  close(fd);
}

void Handle(int sig, siginfo_t* info, void* context) {
  if (!writing.test_and_set(std::memory_order_relaxed))
    Capture(sig, static_cast<ucontext_t*>(context));
  const auto& prior = previous[sig];
  if (prior.sa_handler != SIG_DFL && prior.sa_handler != SIG_IGN) {
    if (prior.sa_flags & SA_SIGINFO)
      prior.sa_sigaction(sig, info, context);
    else
      prior.sa_handler(sig);
  }
  struct sigaction action{};
  action.sa_handler = SIG_DFL;
  sigemptyset(&action.sa_mask);
  sigaction(sig, &action, nullptr);
  // Pending on this same thread until the kernel restores its signal mask.
  raise(sig);
}
}  // namespace

void RefreshModules() {
  if (modules.load() != &initial) return;
  dl_iterate_phdr(Collect, &refreshed);
  modules.store(&refreshed, std::memory_order_release);
}

bool Install(const char* file, const char* prefix) {
  if (modules.load() || !file || !prefix || strlen(file) >= sizeof(path) ||
      strlen(prefix) + sizeof("\nStopped: ") > sizeof(header)) return false;
  strcpy(path, file);
  strcpy(header, prefix);
  strcat(header, "\nStopped: ");
  header_size = strlen(header);
  dl_iterate_phdr(Collect, &initial);
  modules.store(&initial, std::memory_order_release);
  stack_t stack{};
  if (sigaltstack(nullptr, &stack) == 0 && (stack.ss_flags & SS_DISABLE)) {
    stack.ss_flags = 0;
    stack.ss_sp = alternate;
    stack.ss_size = sizeof(alternate);
    sigaltstack(&stack, nullptr);
  }
  for (int sig : {SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGTRAP}) {
    auto& prior = previous[sig];
    if (sigaction(sig, nullptr, &prior) || prior.sa_handler == SIG_IGN) continue;
    if (prior.sa_handler != SIG_DFL) {
      // Leave VM-owned traps (including recoverable faults) entirely alone.
      Dl_info owner{};
      if (!dladdr(reinterpret_cast<void*>(prior.sa_handler), &owner) ||
          !owner.dli_fname || strstr(owner.dli_fname, "libflutter") ||
          strstr(owner.dli_fname, "libdart") || strstr(owner.dli_fname, "libapp.so"))
        continue;
    }
    struct sigaction action{};
    action.sa_sigaction = Handle;
    action.sa_mask = prior.sa_mask;
    action.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigaction(sig, &action, nullptr);
  }
  return true;
}
}  // namespace crash_note
