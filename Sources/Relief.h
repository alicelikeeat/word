#ifndef RELIEF_H
#define RELIEF_H
#include <stdint.h>
/// 把一个大字量一遍，给金、石、绣、瓷这些材质用。
/// cov：n×n 的字形浓淡；px：一个像素等于样本照片里的几个像素。
/// 出两张 m×m（m = n/2/fine）的图：
///   a（四个半精度浮点）：离边多远（里正外负）、这一笔的半宽、鼓起来的面朝 x、y 的坡度
///   b（四个字节）：笔势的方向（cos2θ、sin2θ）、横着笔势的丝纹、顺着笔势的丝纹
void relief(const uint8_t *cov, int32_t n, float px, uint32_t seed, int32_t fine, uint16_t *a, uint8_t *b);
void relief_edt(float *g, int n);
void relief_blur(float *a, int n, float s, float *t);
void relief_blur_in(float *a, int n, int W, int H, float s, float *t);
uint16_t relief_half(float f);
/// 火从字边上往外烧。a：relief 出的那一张（e×e）；unit：字有多大，样图里那么大是 1。
/// out：e×e，每点两个半精度浮点：落笔以后几秒烧到这里、离烧掉的边多远（里正外负）
void relief_burn(const uint16_t *a, int32_t e, float px, float unit, uint32_t seed, uint16_t *out);

/// 把一个大字切成钻石：每一笔沿着边切出刻面，底下顺着笔势一道 V 形，再让光按折射率 2.42 走一遍。
/// cov：n×n 的字形；px：一个像素等于样本照片里的几个像素；dot：屏幕上的一点等于这里几个像素。
/// ids：n×n，每点两个字节：第几片（低 12 位）、离外圈多近（高 4 位）；table：每片 16 个数，第 0 片空着。返回一共几片。
/// 每片：法线 xy、出射一 xy｜份量一、出射二 xy、空｜份量二、空、色散 xy｜这一片的中心 xy、转多少、正反和疏密
int32_t gem_cut(const uint8_t *cov, int32_t n, float px, uint32_t seed, int32_t most, float dot, uint8_t *ids, float *table);

/// 在金字上找镶钻的地方。row 为 0：一颗圆钻，挑那一点，没有点就挑最宽处；为 1：最长的一笔镶一列长方钻。
/// 每颗 8 个数：中心 xy、半宽、长宽比（圆的是 -1）、朝向 cos sin、编号、空。返回几颗，最多 6 颗
int32_t gem_set(const uint8_t *cov, int32_t n, float px, int32_t row, float *stones);
#endif
