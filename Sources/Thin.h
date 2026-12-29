#pragma once
// 把一个字的轮廓削细。坐标按一千分之一个字高算（先把轮廓缩放到 1000 单位一个字）。
// 进来的轮廓要先去掉重叠（iOS 上用 CGPath.normalized）。
typedef struct { float x0, y0, cx, cy, x1, y1; int quad; } ThinSeg;   // 直线 quad = 0；二次曲线 quad = 1
/// segs：所有轮廓的线段接在一起；counts：每条轮廓几段。
/// 笔画半宽 h 削成 min(h, a + b*h)。rough 大于 0：先把毛边抹平这么宽（毛笔字用）。
/// full、thin：段数一样的两份轮廓，中间的粗细在两者之间按比例走。返回总段数；out_counts 每条轮廓的段数；cap 不够返回 -1。
int thin_glyph(const ThinSeg *segs, const int *counts, int contours, float a, float b, float rough,
               ThinSeg *full, ThinSeg *thin, int *out_counts, int cap, float *half_width);
