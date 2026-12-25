#include "Lift.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))
static float clampf(float v, float a, float b) { return v < a ? a : v > b ? b : v; }

// MARK: 去底

/// 方框平均。only 不是空的，就只算 only 为 0 的点
static void mean(const float *g, const uint8_t *only, int w, int h, int r, float *out) {
    double *s = calloc((size_t)(w + 1) * (h + 1), sizeof(double)), *c = only ? calloc((size_t)(w + 1) * (h + 1), sizeof(double)) : NULL;
    if (!s || (only && !c)) { free(s); free(c); memcpy(out, g, sizeof(float) * w * h); return; }
#define S(a, x, y) a[(size_t)(y) * (w + 1) + (x)]
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int use = !only || !only[y * w + x];
        S(s, x + 1, y + 1) = S(s, x, y + 1) + S(s, x + 1, y) - S(s, x, y) + (use ? g[y * w + x] : 0);
        if (c) S(c, x + 1, y + 1) = S(c, x, y + 1) + S(c, x + 1, y) - S(c, x, y) + use;
    }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int x0 = MAX(0, x - r), x1 = MIN(w, x + r + 1), y0 = MAX(0, y - r), y1 = MIN(h, y + r + 1);
        double t = S(s, x1, y1) - S(s, x0, y1) - S(s, x1, y0) + S(s, x0, y0);
        double n = c ? S(c, x1, y1) - S(c, x0, y1) - S(c, x1, y0) + S(c, x0, y0) : (double)(x1 - x0) * (y1 - y0);
        out[y * w + x] = n >= 1 ? (float)(t / n) : NAN;
    }
#undef S
    free(s); free(c);
}

static void blur(float *g, int w, int h, int r, float *tmp) { if (r < 1) return; for (int i = 0; i < 2; i++) { mean(g, NULL, w, h, r, tmp); memcpy(g, tmp, sizeof(float) * w * h); } }

static float otsu(const float *d, int n, float *lo, float *hi) {
    int hist[512] = {0};
    for (int i = 0; i < n; i++) hist[(int)clampf(d[i] + 256, 0, 511)]++;
    double all = 0; for (int i = 0; i < 512; i++) all += (double)i * hist[i];
    double wb = 0, sb = 0, best = -1; int t = 256; double a = 0, b = 0;
    for (int i = 0; i < 512; i++) {
        wb += hist[i]; sb += (double)i * hist[i];
        double wf = n - wb; if (wb < 1 || wf < 1) continue;
        double mb = sb / wb, mf = (all - sb) / wf, v = wb * wf * (mb - mf) * (mb - mf);
        if (v > best) { best = v; t = i; a = mb; b = mf; }
    }
    *lo = (float)a - 256; *hi = (float)b - 256;
    return (float)t - 256 + 0.5f;
}

/// 横竖各走一遍的腐蚀或膨胀
static void morph(const uint8_t *a, uint8_t *out, int w, int h, int r, int grow) {
    uint8_t *t = malloc((size_t)w * h); if (!t) { memcpy(out, a, (size_t)w * h); return; }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        uint8_t v = !grow; for (int k = -r; k <= r; k++) { int q = x + k; uint8_t p = q >= 0 && q < w ? a[y * w + q] : 0; if (grow ? p : !p) { v = grow; break; } } t[y * w + x] = v;
    }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        uint8_t v = !grow; for (int k = -r; k <= r; k++) { int q = y + k; uint8_t p = q >= 0 && q < h ? t[q * w + x] : 0; if (grow ? p : !p) { v = grow; break; } } out[y * w + x] = v;
    }
    free(t);
}

/// 连在一起的一片片。回来有几片；area、cx、cy、x0 y0 x1 y1 每片 7 个数
typedef struct { int area, x0, y0, x1, y1; double sx, sy; } Blob;
static int blobs(const uint8_t *a, int w, int h, int32_t *id, Blob **list) {
    int n = 0, cap = 256; Blob *b = malloc(sizeof(Blob) * cap); int *stack = malloc(sizeof(int) * (size_t)w * h);
    memset(id, 0, sizeof(int32_t) * (size_t)w * h);
    if (!b || !stack) { free(b); free(stack); *list = NULL; return 0; }
    for (int i = 0; i < w * h; i++) {
        if (!a[i] || id[i]) continue;
        if (n == cap) { cap *= 2; Blob *q = realloc(b, sizeof(Blob) * cap); if (!q) break; b = q; }
        Blob z = {0, w, h, 0, 0, 0, 0}; int top = 0; stack[top++] = i; id[i] = n + 1;
        while (top) {
            int p = stack[--top], x = p % w, y = p / w;
            z.area++; z.sx += x; z.sy += y; z.x0 = MIN(z.x0, x); z.x1 = MAX(z.x1, x); z.y0 = MIN(z.y0, y); z.y1 = MAX(z.y1, y);
            for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                int X = x + dx, Y = y + dy; if (X < 0 || Y < 0 || X >= w || Y >= h) continue;
                int q = Y * w + X; if (a[q] && !id[q]) { id[q] = n + 1; stack[top++] = q; }
            }
        }
        b[n++] = z;
    }
    free(stack); *list = b; return n;
}

/// 笔画大约多粗：面积的两倍除以边长
static float thick(const uint8_t *a, int w, int h) {
    double area = 0, edge = 0;
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) if (a[y * w + x]) { area++; if (!a[y * w + x - 1] || !a[y * w + x + 1] || !a[(y - 1) * w + x] || !a[(y + 1) * w + x]) edge++; }
    return edge > 0 ? (float)(2 * area / edge) : 1;
}

