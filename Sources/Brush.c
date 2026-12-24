#include "Brush.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

// 毛笔的飞白是一根根毛留下的，顺着笔画走，起笔浓，收笔枯。字体文件里只有轮廓，没有这些，所以从轮廓里算回来：
// 先看每一处笔画朝哪边走，再沿着那个方向把细碎的墨点拉成丝，同时量出这一处离起笔有多远。
// 每个字只算一次，和字形一起存进字模，画的时候不多花力气。量过黄庭坚的真迹来定浓淡。

static float lerp(float a, float b, float t) { return a + (b - a) * t; }

/// 三遍滑动平均，约等于高斯
static void blur(float *a, float *tmp, int w, int h, float sigma) {
    int r = (int)(sqrtf(4 * sigma * sigma + 1) / 2 + .5f);
    if (r < 1) r = 1;
    for (int pass = 0; pass < 3; pass++) {
        float k = 1.f / (2 * r + 1);
        for (int y = 0; y < h; y++) {
            float *s = a + y * w, *d = tmp + y * w, sum = 0;
            for (int x = -r; x <= r; x++) sum += x >= 0 && x < w ? s[x] : 0;
            for (int x = 0; x < w; x++) { d[x] = sum * k; sum += (x + r + 1 < w ? s[x + r + 1] : 0) - (x - r >= 0 ? s[x - r] : 0); }
        }
        float *sum = (float *)calloc((size_t)w, sizeof(float));
        for (int y = -r; y <= r; y++) if (y >= 0 && y < h) for (int x = 0; x < w; x++) sum[x] += tmp[y * w + x];
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            a[y * w + x] = sum[x] * k;
            sum[x] += (y + r + 1 < h ? tmp[(y + r + 1) * w + x] : 0) - (y - r >= 0 ? tmp[(y - r) * w + x] : 0);
        }
        free(sum);
    }
}

/// 小的模糊，一遍三点
static void soft(float *a, float *tmp, int w, int h, float t) {
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        float c = a[y * w + x], l = x ? a[y * w + x - 1] : c, r = x + 1 < w ? a[y * w + x + 1] : c;
        tmp[y * w + x] = c + t * (l + r - 2 * c);
    }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        float c = tmp[y * w + x], u = y ? tmp[(y - 1) * w + x] : c, d = y + 1 < h ? tmp[(y + 1) * w + x] : c;
        a[y * w + x] = c + t * (u + d - 2 * c);
    }
}

static uint32_t next(uint32_t *s) { uint32_t x = *s; x ^= x << 13; x ^= x >> 17; x ^= x << 5; return *s = x; }

static void unit(float *a, int n) {
    double m = 0, v = 0;
    for (int i = 0; i < n; i++) m += a[i];
    m /= n;
    for (int i = 0; i < n; i++) v += (a[i] - m) * (a[i] - m);
    float k = v > 0 ? (float)(1 / sqrt(v / n)) : 1;
    for (int i = 0; i < n; i++) a[i] = (a[i] - (float)m) * k;
}

/// 换成名次，0 到 1：干到三成，就正好有三成露白
static void rank(float *v, int n) {
    enum { B = 2048 };
    float lo = 1e9f, hi = -1e9f;
    for (int i = 0; i < n; i++) { if (v[i] < lo) lo = v[i]; if (v[i] > hi) hi = v[i]; }
    int *c = (int *)calloc(B + 1, sizeof(int));
    float k = hi > lo ? (B - 1) / (hi - lo) : 0;
    for (int i = 0; i < n; i++) c[(int)((v[i] - lo) * k) + 1]++;
    for (int i = 1; i <= B; i++) c[i] += c[i - 1];
    for (int i = 0; i < n; i++) { int b = (int)((v[i] - lo) * k); v[i] = .5f * (c[b] + c[b + 1]) / n; }
    free(c);
}

