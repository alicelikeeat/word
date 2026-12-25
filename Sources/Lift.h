#ifndef LIFT_H
#define LIFT_H
#include <stdint.h>

// 拍照取字：从一张照片里把字拓下来，一个个切开，描成轮廓，写成一个真的字体文件。
// 不碰苹果的界面，也不联网，在哪台机器上都能测。

/// 灰度照片 → 墨有多浓（0–255）。底色深浅不匀、碑帖黑底白字都行。light：字比底亮吗
void lift_ink(const uint8_t *gray, int w, int h, uint8_t *ink, int *light);

/// 切成一个个字。label 里写着每个像素归第几个字（从 1 数起），box 是每个字的 x y w h，cell 是它站的那一格。
/// along：0 自己看，1 竖排从右往左，2 横排从左往右，3 横排从右往左。回来有几个字
int lift_cells(const uint8_t *ink, int w, int h, int along, uint16_t *label, int32_t *box, int32_t *cell, int most, int *found);

/// 字的长相：笔画多粗、字面多大（都按一格的百分比）、横画往上斜多少度
void lift_look(const uint8_t *ink, const uint16_t *label, int w, int h, const int32_t *cell, int count, float *stroke, float *face, float *tilt);

typedef struct { int16_t x, y; uint8_t on; } LiftPoint;

/// 描一个字的轮廓，1000 一个字身，字心在 (500, 360)。ends 是每一圈最后一个点。回来有几圈，点数写在 count
int lift_trace(const uint8_t *ink, const uint16_t *label, int w, int h, const int32_t *cell, int which, float size, LiftPoint *pts, int maxPts, uint16_t *ends, int maxEnds, int *count);

typedef struct { uint32_t code; int32_t firstPoint, points, firstEnd, ends; } LiftGlyph;

/// 写成 TrueType。glyphs 按码位从小到大。out 用完要 free
int lift_font(const char *family, const LiftGlyph *glyphs, int n, const LiftPoint *pts, const uint16_t *ends, uint8_t **out);

/// 量一款字体：样张一格一个字，白字黑底。字面、笔画粗按像素；vary 是粗细变化，毛笔大，匀笔小
void lift_gauge(const uint8_t *ink, int w, int h, int cell, float *face, float *stroke, float *vary);

/// 照片里的一个字和一款字体写的同一个字有多像，1 是一模一样。先都缩成一样大
float lift_alike(const uint8_t *a, const uint16_t *label, int aw, int ah, int which, const uint8_t *b, int bw, int bh);

/// 切错了改一刀：两个并成一个；一个从 at 切开，across 是竖着切。后面的号数跟着挪
void lift_merge(uint16_t *label, int n, int into, int gone);
void lift_split(uint16_t *label, int w, int h, int which, int across, int at);

#endif