void lift_ink(const uint8_t *gray, int w, int h, uint8_t *ink, int *light) {
    size_t n = (size_t)w * h;
    float *g = malloc(n * 4), *m = malloc(n * 4), *d = malloc(n * 4), *t = malloc(n * 4);
    uint8_t *b = malloc(n), *c = malloc(n); int32_t *id = malloc(n * 4);
    memset(ink, 0, n);
    if (!g || !m || !d || !t || !b || !c || !id || w < 8 || h < 8) goto out;
    for (size_t i = 0; i < n; i++) g[i] = gray[i];
    int R = MAX(12, MIN(w, h) / 5);
    mean(g, NULL, w, h, R, m);
    for (size_t i = 0; i < n; i++) d[i] = g[i] - m[i];
    float lo, hi, cut = otsu(d, (int)n, &lo, &hi);
    // 字是少的那一边
    size_t up = 0; for (size_t i = 0; i < n; i++) up += d[i] > cut;
    int bright = *light >= 0 ? *light : up * 2 < n;
    // 再来一遍，这回底色只从没有字的地方量，粗笔画的里面不会被当成底
    for (size_t i = 0; i < n; i++) b[i] = bright ? d[i] > cut : d[i] < cut;
    morph(b, c, w, h, 1, 1);
    mean(g, c, w, h, R, m);
    float base = 0; size_t k = 0; for (size_t i = 0; i < n; i++) if (!c[i]) { base += g[i]; k++; } base = k ? base / k : 128;
    for (size_t i = 0; i < n; i++) d[i] = (isnan(m[i]) ? g[i] - base : g[i] - m[i]) * (bright ? 1 : -1);
    float sw = thick(b, w, h);
    blur(d, w, h, sw > 14 ? (int)(sw / 14) : 0, t);
    cut = otsu(d, (int)n, &lo, &hi);
    float half = MAX(6, (hi - lo) * 0.22f), mid = lo + (hi - lo) * (sw >= 9 ? 0.5f : 0.42f);  // 细的手写字笔锋淡，门槛低一点
    for (size_t i = 0; i < n; i++) { ink[i] = (uint8_t)clampf(127.5f + (d[i] - mid) / half * 127.5f, 0, 255); b[i] = ink[i] > 127; }
    // 石花、纸上的脏点：比笔画细得多的毛刺和小碎片都去掉
    sw = thick(b, w, h);
    int r = sw >= 9 ? (int)(sw * 0.16f + 0.3f) : 0;
    if (r > 0) { morph(b, c, w, h, r, 0); morph(c, b, w, h, r + 1, 1); for (size_t i = 0; i < n; i++) if (!b[i]) ink[i] = MIN(ink[i], 90); }
    for (size_t i = 0; i < n; i++) b[i] = ink[i] > 127;
    Blob *z = NULL; int q = blobs(b, w, h, id, &z);
    for (size_t i = 0; i < n; i++) if (id[i] && z[id[i] - 1].area < sw * sw * 1.0f) ink[i] = 0;
    free(z);
    (void)q; *light = bright;
    // 字边上留一圈淡的，离字远的灰点全抹掉
    for (size_t i = 0; i < n; i++) b[i] = ink[i] > 127;
    morph(b, c, w, h, 2, 1); for (size_t i = 0; i < n; i++) if (!c[i]) ink[i] = 0;
out:
    free(g); free(m); free(d); free(t); free(b); free(c); free(id);
}

// MARK: 切字

/// 把一条投影切成一段段：想切在空白宽的地方，又想让每段的墨长得像一个字那么大（s）。
/// 回来平均每刀砍到多少墨（和平均墨量比）
static float cuts(const float *p, int n, float s, int *at, int most, int *count) {
    *count = 0; if (n < 1) return 0;
    float *best = malloc(sizeof(float) * (n + 1)), *cost = malloc(sizeof(float) * (n + 1)); int *from = malloc(sizeof(int) * (n + 1)), *first = malloc(sizeof(int) * (n + 1)), *last = malloc(sizeof(int) * (n + 1));
    double avg = 0; float peak = 0; for (int i = 0; i < n; i++) { avg += p[i]; peak = MAX(peak, p[i]); } avg = avg / n + 1e-6;
    if (!best || !cost || !from || !first || !last) { free(best); free(cost); free(from); free(first); free(last); return 9; }
    float dry = peak * 0.05f;
    // first：从这里往后第一处有墨的；last：到这里为止最后一处有墨的
    first[n] = n; for (int i = n - 1; i >= 0; i--) first[i] = p[i] > dry ? i : first[i + 1];
    last[0] = 0; for (int i = 1; i <= n; i++) last[i] = p[i - 1] > dry ? i : last[i - 1];
    for (int i = 0; i <= n; i++) {
        if (i == 0 || i == n) { cost[i] = 0; continue; }
        float gap = (float)(first[i] - last[i]);
        cost[i] = gap > 0 ? 0.30f - MIN(0.75f, gap / s * 1.6f) : 0.32f + (float)(p[i] / avg) * 1.1f;
    }
    int hi = MAX(4, (int)(s * 2.2f));
    best[0] = 0; from[0] = 0;
    for (int i = 1; i <= n; i++) {
        best[i] = 1e9f; from[i] = 0;
        for (int l = 1; l <= hi && l <= i; l++) {
            int j = i - l; if (best[j] > 1e8f) continue;
            float len = (float)(last[i] - first[j]) / s, c;
            if (len <= 0) c = 0.9f; else if (len > 1.12f) c = (len - 1.12f) * (len - 1.12f) * 9 + (len - 1.12f) * 0.8f; else if (len < 0.8f) c = len < 0.28f ? 0.34f : (0.8f - len) * 0.55f; else c = 0;
            c += best[j] + cost[i];
            if (c < best[i]) { best[i] = c; from[i] = j; }
        }
    }
    int k = 0; for (int i = n; i > 0; i = from[i]) k++;
    int skip = MAX(0, k - most), j = k - skip; float ink = 0; int m = 0;
    for (int i = n; i > 0; i = from[i]) { if (skip > 0) { skip--; continue; } at[j--] = i; if (i < n) { ink += (float)(p[i] / avg); m++; } }
    at[0] = 0; *count = MIN(k, most);
    free(best); free(cost); free(from); free(first); free(last);
    return m ? ink / m : 0;
}

/// 行与行之间明明白白空着的，照空的地方分。分得开回来行数，分不开回来 0；wide 是一行多宽
static int gaps(const float *p, int n, int *at, int most, float *wide, float *clear) {
    float peak = 0; for (int i = 0; i < n; i++) peak = MAX(peak, p[i]);
    float dry = peak * 0.05f; int *s = malloc(sizeof(int) * (n + 2)), *e = malloc(sizeof(int) * (n + 2)), k = 0; *clear = 0; *wide = (float)n;
    if (!s || !e) { free(s); free(e); return 0; }
    for (int i = 0; i < n;) { while (i < n && p[i] <= dry) i++; if (i >= n) break; int a = i; while (i < n && p[i] > dry) i++; s[k] = a; e[k++] = i; }
    // 隔得太近的是一个字的左右两半，并起来
    for (int turn = 0; turn < 4 && k > 1; turn++) {
        int big = 0; for (int i = 0; i < k; i++) big = MAX(big, e[i] - s[i]);
        int m = 0; for (int i = 1; i < k; i++) { int g = s[i] - e[m], u = e[i] - s[m]; if (g < big * 0.16f && u < big * 1.35f) e[m] = e[i]; else { m++; s[m] = s[i]; e[m] = e[i]; } }
        if (m + 1 == k) break; k = m + 1;
    }
    float blank = 0; int big = 0; for (int i = 0; i < k; i++) { big = MAX(big, e[i] - s[i]); if (i) blank += s[i] - e[i - 1]; }
    int m = 0; double sum = 0; for (int i = 0; i < k; i++) if (e[i] - s[i] > big * 0.45f) { sum += e[i] - s[i]; m++; }
    *wide = m ? (float)(sum / m) : (float)n; *clear = blank / n;
    // 行距窄得和字里的空差不多的（碑帖），不能算空得清楚
    int least = n; for (int i = 1; i < k; i++) least = MIN(least, s[i] - e[i - 1]);
    if (k > 1 && least < *wide * 0.12f) *clear = 0;
    int c = MIN(k, most); at[0] = 0; for (int i = 1; i < c; i++) at[i] = (s[i] + e[i - 1]) / 2; at[c] = n;
    free(s); free(e); return c;
}