void brush_hair(const uint8_t *cov, int n, uint32_t seed, uint8_t *out) {
    for (int i = 0; i < n * n; i++) { out[i * 2] = cov[i]; out[i * 2 + 1] = 255; }
    int f = n > 700 ? 2 : 1, x0 = n, x1 = -1, y0 = n, y1 = -1;
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) if (cov[y * n + x] > 60) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
    if (x1 < x0) return;
    // 只算有字的那一块，四边多留一点
    int pad = 6 * f, X0 = (x0 - pad) / f * f, Y0 = (y0 - pad) / f * f, w = (x1 + pad - X0) / f + 1, h = (y1 + pad - Y0) / f + 1, N = w * h;
    float *M = (float *)malloc(sizeof(float) * (size_t)N * 12);
    float *c = M, *dt = M + N, *a = M + 2 * N, *b = M + 3 * N, *xx = M + 4 * N, *yy = M + 5 * N, *xy = M + 6 * N, *dx = M + 7 * N, *dy = M + 8 * N, *no = M + 9 * N, *lo = M + 10 * N, *tmp = M + 11 * N;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int s = 0;
        for (int j = 0; j < f; j++) for (int i = 0; i < f; i++) { int px = X0 + x * f + i, py = Y0 + y * f + j; if (px >= 0 && px < n && py >= 0 && py < n) s += cov[py * n + px]; }
        c[y * w + x] = s / (255.f * f * f);
    }
    // 离边有多远，两遍扫过去；由此知道笔画多宽
    int count = 0;
    for (int i = 0; i < N; i++) { dt[i] = c[i] > .35f ? 1e4f : 0; count += c[i] > .35f; }
    if (count < 24) { free(M); return; }
    for (int y = 1; y < h; y++) for (int x = 1; x < w - 1; x++) {
        float *p = dt + y * w + x; float v = *p;
        v = fminf(v, fminf(fminf(p[-1] + 1, p[-w] + 1), fminf(p[-w - 1], p[-w + 1]) + 1.414f)); *p = v;
    }
    for (int y = h - 2; y >= 0; y--) for (int x = w - 2; x > 0; x--) {
        float *p = dt + y * w + x; float v = *p;
        v = fminf(v, fminf(fminf(p[1] + 1, p[w] + 1), fminf(p[w - 1], p[w + 1]) + 1.414f)); *p = v;
    }
    int hist[512] = {0}, at = 0, sum = 0;
    for (int i = 0; i < N; i++) if (dt[i] > 0) hist[(int)fminf(511, dt[i] * 4)]++;
    while (at < 511 && (sum += hist[at]) < count * .85f) at++;
    float wide = 2 * (at / 4.f) + 1.5f;

    // 笔画的走向：亮度变化最小的那个方向
    memcpy(a, c, sizeof(float) * (size_t)N);
    if (wide * .10f > .9f) blur(a, tmp, w, h, wide * .10f); else { soft(a, tmp, w, h, .25f); }
    memset(xx, 0, sizeof(float) * (size_t)N * 3);
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {
        float gx = (a[y * w + x + 1] - a[y * w + x - 1]) / 2, gy = (a[(y + 1) * w + x] - a[(y - 1) * w + x]) / 2;
        xx[y * w + x] = gx * gx; yy[y * w + x] = gy * gy; xy[y * w + x] = gx * gy;
    }
    float s = fmaxf(1.2f, wide * .34f);
    blur(xx, tmp, w, h, s); blur(yy, tmp, w, h, s); blur(xy, tmp, w, h, s);
    uint32_t r = seed * 2654435761u + 77777u; if (!r) r = 1;
    for (int i = 0; i < N; i++) { no[i] = (next(&r) >> 8) / 16777216.f - .5f; lo[i] = (next(&r) >> 8) / 16777216.f - .5f; }
    float fine = fminf(wide * .032f, 1.25f);
    soft(no, tmp, w, h, .25f); if (fine > .8f) { soft(no, tmp, w, h, .25f); soft(no, tmp, w, h, .25f); }
    blur(lo, tmp, w, h, wide * .55f);
    unit(no, N); unit(lo, N);
    for (int i = 0; i < N; i++) {
        float th = .5f * atan2f(2 * xy[i], xx[i] - yy[i]) + 1.5707963f, ux = cosf(th), uy = sinf(th);
        if (ux + uy * .85f < 0) { ux = -ux; uy = -uy; }                 // 写字从左往右、从上往下
        dx[i] = ux; dy[i] = uy;
    }

    // 顺着走向前后各走一段，把细点拉成丝，也量出离起笔、离收笔多远
    float st = fminf(1.6f, fmaxf(.8f, wide * .10f)); int L = (int)fminf(90, fmaxf(14, 3.4f * wide / st));
    float *v = a, *t = b; int *idx = (int *)malloc(sizeof(int) * (size_t)count), m = 0;
    for (int i = 0; i < N; i++) if (c[i] > .35f) idx[m++] = i;
    for (int q = 0; q < m; q++) {
        int i = idx[q]; float acc = no[i], cnt = 1, run[2] = {0, 0};
        for (int side = 0; side < 2; side++) {
            float g = side ? -1.f : 1.f, x = i % w, y = i / w, vx = dx[i] * g, vy = dy[i] * g, ax = vx, ay = vy;
            for (int k = 0; k < L; k++) {
                x += vx * st; y += vy * st;
                if (x < 0 || y < 0 || x >= w - 1.5f || y >= h - 1.5f) break;
                int j = (int)(y + .5f) * w + (int)(x + .5f);
                if (c[j] <= .35f) break;
                int o = (int)y * w + (int)x; float fx = x - (int)x, fy = y - (int)y;
                acc += lerp(lerp(no[o], no[o + 1], fx), lerp(no[o + w], no[o + w + 1], fx), fy); cnt++; run[side]++;
                float d = dx[j] * vx + dy[j] * vy < 0 ? -1.f : 1.f; vx = dx[j] * d; vy = dy[j] * d;
                if (vx * ax + vy * ay < .3f) break;                     // 拐了大弯：到了笔画的头，或者另起一笔
            }
        }
        v[q] = acc / sqrtf(cnt); t[q] = run[1] / (run[0] + run[1] + 1);
    }
    rank(v, m);
    for (int q = 0; q < m; q++) v[q] = .48f * v[q] + .40f * (1 - t[q]) + .09f * lo[idx[q]] + .10f * fminf(1, dt[idx[q]] / (wide * .5f));
    // 抹平一点点再排名次；再往边外铺几圈，缩小时不串进白的
    memset(xx, 0, sizeof(float) * (size_t)N * 2);
    for (int q = 0; q < m; q++) { xx[idx[q]] = v[q]; yy[idx[q]] = 1; }
    soft(xx, tmp, w, h, .16f); soft(yy, tmp, w, h, .16f);
    for (int q = 0; q < m; q++) v[q] = xx[idx[q]] / fmaxf(yy[idx[q]], 1e-3f);
    rank(v, m);
    float *z = no;
    for (int i = 0; i < N; i++) z[i] = -1;
    for (int q = 0; q < m; q++) z[idx[q]] = v[q];
    for (int pass = 0; pass < 5; pass++) {
        memcpy(tmp, z, sizeof(float) * (size_t)N);
        for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {
            int i = y * w + x; if (tmp[i] >= 0) continue;
            float e = 0; int k = 0; const int p[4] = {i - 1, i + 1, i - w, i + w};
            for (int j = 0; j < 4; j++) if (tmp[p[j]] >= 0) { e += tmp[p[j]]; k++; }
            if (k) z[i] = e / k;
        }
    }
    for (int y = 0; y < h * f; y++) for (int x = 0; x < w * f; x++) {
        int px = X0 + x, py = Y0 + y; if (px < 0 || py < 0 || px >= n || py >= n) continue;
        float e;
        if (f == 1) e = z[y * w + x];
        else {
            float u = fmaxf(0, (x - .5f) / 2), q = fmaxf(0, (y - .5f) / 2); int i = (int)u, j = (int)q, i1 = i + 1 < w ? i + 1 : i, j1 = j + 1 < h ? j + 1 : j;
            e = lerp(lerp(z[j * w + i], z[j * w + i1], u - i), lerp(z[j1 * w + i], z[j1 * w + i1], u - i), q - j);
        }
        out[(py * n + px) * 2 + 1] = e < 0 ? 255 : (uint8_t)(e * 254 + .5f);
    }
    free(idx); free(M);
}
