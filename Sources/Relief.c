#include "Relief.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

uint16_t relief_half(float f) {                         // 浮点变半精度
    union { float f; uint32_t u; } v = { f }; uint32_t s = v.u >> 16 & 0x8000; int e = (int)(v.u >> 23 & 255) - 112; uint32_t m = v.u >> 13 & 1023;
    if (e <= 0) return (uint16_t)s;
    if (e >= 31) return (uint16_t)(s | 0x7bff);
    return (uint16_t)(s | (uint32_t)e << 10 | m);
}
static float rnd(uint32_t *s) { *s ^= *s << 13; *s ^= *s >> 17; *s ^= *s << 5; return (float)(*s >> 8) / 16777216.f; }

// 一行一行求最近的距离（平方），两遍就是精确的
static void edt1(const float *f, float *d, int n, int *v, float *z) {
    int k = 0; v[0] = 0; z[0] = -1e20f; z[1] = 1e20f;
    for (int q = 1; q < n; q++) {
        float s;
        for (;;) { int p = v[k]; s = ((f[q] + (float)q * q) - (f[p] + (float)p * p)) / (2.f * (q - p)); if (s > z[k] || k == 0) break; k--; }
        if (s <= z[k]) { v[k] = q; z[k + 1] = 1e20f; } else { k++; v[k] = q; z[k] = s; z[k + 1] = 1e20f; }
    }
    for (int q = 0, j = 0; q < n; q++) { while (z[j + 1] < q) j++; float t = (float)(q - v[j]); d[q] = t * t + f[v[j]]; }
}
void relief_edt(float *g, int n) {
    float *f = malloc(sizeof(float) * n), *d = malloc(sizeof(float) * n), *z = malloc(sizeof(float) * (n + 1)); int *v = malloc(sizeof(int) * n);
    for (int x = 0; x < n; x++) { for (int y = 0; y < n; y++) f[y] = g[y * n + x]; edt1(f, d, n, v, z); for (int y = 0; y < n; y++) g[y * n + x] = d[y]; }
    for (int y = 0; y < n; y++) { edt1(g + y * n, d, n, v, z); memcpy(g + y * n, d, sizeof(float) * n); }
    free(f); free(d); free(z); free(v);
}
void relief_blur(float *a, int n, float s, float *t) { relief_blur_in(a, n, n, n, s, t); }
// 只抹一张大图里的一块：宽 W 高 H，一行跨 n 格。t 至少 W * H
void relief_blur_in(float *a, int n, int W, int H, float s, float *t) {
    int r = (int)(2.6f * s + 1.f); if (r > 40) r = 40; float k[81], w = 0;
    for (int i = -r; i <= r; i++) w += k[i + r] = expf(-(float)(i * i) / (2 * s * s));
    for (int i = 0; i <= 2 * r; i++) k[i] /= w;
    // 两头垫上边上的值，一行一起加：加的先后不变，结果一位不差，快好几倍
    float *pad = malloc(sizeof(float) * (W + 2 * r)); memset(t, 0, sizeof(float) * W * H);
    for (int y = 0; y < H; y++) {
        float *q = a + y * n, *o = t + y * W; memcpy(pad + r, q, sizeof(float) * W); for (int i = 0; i < r; i++) { pad[i] = q[0]; pad[W + r + i] = q[W - 1]; }
        for (int i = 0; i <= 2 * r; i++) { const float *p = pad + i; float c = k[i]; for (int x = 0; x < W; x++) o[x] += c * p[x]; }
        memset(q, 0, sizeof(float) * W);
    }
    free(pad);
    for (int y = 0; y < H; y++) for (int i = -r; i <= r; i++) { int q = y + i; q = q < 0 ? 0 : q >= H ? H - 1 : q; const float *p = t + q * W; float *o = a + y * n, c = k[i + r]; for (int x = 0; x < W; x++) o[x] += c * p[x]; }
}
static float at(const float *a, int n, float x, float y) {
    x = fminf(fmaxf(x, 0), n - 1.001f); y = fminf(fmaxf(y, 0), n - 1.001f);
    int i = (int)x, j = (int)y; float u = x - i, v = y - j; const float *p = a + j * n + i;
    return (p[0] * (1 - u) + p[1] * u) * (1 - v) + (p[n] * (1 - u) + p[n + 1] * u) * v;
}
// 顺着方向把杂点抹成丝
static void comb(const float *noise, const float *ang, float turn, int len, const uint8_t *near, int m, float *o) {
    double s = 0, q = 0; int c = 0;
    for (int y = 0; y < m; y++) for (int x = 0; x < m; x++) {
        int i = y * m + x; if (!near[i]) { o[i] = 0; continue; }
        float w = noise[i], X, Y;
        for (int d = -1; d <= 1; d += 2) { X = x; Y = y; float t = ang[i] + turn, dx = cosf(t) * d, dy = sinf(t) * d;
            for (int k = 0; k < len; k++) { X += dx; Y += dy; w += at(noise, m, X, Y); if ((k & 3) == 3 && X >= 0 && Y >= 0 && X < m && Y < m) { float t2 = ang[(int)Y * m + (int)X] + turn, a = cosf(t2), b = sinf(t2); if (a * dx + b * dy < 0) { a = -a; b = -b; } dx = a; dy = b; } } }
        o[i] = w; s += w; q += (double)w * w; c++;
    }
    if (c < 2) return;
    float mean = (float)(s / c), sd = sqrtf((float)(q / c - (s / c) * (s / c)) + 1e-9f);
    for (int i = 0; i < m * m; i++) if (near[i]) o[i] = (o[i] - mean) / sd;
}
static uint8_t u8(float v) { v = v * 255.f + .5f; return v < 0 ? 0 : v > 255 ? 255 : (uint8_t)v; }