/// 格子排得匀的（碑帖）：每一刀想落在墨少的地方，格子又要差不多大
static float even(const float *p, int n, float s, int *at, int most, int *count) {
    int lo = MAX(2, (int)(s * 0.55f)), hi = MAX(lo + 1, (int)(s * 1.6f));
    float *best = malloc(sizeof(float) * (n + 1)); int *from = malloc(sizeof(int) * (n + 1));
    double avg = 0; for (int i = 0; i < n; i++) avg += p[i]; avg = avg / MAX(1, n) + 1e-6;
    *count = 0;
    if (!best || !from) { free(best); free(from); return 9; }
    best[0] = 0; from[0] = 0;
    for (int i = 1; i <= n; i++) {
        best[i] = 1e9f; from[i] = -1;
        for (int l = lo; l <= hi && l <= i; l++) {
            if (best[i - l] > 1e8f) continue;
            float off = (l - s) / s, c = best[i - l] + (i < n ? (float)(p[i] / avg) : 0) + off * off * 1.4f;
            if (c < best[i]) { best[i] = c; from[i] = i - l; }
        }
    }
    if (best[n] > 1e8f) { at[0] = 0; at[1] = n; *count = 1; free(best); free(from); return n < lo ? 0 : 9; }
    int k = 0; for (int i = n; i > 0; i = from[i]) k++;
    if (k > most) { free(best); free(from); return 9; }
    int j = k; float cost = 0;
    for (int i = n; i > 0; i = from[i]) { at[j--] = i; if (i < n) cost += (float)(p[i] / avg); }
    at[0] = 0; *count = k;
    free(best); free(from);
    return k > 1 ? cost / (k - 1) : 0;
}

static void project(const uint8_t *ink, int w, int x0, int y0, int x1, int y1, int horiz, float *p) {
    int n = horiz ? x1 - x0 : y1 - y0;
    for (int i = 0; i < n; i++) {
        double s = 0;
        if (horiz) for (int y = y0; y < y1; y++) s += ink[y * w + x0 + i]; else for (int x = x0; x < x1; x++) s += ink[(y0 + i) * w + x];
        p[i] = (float)s;
    }
    // 抹平一点，不会为了一丝空隙切错地方
    float a = p[0]; for (int i = 0; i < n; i++) { float c = p[i], b = i + 1 < n ? p[i + 1] : c; p[i] = (a + c * 2 + b) / 4; a = c; }
}

/// 先切成 lines 行（竖排是列），每行再切成字
typedef struct { int x0, y0, x1, y1, line, order; } Cell;
static float grid(const uint8_t *ink, int w, int X0, int Y0, int X1, int Y1, int upright, int lines, Cell *out, int most, int *count) {
    int L = upright ? X1 - X0 : Y1 - Y0, A = upright ? Y1 - Y0 : X1 - X0;
    float *p = malloc(sizeof(float) * (MAX(L, A) + 2)), pitch = (float)L / MAX(1, lines), cost = 0; int *la = malloc(sizeof(int) * (MAX(L, A) + 2)), *ca = malloc(sizeof(int) * (MAX(L, A) + 2)), ln = 0, n = 0; double weight = 0;
    *count = 0;
    if (!p || !la || !ca) { free(p); free(la); free(ca); return 9; }
    project(ink, w, X0, Y0, X1, Y1, upright, p);
    if (lines > 0) {
        float c0 = even(p, L, pitch, la, lines * 2 + 2, &ln);
        if (ln > 1) { cost += c0 * (ln - 1) * 2; weight += (ln - 1) * 2; }
    } else { float clear; ln = gaps(p, L, la, L, &pitch, &clear); }
    for (int i = 0; i < ln; i++) {
        int a = (upright ? X0 : Y0) + la[i], b = (upright ? X0 : Y0) + la[i + 1], cn = 0;
        // 这一行的墨从哪里到哪里
        if (upright) project(ink, w, a, Y0, b, Y1, 0, p); else project(ink, w, X0, a, X1, b, 1, p);
        int s = 0, e = A; float peak = 0; for (int k = 0; k < A; k++) peak = MAX(peak, p[k]);
        while (s < e && p[s] < peak * 0.03f) s++;
        while (e > s && p[e - 1] < peak * 0.03f) e--;
        if (e - s < pitch * 0.2f) continue;
        // 空一大段（段落、落款）的，先分开
        int from = s;
        while (from < e) {
            int to = from, gap = 0;
            for (int k = from; k < e; k++) { if (p[k] < peak * 0.02f) { if (++gap > pitch * 1.6f) break; } else { gap = 0; to = k + 1; } }
            float c = lines > 0 ? even(p + from, to - from, MIN(pitch * 0.98f, (float)(to - from)), ca, A, &cn) : cuts(p + from, to - from, pitch * 1.15f, ca, A, &cn);
            if (cn > 1) { cost += c * (cn - 1); weight += cn - 1; }
            for (int k = 0; k < cn && n < most; k++) {
                int u = (upright ? Y0 : X0) + from + ca[k], v = (upright ? Y0 : X0) + from + ca[k + 1];
                out[n++] = upright ? (Cell){a, u, b, v, i, k} : (Cell){u, a, v, b, i, k};
            }
            from = to; while (from < e && p[from] < peak * 0.02f) from++;
            if (to >= e) break;
        }
    }
    free(p); free(la); free(ca); *count = n;
    return weight > 0 ? cost / (float)weight : 0.2f;
}

