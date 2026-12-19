// C++ runtime for esp-ndf (no libstdc++): heap-backed new/delete, pure-virtual trap, the bits the ABI needs.
#include <stddef.h>
#include <new>
#include <console.h>
extern "C" void *malloc(size_t); extern "C" void free(void *); extern "C" void abort(void);   // components/lib/heap.c, components/lib/stdlib.c

// etl::print()/etl::println() (etl/print.h) forward every character to this
// port.  The weak default writes to the SDK console; an application that wants
// another sink defines a strong etl_putchar() of its own.
extern "C" __attribute__((weak)) void etl_putchar(int c) { putchar(c); }

void *operator new(size_t n) { void *p = malloc(n ? n : 1); if (!p) abort(); return p; }   // no exceptions: fail hard
void *operator new[](size_t n) { return operator new(n); }
void *operator new(size_t n, const std::nothrow_t &) noexcept { return malloc(n ? n : 1); }
void *operator new[](size_t n, const std::nothrow_t &) noexcept { return malloc(n ? n : 1); }
void operator delete(void *p) noexcept { free(p); }
void operator delete[](void *p) noexcept { free(p); }
void operator delete(void *p, size_t) noexcept { free(p); }
void operator delete[](void *p, size_t) noexcept { free(p); }

extern "C" {
void *__dso_handle = 0;
void __cxa_pure_virtual(void) { abort(); }
int __cxa_atexit(void (*)(void *), void *, void *) { return 0; }   // statics live for ever (no exit)

// newlib's assert() is undefined without a libc (the ETL's default assert function, etl_profile.h:
// ETL_USE_ASSERT_FUNCTION, calls it): report like NDF_ASSERT and halt, components/soc/esp32s3/sys.c
void ndf_assert_fail(const char *file, int line, const char *cond) __attribute__((noreturn));
void __assert_func(const char *file, int line, const char *func, const char *expr)
{
    (void)func;
    ndf_assert_fail(file, line, expr);
}
}
