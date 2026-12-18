/* esp-ndf C++ template: C++23 and the Embedded Template Library.
 *
 *   xmake f --board=devkit
 *   xmake                 # app.elf + images
 *   xmake install         # flash
 *   xmake run             # flash + serial monitor
 *
 * The SDK headers are C++-safe (each one carries its own C linkage guard), so
 * they are included here directly, with no wrapper.  The entry point is
 * NDF_MAIN, because C++ mangles main() while the startup code calls the plain
 * C symbol.
 *
 * The .cpp sources switch the C++ path on by themselves: -std=gnu++23, the
 * runtime in components/lib/cxx (new/delete, static constructors: no
 * libstdc++, no exceptions, no RTTI) and the ETL include directory.  ETL
 * containers have a fixed capacity, so nothing here touches the heap.
 */
#include <utility>

#include <etl/algorithm.h>
#include <etl/vector.h>

#include <ndf.h>
#include <console.h>
#include <sys.h>

enum class prio : unsigned char { low = 1, normal = 2, high = 3 };

// C++23: a consteval helper is the container capacity
consteval size_t max_tasks() { return 4; }

struct task { prio p; const char *name; };

NDF_MAIN
{
    etl::vector<task, max_tasks()> tasks;
    tasks.push_back({ prio::normal, "log" });
    tasks.push_back({ prio::high, "radio" });
    tasks.push_back({ prio::low, "ui" });

    // C++23: std::to_underlying gives the enum its rank
    etl::sort(tasks.begin(), tasks.end(), [](const task &a, const task &b) {
        return std::to_underlying(a.p) < std::to_underlying(b.p);
    });

    printf("ndf C++23 + ETL: %u tasks, highest priority last\n", (unsigned)tasks.size());
    for (const task &t : tasks) printf("  %u  %s\n", (unsigned)std::to_underlying(t.p), t.name);

    for (;;) {
        delay_ms(1000);
        printf("tick %u ms, %u tasks\n", (unsigned)time_ms(), (unsigned)tasks.size());
    }
}