int lift_cells(const uint8_t *ink, int w, int h, int along, uint16_t *label, int32_t *box, int32_t *cell, int most, int *found) {
    memset(label, 0, sizeof(uint16_t) * (size_t)w * h);
    int X0 = w, Y0 = h, X1 = 0, Y1 = 0;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (ink[y * w + x] > 127) { X0 = MIN(X0, x); X1 = MAX(X1, x + 1); Y0 = MIN(Y0, y); Y1 = MAX(Y1, y + 1); }
    if (X1 - X0 < 6 || Y1 - Y0 < 6) return 0;
    Cell *a = malloc(sizeof(Cell) * most), *b = malloc(sizeof(Cell) * most); int n = 0, up = along == 1; float bestCost = 9;
    if (!a || !b) { free(a); free(b); return 0; }
    // 先看哪个方向上行与行之间空得清楚：手写的、印的多半这样
    float *pr = malloc(sizeof(float) * (MAX(w, h) + 2)), wide[2], clear[2] = {0, 0}; int *cut = malloc(sizeof(int) * (MAX(w, h) + 2)), many[2] = {0, 0};
    if (pr && cut) for (int d = 0; d < 2; d++) { project(ink, w, X0, Y0, X1, Y1, d == 0, pr); many[d] = gaps(pr, d == 0 ? X1 - X0 : Y1 - Y0, cut, MAX(w, h), &wide[d], &clear[d]); }
    free(pr); free(cut);
    int sure = -1;
    // 一行一列都空得清楚的是一格格的，竖着读；只有一行的招牌横着读
    if (along == 1) sure = clear[0] > 0.08f || X1 - X0 < (Y1 - Y0) / 2 ? 0 : -1; else if (along > 1) sure = clear[1] > 0.08f || Y1 - Y0 < (X1 - X0) / 2 ? 1 : -1;
    else if (Y1 - Y0 < (X1 - X0) * 0.55f && many[1] <= 1) sure = 1; else if (X1 - X0 < (Y1 - Y0) * 0.55f && many[0] <= 1) sure = 0;
    else if (clear[0] > 0.10f && many[0] > 1 && clear[0] >= clear[1] * 0.8f) sure = 0; else if (clear[1] > 0.10f && many[1] > 1) sure = 1;
    if (sure >= 0) { up = sure == 0; grid(ink, w, X0, Y0, X1, Y1, up, 0, a, most, &n); }
    // 从格子最小的试起，头一个切得干净的就是：格子再大也切得干净，只是几个字并成了一个
    else for (int dir = 0; dir < 2; dir++) {
        int upright = dir == 0;
        if (along == 1 && !upright || along > 1 && upright) continue;
        int L = upright ? X1 - X0 : Y1 - Y0, top = MAX(1, MIN(40, L / 10)); float v[41], least = 9;
        for (int k = 1; k <= top; k++) { int c = 0; v[k] = grid(ink, w, X0, Y0, X1, Y1, upright, k, b, most, &c); if (c < 1) v[k] = 9; if (k > 1 || L < 2.2f * (upright ? Y1 - Y0 : X1 - X0)) least = MIN(least, v[k]); }
        // 最干净的里头挑格子最小的：格子再小就把一个字切成左右两半了，刀口上会多出墨来
        int use = 1; for (int k = top; k >= 1; k--) if (v[k] <= least + 0.09f) { use = k; break; }
        if (n && v[use] >= bestCost - 0.04f) continue;
        int c = 0; bestCost = grid(ink, w, X0, Y0, X1, Y1, upright, use, b, most, &c); memcpy(a, b, sizeof(Cell) * c); n = c; up = upright;
    }
    // 排好先后：竖排从右往左，横排从上往下
    for (int i = 1; i < n; i++) for (int j = i; j > 0; j--) {
        Cell p = a[j - 1], q = a[j]; int swap;
        if (up) swap = p.line < q.line || (p.line == q.line && p.y0 > q.y0); else swap = p.line > q.line || (p.line == q.line && (along == 3 ? p.x0 < q.x0 : p.x0 > q.x0));
        if (!swap) break; a[j - 1] = q; a[j] = p;
    }
    // 每一片墨归它重心所在的那个字；几个字粘成一片的，照格子切开
    uint8_t *m = malloc((size_t)w * h); int32_t *id = malloc(sizeof(int32_t) * (size_t)w * h); Blob *z = NULL;
    if (!m || !id) { free(m); free(id); free(a); free(b); return 0; }
    for (int i = 0; i < w * h; i++) m[i] = ink[i] > 40;
    int q = blobs(m, w, h, id, &z), *own = malloc(sizeof(int) * (q + 1));
    for (int i = 0; i < q; i++) {
        own[i] = -1; int cx = (int)(z[i].sx / z[i].area), cy = (int)(z[i].sy / z[i].area), at = -1;
        for (int k = 0; k < n; k++) if (cx >= a[k].x0 && cx < a[k].x1 && cy >= a[k].y0 && cy < a[k].y1) { at = k; break; }
        if (at < 0) continue;
        int W = a[at].x1 - a[at].x0, H = a[at].y1 - a[at].y0;
        // 伸出去一点是笔画长，伸出去太多是粘住了
        int over = MAX(MAX(a[at].x0 - z[i].x0, z[i].x1 + 1 - a[at].x1) * 100 / MAX(1, W), MAX(a[at].y0 - z[i].y0, z[i].y1 + 1 - a[at].y1) * 100 / MAX(1, H));
        own[i] = over <= 34 ? at : -2;
    }
    // 碑上的石花常落在字与字之间：比一个点还小、贴着格子边、又离这个字别的笔画远的碎块不要。三样占全才算，真的点画不误删
    int *dark = calloc(q + 1, sizeof(int)); for (int i = 0; i < w * h; i++) { m[i] = ink[i] > 127; if (dark && m[i] && id[i]) dark[id[i] - 1]++; }
    float sw = thick(m, w, h); int far = MAX(1, (int)(sw * 0.85f + 0.5f));
    for (int i = 0; dark && i < q; i++) if (own[i] >= 0 && dark[i] < sw * sw * 1.7f) {
        Cell c = a[own[i]]; int near = 0;
        if (MIN(MIN(z[i].x0 - c.x0, c.x1 - 1 - z[i].x1), MIN(z[i].y0 - c.y0, c.y1 - 1 - z[i].y1)) >= sw * 0.5f) continue;
        for (int y = z[i].y0; y <= z[i].y1 && !near; y++) for (int x = z[i].x0; x <= z[i].x1 && !near; x++) if (id[y * w + x] == i + 1 && m[y * w + x])
            for (int v = MAX(0, y - far); v <= MIN(h - 1, y + far) && !near; v++) for (int u = MAX(0, x - far); u <= MIN(w - 1, x + far); u++) {
                int o = id[v * w + u]; if (!o || o == i + 1 || !m[v * w + u] || (u - x) * (u - x) + (v - y) * (v - y) > far * far) continue;
                if (own[o - 1] == own[i] || (own[o - 1] == -2 && u >= c.x0 && u < c.x1 && v >= c.y0 && v < c.y1)) { near = 1; break; }
            }
        if (!near) own[i] = -1;
    }
    free(dark);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int i = id[y * w + x]; if (!i) continue;
        int k = own[i - 1];
        if (k == -2) { k = -1; for (int c = 0; c < n; c++) if (x >= a[c].x0 && x < a[c].x1 && y >= a[c].y0 && y < a[c].y1) { k = c; break; } }
        if (k >= 0) label[y * w + x] = (uint16_t)(k + 1);
    }
    free(own); free(z); free(id); free(m);
    int *map = calloc(n + 1, sizeof(int)), kept = 0;
    for (int k = 0; k < n; k++) {
        int x0 = w, y0 = h, x1 = 0, y1 = 0, area = 0;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (label[y * w + x] == k + 1 && ink[y * w + x] > 127) { x0 = MIN(x0, x); x1 = MAX(x1, x + 1); y0 = MIN(y0, y); y1 = MAX(y1, y + 1); area++; }
        int W = a[k].x1 - a[k].x0, H = a[k].y1 - a[k].y0;
        if (area < W * H / 300 || area < 12) continue;                              // 空格子
        box[kept * 4] = x0; box[kept * 4 + 1] = y0; box[kept * 4 + 2] = x1 - x0; box[kept * 4 + 3] = y1 - y0;
        cell[kept * 4] = a[k].x0; cell[kept * 4 + 1] = a[k].y0; cell[kept * 4 + 2] = W; cell[kept * 4 + 3] = H;
        map[k + 1] = ++kept;
    }
    for (int i = 0; i < w * h; i++) label[i] = (uint16_t)map[label[i]];
    free(map); free(a); free(b);
    if (found) *found = up ? 1 : along == 3 ? 3 : 2;
    return kept;
}