void relief(const uint8_t *cov, int32_t n, float px, uint32_t seed, int32_t fine, uint16_t *a, uint8_t *b) {
    const int m = n / 2, N = n * n, M = m * m; const float h = 2 * px;                              // 小图一格等于样本里几个像素
    float *in = malloc(sizeof(float) * N), *ou = malloc(sizeof(float) * N), *sd = calloc(M, sizeof(float)), *t = malloc(sizeof(float) * M), *hw = calloc(M, sizeof(float));
    float *c2 = calloc(M, sizeof(float)), *s2 = calloc(M, sizeof(float)), *ang = calloc(M, sizeof(float)), *z = malloc(sizeof(float) * M), *st = malloc(sizeof(float) * M), *al = malloc(sizeof(float) * M), *u = calloc(M, sizeof(float));
    uint8_t *ins = calloc(M, 1), *near = calloc(M, 1);
    for (int i = 0; i < N; i++) { int k = cov[i] > 127; in[i] = k ? 1e12f : 0; ou[i] = k ? 0 : 1e12f; }
    relief_edt(in, n); relief_edt(ou, n);
    for (int y = 0; y < m; y++) for (int x = 0; x < m; x++) {
        float o = 0;
        for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) {
            int q = (y * 2 + j) * n + x * 2 + i; float d = cov[q] > 127 ? sqrtf(in[q]) - .5f : .5f - sqrtf(ou[q]);
            if (fabsf(d) < 1.01f && cov[q] > 5 && cov[q] < 250) d = cov[q] / 255.f - .5f;              // 边上照浓淡补出半个像素
            o += d;
        }
        o *= .25f * px; if (o < -200) o = -200; sd[y * m + x] = o; ins[y * m + x] = o > 0; near[y * m + x] = o > -24;
    }
    // 每一处的半宽：装得下它的最大一个圆
    for (int y = 2; y < m - 2; y++) for (int x = 2; x < m - 2; x++) {
        float d = sd[y * m + x]; if (d < 1.2f) continue; int top = 1;
        for (int j = -1; j <= 1 && top; j++) for (int i = -1; i <= 1; i++) if (sd[(y + j) * m + x + i] > d) { top = 0; break; }
        if (!top) continue;
        int r = (int)(d / h) + 2;
        for (int j = -r; j <= r; j++) for (int i = -r; i <= r; i++) { int X = x + i, Y = y + j; if (X < 0 || Y < 0 || X >= m || Y >= m || i * i + j * j > r * r) continue; float *q = hw + Y * m + X; if (*q < d) *q = d; }
    }
    relief_blur(hw, m, 3.f, t);
    // 笔势：顺着边走
    for (int y = 1; y < m - 1; y++) for (int x = 1; x < m - 1; x++) {
        int i = y * m + x; if (sd[i] < -30) continue; float gx = sd[i + 1] - sd[i - 1], gy = sd[i + m] - sd[i - m], g = gx * gx + gy * gy; if (g < 1e-6f) continue;
        float w = sd[i] > 0 ? 1.f : .25f; c2[i] = (gy * gy - gx * gx) / g * w * fminf(1, g / (h * h * 2)); s2[i] = -2 * gx * gy / g * w * fminf(1, g / (h * h * 2));
    }
    relief_blur(c2, m, 4.5f, t); relief_blur(s2, m, 4.5f, t);
    for (int i = 0; i < M; i++) { float q = sqrtf(c2[i] * c2[i] + s2[i] * s2[i]) + 1e-6f; c2[i] /= q; s2[i] /= q; ang[i] = .5f * atan2f(s2[i], c2[i]); }
    uint32_t r = seed * 2654435761u | 1; for (int i = 0; i < 8; i++) rnd(&r);
    for (int i = 0; i < M; i++) z[i] = rnd(&r) + rnd(&r) + rnd(&r) - 1.5f;
    comb(z, ang, 1.2566f, 6, near, m, st);
    comb(z, ang, 0, (int)fmaxf(11, n * px / 24.f), near, m, al);
    // 鼓起来的面：一张绷在笔画边上的膜，充了气
    for (int k = 0; k < 170; k++) for (int c = 0; c < 2; c++) for (int y = 1; y < m - 1; y++) for (int x = 1 + ((y + c) & 1); x < m - 1; x += 2) {
        int i = y * m + x; if (!ins[i]) continue; float v = (u[i - 1] + u[i + 1] + u[i - m] + u[i + m] + h * h) * .25f; u[i] += 1.86f * (v - u[i]); if (u[i] < 0) u[i] = 0;
    }
    for (int i = 0; i < M; i++) u[i] = sqrtf(2 * u[i]);
    relief_blur(u, m, .62f, t);
    // 按细的量，存的时候几格并一格，小一点的字边上也是顺的
    const int e = m / fine; const float all = 1.f / (fine * fine);
    for (int Y = 0; Y < e; Y++) for (int X = 0; X < e; X++) {
        float v[8] = { 0 };
        for (int y = Y * fine; y < (Y + 1) * fine; y++) for (int x = X * fine; x < (X + 1) * fine; x++) {
            int i = y * m + x, l = x ? i - 1 : i, q = x < m - 1 ? i + 1 : i, p = y ? i - m : i, d = y < m - 1 ? i + m : i;
            v[0] += sd[i]; v[1] += hw[i]; v[2] += (u[q] - u[l]) / (2 * h); v[3] += (u[d] - u[p]) / (2 * h); v[4] += c2[i]; v[5] += s2[i]; v[6] += st[i]; v[7] += al[i];
        }
        int o = (Y * e + X) * 4; for (int k = 0; k < 8; k++) v[k] *= all;
        a[o] = relief_half(v[0]); a[o + 1] = relief_half(fmaxf(v[1], 1)); a[o + 2] = relief_half(v[2]); a[o + 3] = relief_half(v[3]);                 // 半宽至少是 1：是零就表示还没量
        b[o] = u8(v[4] * .5f + .5f); b[o + 1] = u8(v[5] * .5f + .5f); b[o + 2] = u8(v[6] / 6 + .5f); b[o + 3] = u8(v[7] / 6 + .5f);
    }
    free(in); free(ou); free(sd); free(t); free(hw); free(c2); free(s2); free(ang); free(z); free(st); free(al); free(u); free(ins); free(near);
}

