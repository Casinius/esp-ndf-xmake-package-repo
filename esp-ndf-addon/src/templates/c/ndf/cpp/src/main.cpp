/* esp-ndf C++ template: sort a table, allocate from the heap, print it.
 *
 *   xmake f --board=devkit
 *   xmake                 # app.elf + images
 *   xmake install         # flash
 *   xmake run             # flash + serial monitor
 *
 * The SDK headers are C++-safe: each one carries its own C linkage guard, so
 * they are included here directly, with no wrapper.  The entry point is
 * NDF_MAIN, because C++ mangles main() while the startup code calls the plain
 * C symbol.
 *
 * No libstdc++: new/delete, the pure-virtual trap and the static constructors
 * come from components/lib/cxx/cxx.cpp (enabled by these .cpp sources), no
 * exceptions and no RTTI.  Header-only std parts (std::array, std::sort, ...)
 * work as usual.
 */
#include <array>
#include <algorithm>

#include <ndf.h>
#include <console.h>
#include <heap.h>
#include <sys.h>

struct task { int prio; const char *name; };

static void print_tasks(const std::array<task, 4> &tasks)
{
    for (const task &t : tasks) printf("  %d  %s\n", t.prio, t.name);
}

NDF_MAIN
{
    std::array<task, 4> tasks = {{ { 3, "log" }, { 1, "radio" }, { 4, "ui" }, { 2, "audio" } }};
    printf("ndf C++: tasks, highest priority last\n");
    print_tasks(tasks);

    std::sort(tasks.begin(), tasks.end(), [](const task &a, const task &b) { return a.prio < b.prio; });
    printf("sorted by priority:\n");
    print_tasks(tasks);

    /* new/delete are heap-backed (malloc/free), so the heap is back where it started */
    size_t free0 = heap_free();
    int *scratch = new int[tasks.size()];
    for (size_t i = 0; i < tasks.size(); i++) scratch[i] = tasks[i].prio * 10;
    printf("new int[%u]: %d %d %d %d, heap delta %d bytes\n", (unsigned)tasks.size(),
           scratch[0], scratch[1], scratch[2], scratch[3], (int)(free0 - heap_free()));
    delete[] scratch;

    for (;;) {
        delay_ms(1000);
        printf("tick %u ms, heap free %u\n", (unsigned)time_ms(), (unsigned)heap_free());
    }
}