// MARK: 长相

static int byFloat(const void *a, const void *b) { float x = *(const float *)a, y = *(const float *)b; return (x > y) - (x < y); }

void lift_look(const uint8_t *ink, const uint16_t *label, int w, int h, const int32_t *cell, int count, float *stroke, float *face, float *tilt) {
    *stroke = 0; *face = 0; *tilt = 0;
    if (count < 1) return;
    uint8_t *b = malloc((size_t)w * h); float *s = malloc(sizeof(float) * count); if (!b || !s) { free(b); free(s); return; }
    for (int i = 0; i < w * h; i++) b[i] = ink[i] > 127 && label[i];
    for (int i = 0; i < count; i++) s[i] = (float)MAX(cell[i * 4 + 2], cell[i * 4 + 3]);
    qsort(s, count, 4, byFloat);
    float size = s[count / 2];
    *stroke = thick(b, w, h) / size * 100;
    int32_t *x0 = malloc(16 * (count + 1)); if (!x0) { free(b); free(s); return; }
    for (int i = 0; i <= count; i++) { x0[i * 4] = w; x0[i * 4 + 1] = h; x0[i * 4 + 2] = 0; x0[i * 4 + 3] = 0; }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (b[y * w + x]) { int32_t *q = x0 + label[y * w + x] * 4; q[0] = MIN(q[0], x); q[1] = MIN(q[1], y); q[2] = MAX(q[2], x + 1); q[3] = MAX(q[3], y + 1); }
    for (int i = 0; i < count; i++) { int32_t *q = x0 + (i + 1) * 4; s[i] = (float)MAX(q[2] - q[0], q[3] - q[1]); }
    qsort(s, count, 4, byFloat); *face = s[count / 2] / size * 100;
    // 横画的边往哪边斜：只看差不多横着的边
    double sum = 0, wt = 0;
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {
        float gx = (float)ink[y * w + x + 1] - ink[y * w + x - 1], gy = (float)ink[(y + 1) * w + x] - ink[(y - 1) * w + x], m = gx * gx + gy * gy;
        if (m < 2500 || !label[y * w + x]) continue;
        float t = atan2f(gx, fabsf(gy)) * (gy > 0 ? 1.f : -1.f) * 57.2958f; if (fabsf(t) > 26) continue;
        sum += t * m; wt += m;
    }
    *tilt = wt > 0 ? (float)(sum / wt) : 0;
    free(x0); free(b); free(s);
}

// MARK: 描轮廓

typedef struct { float x, y; } P2;
static float away(P2 p, P2 a, P2 b) { float dx = b.x - a.x, dy = b.y - a.y, l = hypotf(dx, dy); return l < 1e-5f ? hypotf(p.x - a.x, p.y - a.y) : fabsf((p.x - a.x) * dy - (p.y - a.y) * dx) / l; }
static void thin(const P2 *p, int a, int b, float tol, uint8_t *keep) {
    if (b - a < 2) return;
    float far = 0; int at = a; for (int i = a + 1; i < b; i++) { float d = away(p[i], p[a], p[b]); if (d > far) { far = d; at = i; } }
    if (far > tol) { keep[at] = 1; thin(p, a, at, tol, keep); thin(p, at, b, tol, keep); }
}

int lift_trace(const uint8_t *ink, const uint16_t *label, int w, int h, const int32_t *cell, int which, float size, LiftPoint *pts, int maxPts, uint16_t *ends, int maxEnds, int *count) {
    *count = 0;
    int x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (label[y * w + x] == which && ink[y * w + x] > 40) { x0 = MIN(x0, x); x1 = MAX(x1, x); y0 = MIN(y0, y); y1 = MAX(y1, y); }
    if (x1 < x0) return 0;
    int W = x1 - x0 + 5, H = y1 - y0 + 5;
    float *f = calloc((size_t)W * H, 4), *t = malloc((size_t)W * H * 4); uint8_t *seen = calloc((size_t)W * H * 4, 1);
    P2 *path = malloc(sizeof(P2) * ((size_t)W * H * 2 + 8)); uint8_t *keep = malloc((size_t)W * H * 2 + 8); int rings = 0, np = 0;
    if (!f || !t || !seen || !path || !keep) goto out;
#define F(X, Y) f[(Y) * W + (X)]
    for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) { int l = label[y * w + x]; if (l == which) F(x - x0 + 2, y - y0 + 2) = ink[y * w + x]; }
    {
        float px = size > 0 ? size : (float)MAX(cell[2], cell[3]), scale = 940.f / px;
        // 照片越小边越毛，先抹一下；大照片抹得多一点也不丢细节
        for (int i = 0; i < W * H; i++) t[i] = f[i];
        for (int y = 1; y < H - 1; y++) for (int x = 1; x < W - 1; x++) t[y * W + x] = (F(x, y) * 4 + (F(x - 1, y) + F(x + 1, y) + F(x, y - 1) + F(x, y + 1)) * 2 + F(x - 1, y - 1) + F(x + 1, y - 1) + F(x - 1, y + 1) + F(x + 1, y + 1)) / 16;
        memcpy(f, t, (size_t)W * H * 4);
        // 字心：墨的中心和格子的中心各让一步
        float cx = ((x0 + x1 + 1) / 2.f) * 0.65f + (cell[0] + cell[2] / 2.f) * 0.35f - x0 + 2, cy = ((y0 + y1 + 1) / 2.f) * 0.65f + (cell[1] + cell[3] / 2.f) * 0.35f - y0 + 2;
        const float T = 127.5f;
        // 沿着墨的边走，墨总在右手边
        for (int sy = 0; sy < H - 1; sy++) for (int sx = 0; sx < W - 1; sx++) {
            // 从一条上边开始：左边没墨右边有墨
            if (!(F(sx, sy) <= T && F(sx + 1, sy) > T) || seen[(sy * W + sx) * 4]) continue;
            int x = sx, y = sy, side = 0, n = 0;                       // side：从哪条边进这个小方格：0 上 1 右 2 下 3 左
            // 方格 (x,y) 的四角：a 左上 b 右上 c 右下 d 左下
            int guard = W * H * 2;
            while (guard-- > 0) {
                if (x < 0 || y < 0 || x >= W - 1 || y >= H - 1) break;
                float a = F(x, y), b = F(x + 1, y), c = F(x + 1, y + 1), d = F(x, y + 1);
                if (side == 0) { if (seen[(y * W + x) * 4]) break; seen[(y * W + x) * 4] = 1; }
                P2 p = side == 0 ? (P2){x + (T - a) / (b - a), y} : side == 1 ? (P2){x + 1, y + (T - b) / (c - b)} : side == 2 ? (P2){x + (T - d) / (c - d), y + 1} : (P2){x, y + (T - a) / (d - a)};
                path[n++] = p;
                int A = a > T, B = b > T, C = c > T, D = d > T, out;
                // 进来的边上，一头有墨一头没有。沿着边找下一条也是这样的边；两条对角都有墨时，看中间
                int mid = (a + b + c + d) / 4 > T;
                if (side == 0) { if (A == B) break; if (B) out = !C ? 1 : !D ? 2 : 3; else out = !D ? 3 : !C ? 2 : 1; if (B && !C && D && mid) out = 3 - 0 * 0; if (A && !D && C && mid) out = 1; }
                else if (side == 1) { if (B == C) break; if (C) out = !D ? 2 : !A ? 3 : 0; else out = !A ? 0 : !D ? 3 : 2; if (C && !D && A && mid) out = 0; if (B && !A && D && mid) out = 2; }
                else if (side == 2) { if (C == D) break; if (D) out = !A ? 3 : !B ? 0 : 1; else out = !B ? 1 : !A ? 0 : 3; if (D && !A && B && mid) out = 1; if (C && !B && A && mid) out = 3; }
                else { if (D == A) break; if (A) out = !B ? 0 : !C ? 1 : 2; else out = !C ? 2 : !B ? 1 : 0; if (A && !B && C && mid) out = 2; if (D && !C && B && mid) out = 0; }
                if (out == 0) { y--; side = 2; } else if (out == 1) { x++; side = 3; } else if (out == 2) { y++; side = 0; } else { x--; side = 1; }
            }
            if (n < 8) continue;
            // 圈太小的是杂点
            double ar = 0; for (int i = 0; i < n; i++) { P2 p = path[i], q = path[(i + 1) % n]; ar += p.x * q.y - q.x * p.y; }
            if (fabs(ar) / 2 < px * px * 0.00035f) continue;
            // 化简：留下拐弯的地方
            memset(keep, 0, n); int far = 0; float fd = 0; for (int i = 0; i < n; i++) { float d = hypotf(path[i].x - path[0].x, path[i].y - path[0].y); if (d > fd) { fd = d; far = i; } }
            path[n] = path[0]; keep[0] = 1; keep[far] = 1; keep[n] = 1;
            float tol = MAX(0.28f, px * 0.0032f); thin(path, 0, far, tol, keep); thin(path, far, n, tol, keep);
            int m = 0; for (int i = 0; i < n; i++) if (keep[i]) path[m++] = path[i];
            if (m < 3 || rings >= maxEnds || np + m * 2 >= maxPts) continue;
            for (int i = 0; i < m; i++) {
                P2 p = path[i], u = path[(i + m - 1) % m], v = path[(i + 1) % m];
                float a1 = atan2f(p.y - u.y, p.x - u.x), a2 = atan2f(v.y - p.y, v.x - p.x), turn = fabsf(atan2f(sinf(a2 - a1), cosf(a2 - a1)));
                float l1 = hypotf(p.x - u.x, p.y - u.y), l2 = hypotf(v.x - p.x, v.y - p.y);
                int corner = turn > 0.95f && MIN(l1, l2) > px * 0.018f;
                // 缓的地方当控制点，两个控制点中间自然连成弧；尖的地方留住尖
#define PUT(X, Y, ON) pts[np++] = (LiftPoint){(int16_t)lroundf(500 + ((X) - cx) * scale), (int16_t)lroundf(360 - ((Y) - cy) * scale), ON}
                PUT(p.x, p.y, corner);
                // 长的直边：两头各钉一个点，直的还是直的
                P2 nx = path[(i + 1) % m]; float L = hypotf(nx.x - p.x, nx.y - p.y);
                if (L > px * 0.10f && np + 4 < maxPts) { float k = px * 0.02f / L; PUT(p.x + (nx.x - p.x) * k, p.y + (nx.y - p.y) * k, 1); PUT(nx.x - (nx.x - p.x) * k, nx.y - (nx.y - p.y) * k, 1); }
            }
            ends[rings++] = (uint16_t)(np - 1);
        }
    }