// ---- 火怎么走 ----
// 从写好的笔画边上点着，顺着纸的纤维往外，快慢不一，走一小段自己灭。记下每一点几秒烧到、离烧掉的边多远
static float unhalf(uint16_t h) { union { uint32_t u; float f; } v; uint32_t e = h >> 10 & 31, m = h & 1023; if (!e) return 0; v.u = (uint32_t)(h & 0x8000) << 16 | (e + 112) << 23 | m << 13; return v.f; }
static float grid(int x, int y, uint32_t s) { uint32_t h = (uint32_t)x * 374761393u + (uint32_t)y * 668265263u + s * 2246822519u; h = (h ^ h >> 13) * 1274126177u; h ^= h >> 16; return (float)(h & 0xffff) / 65535.f; }
static float soft(float x, float y, uint32_t s) {        // 平均是 0，散开大约是 1
    float o = 0, w = 1;
    for (int k = 0; k < 3; k++) {
        int i = (int)floorf(x), j = (int)floorf(y); float u = x - i, v = y - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v);
        float a = grid(i, j, s + k), b = grid(i + 1, j, s + k), c = grid(i, j + 1, s + k), d = grid(i + 1, j + 1, s + k);
        o += ((a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v - .5f) * w; w *= .6f; x = x * 2.03f + 7.1f; y = y * 2.03f + 3.7f;
    }
    return o * 4.2f;
}
typedef struct { float t, d; int i; } Spark;
static void put(Spark *h, int *n, Spark s) { int i = (*n)++; while (i > 0 && h[(i - 1) / 2].t > s.t) { h[i] = h[(i - 1) / 2]; i = (i - 1) / 2; } h[i] = s; }
static Spark take(Spark *h, int *n) { Spark top = h[0], s = h[--*n]; int i = 0; for (;;) { int c = 2 * i + 1; if (c >= *n) break; if (c + 1 < *n && h[c + 1].t < h[c].t) c++; if (h[c].t >= s.t) break; h[i] = h[c]; i = c; } h[i] = s; return top; }

