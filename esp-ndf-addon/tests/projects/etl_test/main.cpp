// ETL (Embedded Template Library) on esp-ndf: fixed-capacity containers, no
// libstdc++, no exceptions, no RTTI.  The ETL profile is
// components/lib/etl/include/etl_profile.h (ETL_NO_STL, checks on, asserts to
// ndf_panic); the C++23 facilities come from the compiler and the freestanding
// headers (<utility> for std::to_underlying, consteval).
#include <utility>

#include <etl/algorithm.h>
#include <etl/map.h>
#include <etl/queue.h>
#include <etl/string.h>
#include <etl/vector.h>

#include <ndf.h>
#include <console.h>
#include <heap.h>
#include <sys.h>

// C++23: a consteval helper computes a container capacity at compile time
consteval int capacity_for(int n) { return n * 2; }
static_assert(capacity_for(4) == 8);

// C++23: std::to_underlying, and the ETL profile really is the no-exception one
enum class prio : uint8_t { low = 1, mid = 2, high = 3 };
static_assert(std::to_underlying(prio::high) == 3);
static_assert(ETL_USING_EXCEPTIONS == 0);
static_assert(ETL_NOT_USING_STL == 1);

// a non-trivial element: the containers must construct and destroy in place
struct item {
    static int live;
    int value;
    explicit item(int v) : value(v) { live++; }
    item(const item &o) : value(o.value) { live++; }
    ~item() { live--; }
};
int item::live;

static int checks, fails;

#define CHECK(c, ...) do { checks++; if (c) printf("PASS "); else { printf("FAIL "); fails++; } \
    printf(__VA_ARGS__); printf("\n"); } while (0)

NDF_MAIN
{
    printf("=== etl_test: ETL 20.49.0, no libstdc++, no exceptions ===\n");
    const size_t h0 = heap_free();

    // etl::vector: static capacity, iterators, insert/erase, etl::sort
    etl::vector<int, capacity_for(4)> v;
    for (int i : { 5, 3, 9, 1, 7 }) v.push_back(i);
    etl::sort(v.begin(), v.end());
    CHECK(v.size() == 5 && v.capacity() == 8 && v[0] == 1 && v[4] == 9 && v.front() == 1 && v.back() == 9,
          "etl::vector<int, 8>: size %u capacity %u, sorted %d..%d", (unsigned)v.size(),
          (unsigned)v.capacity(), v.front(), v.back());
    v.insert(v.begin() + 2, 4);
    v.erase(v.begin());
    CHECK(v.size() == 5 && v[1] == 4 && v[4] == 9, "etl::vector insert/erase: %d %d %d", v[0], v[1], v[4]);

    // a non-trivial element: constructors/destructors run, nothing leaks
    {
        etl::vector<item, 4> items;
        items.push_back(item(1));
        items.emplace_back(2);
        CHECK(item::live == 2, "etl::vector<item>: %d live objects", item::live);
        items.clear();
        CHECK(item::live == 0, "etl::vector<item>::clear destroyed the elements");
    }

    // etl::map: ordered, fixed node capacity, find/iterate
    etl::map<int, int, 8> m;
    m.insert(etl::pair<const int, int>(2, 20));
    m.insert(etl::pair<const int, int>(1, 10));
    m.insert(etl::pair<const int, int>(3, 30));
    etl::map<int, int, 8>::iterator it = m.find(2);
    int sum = 0;
    for (const auto &kv : m) sum += kv.second;
    CHECK(m.size() == 3 && it != m.end() && it->second == 20 && sum == 60 && m.begin()->first == 1,
          "etl::map<int,int,8>: %u entries, find(2) %d, sum %d, begin %d", (unsigned)m.size(),
          it == m.end() ? -1 : it->second, sum, m.begin()->first);
    m.erase(1);
    CHECK(m.size() == 2 && m.find(1) == m.end(), "etl::map erase(1): %u entries left", (unsigned)m.size());

    // etl::queue: FIFO over a static ring
    etl::queue<int, 8> q;
    for (int i = 0; i < 4; i++) q.push(i * 10);
    int first = q.front();
    q.pop();
    CHECK(!q.empty() && q.size() == 3 && first == 0 && q.front() == 10 && q.back() == 30,
          "etl::queue<int,8> FIFO: first %d, now %d..%d, size %u", first, q.front(), q.back(),
          (unsigned)q.size());
    while (!q.empty()) q.pop();
    CHECK(q.empty() && q.size() == 0, "etl::queue drained");

    // etl::string: fixed capacity, no heap
    etl::string<16> s("etl");
    s.append(" container");
    const int found = (int)s.find("cont");
    CHECK(s.size() == 13 && s == "etl container" && found == 4 && s.c_str()[12] == 'r',
          "etl::string<16>: \"%s\" (%u chars, find \"cont\" at %d)", s.c_str(), (unsigned)s.size(), found);
    s.clear();
    s.append("fixed");
    CHECK(s == "fixed" && s.capacity() == 16, "etl::string<16> reuse: \"%s\"", s.c_str());

    // every container above is static: the heap did not move
    CHECK(heap_free() == h0, "no container touched the heap (free %u, was %u)", (unsigned)heap_free(),
          (unsigned)h0);

    printf("=== unit: %d/%d passed ===\n", checks - fails, checks);
    for (;;) {}
}