#undef F
out:
    free(f); free(t); free(seen); free(path); free(keep);
    *count = np;
    return rings;
}

// MARK: 写成字体文件

typedef struct { uint8_t *p; size_t n, cap; } Buf;
static void room(Buf *b, size_t k) { if (b->n + k > b->cap) { size_t c = MAX(b->cap * 2, b->n + k + 1024); uint8_t *q = realloc(b->p, c); if (!q) return; b->p = q; b->cap = c; } }
static void u8(Buf *b, int v) { room(b, 1); b->p[b->n++] = (uint8_t)v; }
static void u16(Buf *b, int v) { u8(b, v >> 8); u8(b, v); }
static void u32(Buf *b, uint32_t v) { u16(b, (int)(v >> 16)); u16(b, (int)(v & 0xFFFF)); }
static void pad4(Buf *b) { while (b->n & 3) u8(b, 0); }

int lift_font(const char *family, const LiftGlyph *g, int n, const LiftPoint *pts, const uint16_t *ends, uint8_t **out) {
    enum { CMAP, GLYF, HEAD, HHEA, HMTX, LOCA, MAXP, NAME, OS2, POST, TABLES };
    static const char *tags[TABLES] = {"cmap", "glyf", "head", "hhea", "hmtx", "loca", "maxp", "name", "OS/2", "post"};
    static const int order[TABLES] = {OS2, CMAP, GLYF, HEAD, HHEA, HMTX, LOCA, MAXP, NAME, POST};
    Buf t[TABLES]; memset(t, 0, sizeof t);
    int gx0 = 0, gy0 = -140, gx1 = 1000, gy1 = 860, mp = 4, mc = 1;
    // 0 号是空格子，1 号是空格
    u32(&t[LOCA], 0);
    static const int16_t nb[] = {0, 0, 1000, 0, 0, 860, 0, -860};
    { Buf *b = &t[GLYF]; u16(b, 1); u16(b, 100); u16(b, 0); u16(b, 900); u16(b, 760); u16(b, 3); u16(b, 0); for (int i = 0; i < 4; i++) u8(b, 1); u16(b, 100); u16(b, 0); u16(b, 800); u16(b, 0); u16(b, 0); u16(b, 760); u16(b, 0); u16(b, -760 & 0xFFFF); (void)nb; pad4(b); }
    u16(&t[HMTX], 1000); u16(&t[HMTX], 100);
    u32(&t[LOCA], (uint32_t)t[GLYF].n);
    u16(&t[HMTX], 320); u16(&t[HMTX], 0); u32(&t[LOCA], (uint32_t)t[GLYF].n);
    for (int i = 0; i < n; i++) {
        const LiftPoint *p = pts + g[i].firstPoint; const uint16_t *e = ends + g[i].firstEnd; Buf *b = &t[GLYF];
        int x0 = 32767, y0 = 32767, x1 = -32768, y1 = -32768;
        for (int k = 0; k < g[i].points; k++) { x0 = MIN(x0, p[k].x); x1 = MAX(x1, p[k].x); y0 = MIN(y0, p[k].y); y1 = MAX(y1, p[k].y); }
        if (g[i].points > 0) {
            gx0 = MIN(gx0, x0); gx1 = MAX(gx1, x1); gy0 = MIN(gy0, y0); gy1 = MAX(gy1, y1); mp = MAX(mp, g[i].points); mc = MAX(mc, g[i].ends);
            u16(b, g[i].ends); u16(b, x0); u16(b, y0); u16(b, x1); u16(b, y1);
            for (int k = 0; k < g[i].ends; k++) u16(b, e[k]);
            u16(b, 0);
            for (int k = 0; k < g[i].points; k++) u8(b, p[k].on ? 1 : 0);
            int px = 0, py = 0; for (int k = 0; k < g[i].points; k++) { u16(b, p[k].x - px); px = p[k].x; } for (int k = 0; k < g[i].points; k++) { u16(b, p[k].y - py); py = p[k].y; }
            pad4(b);
        } else x0 = 0;
        u16(&t[HMTX], 1000); u16(&t[HMTX], x0); u32(&t[LOCA], (uint32_t)t[GLYF].n);
    }
    int total = n + 2;
    { Buf *b = &t[HEAD]; u32(b, 0x00010000); u32(b, 0x00010000); u32(b, 0); u32(b, 0x5F0F3CF5); u16(b, 0x000B); u16(b, 1000); for (int i = 0; i < 4; i++) u32(b, 0); u16(b, gx0); u16(b, gy0); u16(b, gx1); u16(b, gy1); u16(b, 0); u16(b, 8); u16(b, 2); u16(b, 1); u16(b, 0); }
    { Buf *b = &t[HHEA]; u32(b, 0x00010000); u16(b, 880); u16(b, -160); u16(b, 0); u16(b, 1000); u16(b, 0); u16(b, 0); u16(b, gx1); u16(b, 1); u16(b, 0); for (int i = 0; i < 5; i++) u16(b, 0); u16(b, 0); u16(b, total); }
    { Buf *b = &t[MAXP]; u32(b, 0x00010000); u16(b, total); u16(b, mp); u16(b, mc); u16(b, 0); u16(b, 0); u16(b, 2); for (int i = 0; i < 8; i++) u16(b, 0); }
    { Buf *b = &t[POST]; u32(b, 0x00030000); u32(b, 0); u16(b, -100); u16(b, 50); for (int i = 0; i < 5; i++) u32(b, 0); }
    { Buf *b = &t[OS2]; u16(b, 4); u16(b, 1000); u16(b, 400); u16(b, 5); u16(b, 0); for (int i = 0; i < 11; i++) u16(b, 0); for (int i = 0; i < 10; i++) u8(b, 0); u32(b, 0); u32(b, 0x08000000); u32(b, 0); u32(b, 0); u8(b, 'W'); u8(b, 'O'); u8(b, 'R'); u8(b, 'D'); u16(b, 0x0040); u16(b, 0x20); u16(b, 0xFFFF); u16(b, 880); u16(b, -160); u16(b, 0); u16(b, 880); u16(b, 160); u32(b, 0x00040000); u32(b, 0); u16(b, 500); u16(b, 700); u16(b, 0); u16(b, 0x20); u16(b, 1); }
    {   // 名字：1 家族 2 样式 4 全名 6 PostScript 名
        Buf *b = &t[NAME]; int L = (int)strlen(family); static const int ids[] = {1, 2, 4, 6}; const char *text[] = {family, "Regular", family, family};
        u16(b, 0); u16(b, 4); u16(b, 6 + 12 * 4); int at = 0;
        for (int i = 0; i < 4; i++) { int l = i == 1 ? 7 : L; u16(b, 3); u16(b, 1); u16(b, 0x409); u16(b, ids[i]); u16(b, l * 2); u16(b, at); at += l * 2; }
        for (int i = 0; i < 4; i++) for (const char *c = text[i]; *c; c++) u16(b, (uint8_t)*c);
    }
    {   // 码位 → 第几个。常用的一张老表，加一张什么都装得下的新表
        Buf *b = &t[CMAP], four = {0}, twelve = {0};
        int seg = 0; for (int i = 0; i < n; i++) seg += g[i].code < 0xFFFF;
        int segs = seg + 2, two = 1, lg = 0; while (two * 2 <= segs) { two *= 2; lg++; }
        u16(&four, 4); u16(&four, 16 + segs * 8); u16(&four, 0); u16(&four, segs * 2); u16(&four, two * 2); u16(&four, lg); u16(&four, (segs - two) * 2);
        u16(&four, 0x20); for (int i = 0; i < seg; i++) u16(&four, (int)g[i].code); u16(&four, 0xFFFF); u16(&four, 0);
        u16(&four, 0x20); for (int i = 0; i < seg; i++) u16(&four, (int)g[i].code); u16(&four, 0xFFFF);
        u16(&four, 1 - 0x20); for (int i = 0; i < seg; i++) u16(&four, i + 2 - (int)g[i].code); u16(&four, 1);
        for (int i = 0; i < segs; i++) u16(&four, 0);
        u16(&twelve, 12); u16(&twelve, 0); u32(&twelve, 16 + 12 * (uint32_t)(n + 1)); u32(&twelve, 0); u32(&twelve, (uint32_t)n + 1);
        u32(&twelve, 0x20); u32(&twelve, 0x20); u32(&twelve, 1); for (int i = 0; i < n; i++) { u32(&twelve, g[i].code); u32(&twelve, g[i].code); u32(&twelve, (uint32_t)i + 2); }
        u16(b, 0); u16(b, 2); u16(b, 3); u16(b, 1); u32(b, 20); u16(b, 3); u16(b, 10); u32(b, 20 + (uint32_t)four.n);
        for (size_t i = 0; i < four.n; i++) u8(b, four.p[i]); for (size_t i = 0; i < twelve.n; i++) u8(b, twelve.p[i]);
        free(four.p); free(twelve.p);
    }
    Buf f = {0}; u32(&f, 0x00010000); u16(&f, TABLES); u16(&f, 128); u16(&f, 3); u16(&f, TABLES * 16 - 128);
    uint32_t at = 12 + TABLES * 16; size_t headAt = 0;
    for (int k = 0; k < TABLES; k++) {
        int i = order[k]; size_t len = t[i].n; pad4(&t[i]); uint32_t sum = 0;
        for (size_t j = 0; j < t[i].n; j += 4) sum += (uint32_t)t[i].p[j] << 24 | (uint32_t)t[i].p[j + 1] << 16 | (uint32_t)t[i].p[j + 2] << 8 | t[i].p[j + 3];
        for (int c = 0; c < 4; c++) u8(&f, tags[i][c]);
        u32(&f, sum); u32(&f, at); u32(&f, (uint32_t)len); if (i == HEAD) headAt = at; at += (uint32_t)t[i].n;
    }
    for (int k = 0; k < TABLES; k++) { int i = order[k]; for (size_t j = 0; j < t[i].n; j++) u8(&f, t[i].p[j]); free(t[i].p); }
    uint32_t sum = 0; for (size_t j = 0; j + 3 < f.n; j += 4) sum += (uint32_t)f.p[j] << 24 | (uint32_t)f.p[j + 1] << 16 | (uint32_t)f.p[j + 2] << 8 | f.p[j + 3];
    sum = 0xB1B0AFBA - sum; for (int i = 0; i < 4; i++) f.p[headAt + 8 + i] = (uint8_t)(sum >> (24 - 8 * i));
    *out = f.p; return (int)f.n;
}