void relief_burn(const uint16_t *a, int32_t e, float px, float unit, uint32_t seed, uint16_t *out) {
    static const int ox[16] = { 1, 0, -1, 0, 1, -1, 1, -1, 2, 1, 2, -1, -2, 1, -2, -1 }, oy[16] = { 0, 1, 0, -1, 1, 1, -1, -1, 1, 2, -1, 2, 1, -2, -1, -2 };
    const int M = e * e; int cap = M * 6 + 16, n = 0; Spark *h = malloc(sizeof(Spark) * cap); float *T = malloc(sizeof(float) * M), *D = malloc(sizeof(float) * M), *in = malloc(sizeof(float) * M), *ou = malloc(sizeof(float) * M), *lim = malloc(sizeof(float) * M), *sp = malloc(sizeof(float) * M); uint8_t *ink = malloc(M);
    const float q = px / unit;                                                                     // 小图一格在样图里是几个像素
    uint32_t r = seed * 2654435761u | 1; for (int i = 0; i < 8; i++) rnd(&r);
    for (int y = 0; y < e; y++) for (int x = 0; x < e; x++) {
        int i = y * e + x; float X = x * q, Y = y * q; ink[i] = unhalf(a[i * 4]) > -.5f; T[i] = D[i] = 1e9f;
        sp[i] = expf(.42f * soft(X / 21, Y / 18, seed) + .30f * soft(X / 7, Y / 36, seed + 11)) * 19.f / q;                     // 一秒走几格
        float l = (11 + 17 * (.75f * soft(X / 62, Y / 62, seed + 23) + .45f * soft(X / 18, Y / 16, seed + 37))) / q; l = fminf(fmaxf(l, 1.5f / q), 43 / q);
        int edge = x < y ? x : y; if (e - 1 - x < edge) edge = e - 1 - x; if (e - 1 - y < edge) edge = e - 1 - y;
        lim[i] = fminf(l, fmaxf(0, (edge - 4 / q)));                                                 // 靠近格子的边就烧不过去了
    }
    for (int y = 0; y < e; y++) for (int x = 0; x < e; x++) { int i = y * e + x; if (!ink[i]) continue; T[i] = .75f * (.65f * y / e + .35f * (1 - (float)x / e)) + .75f * (.75f + .5f * rnd(&r)); D[i] = 0; put(h, &n, (Spark){ T[i], 0, i }); }
    while (n) {
        Spark s = take(h, &n); if (s.t > T[s.i]) continue; int x = s.i % e, y = s.i / e;
        for (int k = 0; k < 16; k++) {
            int X = x + ox[k], Y = y + oy[k]; if (X < 0 || Y < 0 || X >= e || Y >= e) continue;
            int j = Y * e + X; float l = k < 4 ? 1 : k < 8 ? 1.4142f : 2.236f, d = s.d + l; if (d > lim[j]) continue;
            float g = d / lim[j], t = s.t + l / sp[j] * (1 + 1.6f * g * g * g); if (t < T[j] && n < cap - 1) { T[j] = t; D[j] = d; put(h, &n, (Spark){ t, d, j }); }
        }
    }
    for (int i = 0; i < M; i++) { int b = T[i] < 1e8f; in[i] = b ? 1e12f : 0; ou[i] = b ? 0 : 1e12f; }
    relief_edt(in, e); relief_edt(ou, e);
    // 没烧到的地方，也记下挨着的火线是几秒到的：离得近的几圈一点点往外传
    for (int k = 0; k < 40; k++) for (int c = 0; c < 2; c++) for (int z = 0; z < M; z++) { int i = c ? M - 1 - z : z; if (T[i] < 1e8f || (k && ou[i] > (k + 2) * (k + 2) * 40)) continue; int x = i % e, y = i / e; float s = 0; int m = 0; if (x && T[i - 1] < 1e8f) { s += T[i - 1]; m++; } if (x < e - 1 && T[i + 1] < 1e8f) { s += T[i + 1]; m++; } if (y && T[i - e] < 1e8f) { s += T[i - e]; m++; } if (y < e - 1 && T[i + e] < 1e8f) { s += T[i + e]; m++; } if (m) T[i] = s / m; }
    for (int i = 0; i < M; i++) if (T[i] > 1e8f) T[i] = 20;
    float *t = malloc(sizeof(float) * M), *E = in; for (int i = 0; i < M; i++) E[i] = (in[i] > 0 ? sqrtf(in[i]) - .5f : .5f - sqrtf(ou[i])) * px;
    relief_blur(T, e, .8f, t); relief_blur(E, e, .8f, t);
    for (int i = 0; i < M; i++) { out[i * 2] = relief_half(T[i]); out[i * 2 + 1] = relief_half(fmaxf(-200, E[i])); }
    free(h); free(T); free(D); free(in); free(ou); free(lim); free(sp); free(ink); free(t);
}
