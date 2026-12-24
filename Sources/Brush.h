#pragma once
#include <stdint.h>
/// 一个字里每一处的毛什么时候写干。cov 是 n×n 的字形（0 到 255）；
/// 写进 out：每个像素两格，先是字形，再是毛（255 最后才干，0 最先干）
void brush_hair(const uint8_t *cov, int n, uint32_t seed, uint8_t *out);