// MARK: 量一款字体

/// 一格一个字的样张（白字黑底）：字面多大（宽高的几何平均）、笔画多粗，都按像素；vary 是粗细变化，毛笔大，匀笔小
void lift_gauge(const uint8_t *ink, int w, int h, int cell, float *face, float *stroke, float *vary) {
    int cols = w / cell, rows = h / cell, n = 0; float *a = malloc(sizeof(float) * (cols * rows + 1)); uint8_t *b = malloc((size_t)w * h); float *d = malloc((size_t)w * h * 4), *r = malloc((size_t)w * h * 4);
    *face = 0; *stroke = 0; *vary = 0;
    if (!a || !b || !d || !r) { free(a); free(b); free(d); free(r); return; }
    for (int i = 0; i < w * h; i++) b[i] = ink[i] > 127;
    for (int q = 0; q < cols * rows; q++) {
        int X = q % cols * cell, Y = q / cols * cell, x0 = cell, y0 = cell, x1 = -1, y1 = -1;
        for (int y = 0; y < cell; y++) for (int x = 0; x < cell; x++) if (b[(Y + y) * w + X + x]) { x0 = MIN(x0, x); x1 = MAX(x1, x); y0 = MIN(y0, y); y1 = MAX(y1, y); }
        if (x1 >= x0) a[n++] = sqrtf((float)(x1 - x0 + 1) * (y1 - y0 + 1));
    }
    if (n) { qsort(a, n, 4, byFloat); *face = a[n / 2]; }
    // 到边的距离（两遍扫），山脊上的就是半个笔画
    const float D = 1.4142f; size_t k = 0;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        float v = b[y * w + x] ? 1e6f : 0;
        if (v > 0) { if (x) v = MIN(v, d[y * w + x - 1] + 1); else v = 1; if (y) { v = MIN(v, d[(y - 1) * w + x] + 1); if (x) v = MIN(v, d[(y - 1) * w + x - 1] + D); if (x < w - 1) v = MIN(v, d[(y - 1) * w + x + 1] + D); } else v = 1; }
        d[y * w + x] = v;
    }
    for (int y = h - 1; y >= 0; y--) for (int x = w - 1; x >= 0; x--) {
        float v = d[y * w + x]; if (v <= 0) continue;
        if (x < w - 1) v = MIN(v, d[y * w + x + 1] + 1); else v = MIN(v, 1);
        if (y < h - 1) { v = MIN(v, d[(y + 1) * w + x] + 1); if (x) v = MIN(v, d[(y + 1) * w + x - 1] + D); if (x < w - 1) v = MIN(v, d[(y + 1) * w + x + 1] + D); } else v = MIN(v, 1);
        d[y * w + x] = v;
    }
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {
        float v = d[y * w + x]; if (v < 1) continue;
        if (v >= d[y * w + x - 1] && v >= d[y * w + x + 1] && v >= d[(y - 1) * w + x] && v >= d[(y + 1) * w + x] && v >= d[(y - 1) * w + x - 1] && v >= d[(y + 1) * w + x + 1] && v >= d[(y - 1) * w + x + 1] && v >= d[(y + 1) * w + x - 1]) r[k++] = v;
    }
    if (k > 8) { qsort(r, k, 4, byFloat); float m = r[k / 2]; *stroke = 2 * m - 1; *vary = (r[k * 85 / 100] - r[k * 15 / 100]) / m; }
    free(a); free(b); free(d); free(r);
}

