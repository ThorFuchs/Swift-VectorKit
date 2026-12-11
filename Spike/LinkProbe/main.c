// SPDX-License-Identifier: Apache-2.0
#include <stdint.h>
#include <stdio.h>
uint32_t alpha_value(uint32_t n);
uint32_t beta_value(uint32_t n);
int main(void) {
    // "alpha-0".."alpha-9": 10 x 7 bytes; "beta-0".."beta-9": 10 x 6 bytes. 0 panics inside Rust and is caught.
    uint32_t a = alpha_value(10), b = beta_value(10), pa = alpha_value(0), pb = beta_value(0);
    printf("alpha=%u beta=%u alpha(0)=%u beta(0)=%u\n", a, b, pa, pb);
    return (a == 70 && b == 60 && pa == UINT32_MAX && pb == UINT32_MAX) ? 0 : 1;
}
