/* ETL configuration for esp-ndf: included by etl/platform.h from this
 * directory (the ETL can also be configured per project with a profile header
 * of its own, @see the ETL documentation).
 *
 * The runtime below the ETL is the SDK's: no libstdc++, no exceptions, no
 * RTTI, and ndf_panic() as the last word on a broken invariant.
 */
#pragma once

/* No exceptions: ETL_THROW_EXCEPTIONS is deliberately not defined, so the ETL
 * compiles its no-throw paths (the SDK builds with -fno-exceptions). */

/* Short error text: ETL_VERBOSE_ERRORS is deliberately not defined, and
 * ETL_LOG_ERRORS is off (it would need an error_handler callback and the
 * etl::function machinery). */

/* No STL: the SDK links no libstdc++, and GCC 15's libstdc++ marks the hosted
 * headers (<ostream>, <string_view>, <cmath> through <math.h>, ...) as
 * unavailable under -ffreestanding.  ETL_NO_STL makes the ETL use its own
 * type traits, limits, algorithms and hashes, so only C headers remain. */
#define ETL_NO_STL

/* The compiler's <initializer_list> is a freestanding header and is already
 * part of std; without this the ETL (in no-STL mode) defines its own
 * std::initializer_list, which clashes with it. */
#define ETL_FORCE_STD_INITIALIZER_LIST

/* Runtime checks.  ETL_CHECK_PUSH_POP makes push()/pop() verify the capacity,
 * and ETL_USE_ASSERT_FUNCTION routes every failed ETL precondition to the
 * function installed with etl::set_assert_function(); the default assert
 * (assert(false) from <assert.h>) lands in __assert_func, which
 * components/lib/cxx/cxx.cpp points at ndf_assert_fail() -> ndf_panic().
 * An application can install its own hook instead:
 *
 *   etl::set_assert_function(my_handler);
 */
#define ETL_CHECK_PUSH_POP
#define ETL_USE_ASSERT_FUNCTION