/// 把一个字（label 等于 which 的那些像素）缩进 S×S 的方框，上下左右居中，糊一下
enum { S_ = 48 };
static int fitted(const uint8_t *ink, const uint16_t *label, int w, int h, int which, float *out) {
    int x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (ink[y * w + x] > 127 && (!label || label[y * w + x] == which)) { x0 = MIN(x0, x); x1 = MAX(x1, x); y0 = MIN(y0, y); y1 = MAX(y1, y); }
    memset(out, 0, sizeof(float) * S_ * S_);
    if (x1 < x0) return 0;
    float W = x1 - x0 + 1, H = y1 - y0 + 1, k = MAX(W, H) / (S_ - 9.f), ox = (S_ - W / k) / 2, oy = (S_ - H / k) / 2; float t[S_ * S_];
    for (int v = 0; v < S_; v++) for (int u = 0; u < S_; u++) {
        int ax = (int)floorf(x0 + (u - ox) * k), bx = MAX(ax + 1, (int)ceilf(x0 + (u + 1 - ox) * k)), ay = (int)floorf(y0 + (v - oy) * k), by = MAX(ay + 1, (int)ceilf(y0 + (v + 1 - oy) * k)); float s = 0; int n = 0;
        for (int y = MAX(ay, y0); y < MIN(by, y1 + 1); y++) for (int x = MAX(ax, x0); x < MIN(bx, x1 + 1); x++) { if (!label || label[y * w + x] == which) s += ink[y * w + x]; }
        n = (bx - ax) * (by - ay); t[v * S_ + u] = s / MAX(1, n);
    }
    // 三遍 3 格的平均，约等于 1.4 格的高斯
    for (int r = 0; r < 3; r++) {
        for (int v = 0; v < S_; v++) for (int u = 0; u < S_; u++) out[v * S_ + u] = (t[v * S_ + MAX(0, u - 1)] + t[v * S_ + u] + t[v * S_ + MIN(S_ - 1, u + 1)]) / 3;
        for (int v = 0; v < S_; v++) for (int u = 0; u < S_; u++) t[v * S_ + u] = (out[MAX(0, v - 1) * S_ + u] + out[v * S_ + u] + out[MIN(S_ - 1, v + 1) * S_ + u]) / 3;
    }
    memcpy(out, t, sizeof(t)); return 1;
}

float lift_alike(const uint8_t *a, const uint16_t *label, int aw, int ah, int which, const uint8_t *b, int bw, int bh) {
    float p[S_ * S_], q[S_ * S_];
    if (!fitted(a, label, aw, ah, which, p) || !fitted(b, NULL, bw, bh, 0, q)) return 0;
    double mp = 0, mq = 0, pq = 0, pp = 0, qq = 0; int n = S_ * S_;
    for (int i = 0; i < n; i++) { mp += p[i]; mq += q[i]; } mp /= n; mq /= n;
    for (int i = 0; i < n; i++) { double u = p[i] - mp, v = q[i] - mq; pq += u * v; pp += u * u; qq += v * v; }
    return pp > 0 && qq > 0 ? (float)(pq / sqrt(pp * qq)) : 0;
}

/// 两格并成一格 / 一格切成两刀：只改 label，不动墨
void lift_merge(uint16_t *label, int n, int into, int gone) { for (int i = 0; i < n; i++) { if (label[i] == gone) label[i] = (uint16_t)into; else if (label[i] > gone) label[i]--; } }
void lift_split(uint16_t *label, int w, int h, int which, int across, int at) {
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { uint16_t *l = label + y * w + x; if (*l > which) (*l)++; else if (*l == which && (across ? x : y) >= at) *l = (uint16_t)(which + 1); }
}
