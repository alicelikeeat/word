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
