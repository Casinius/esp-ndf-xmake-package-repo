#pragma once
#ifdef __cplusplus
extern "C" {
#endif
#include <stddef.h>
#include <stdint.h>
void md5(const void *data, size_t len, uint8_t out[16]);

#ifdef __cplusplus
}
#endif
