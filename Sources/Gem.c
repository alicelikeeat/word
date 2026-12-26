#include "Relief.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

// 切钻石和镶钻石。切法、光路和材质库样图里定下的一样：灯怎么摆是画的时候的事，这里只记下光从哪边出来
typedef struct { float x, y, z; } V;
typedef struct { float x, y; } P2;
static V v3(float a, float b, float c) { V r = { a, b, c }; return r; }
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V mad(V a, V b, float t) { return v3(a.x + b.x * t, a.y + b.y * t, a.z + b.z * t); }
static float rnd(uint32_t *s) { *s ^= *s << 13; *s ^= *s >> 17; *s ^= *s << 5; return (float)(*s >> 8) / 16777216.f; }
static float pick(uint32_t *s, float a, float b) { return a + (b - a) * rnd(s); }
static int cmpf(const void *a, const void *b) { float x = *(const float *)a, y = *(const float *)b; return x < y ? -1 : x > y; }

typedef struct { const float *zc, *zp; const int *lc, *lp; const V *N; int n; float S; } Cut;     // 一颗：上下两面的高、每点是哪个面、一单位几个像素
static int cell(const Cut *c, float x, float y) { int i = (int)floorf(x * c->S), j = (int)floorf(y * c->S); return i < 0 || j < 0 || i >= c->n || j >= c->n ? -1 : j * c->n + i; }
static float high(const Cut *c, const float *A, float x, float y) {
    float u = x * c->S - .5f, v = y * c->S - .5f; int i = (int)floorf(u), j = (int)floorf(v); if (i < 0 || j < 0 || i >= c->n - 1 || j >= c->n - 1) return 0;
    u -= i; v -= j; const float *p = A + j * c->n + i; return (p[0] * (1 - u) + p[1] * u) * (1 - v) + (p[c->n] * (1 - u) + p[c->n + 1] * u) * v;
}
static int walk(const Cut *c, V o, V d, float *T, V *n) {                 // 在石头里走到下一个面
    float t = .05f;
    for (int k = 0; k < 700; k++) {
        V q = mad(o, d, t); int i = cell(c, q.x, q.y), L = i < 0 ? 0 : c->lc[i];
        if (!L) {
            *T = t; int p = -1;
            for (float b = .8f; b < 9; b += .6f) { p = cell(c, q.x - d.x * b, q.y - d.y * b); if (p >= 0 && c->lp[p]) break; p = -1; }
            if (p < 0) return 0;
            V m = c->N[c->lp[p]]; float l = 1 / sqrtf(m.x * m.x + m.y * m.y + 1e-12f); *n = v3(m.x * l, m.y * l, 0); return c->lp[p] + 100000;
        }
        float a = high(c, c->zc, q.x, q.y) - q.z, b = q.z - high(c, c->zp, q.x, q.y);
        if (a <= 0) { *T = t; *n = c->N[L]; return L; }
        if (b <= 0) { *T = t; *n = c->N[c->lp[i]]; return c->lp[i]; }
        float g = (a < b ? a : b) * .6f; t += g < .15f ? .15f : g > 3 ? 3 : g;
    }
    return 0;
}
/// 一条光：out 是出射一 xy、份量一、出射二 xy、份量二、色散 xy。返回走过哪些面
static uint64_t trace(const Cut *c, float x, float y, int face, float z0, float *o) {
    V n0 = c->N[face], p0 = v3(x, y, z0), cd[3] = { { 0, 0, -1 }, { 0, 0, -1 }, { 0, 0, -1 } }, bd[2] = { { 0, 0, -1 }, { 0, 0, -1 } }; uint64_t K = (uint64_t)face; float bw[2] = { 0, 0 }; int got = 0;
    for (int q = 0; q < 3; q++) {
        int cc = q == 0 ? 1 : q == 1 ? 0 : 2; float ior = 2.42f + (cc - 1) * .022f, ci0 = n0.z, e = 1 / ior, ct0 = sqrtf(1 - e * e * (1 - ci0 * ci0)), w = .83f;
        V r = v3((e * ci0 - ct0) * n0.x, (e * ci0 - ct0) * n0.y, -e + (e * ci0 - ct0) * n0.z), p = mad(p0, n0, -.12f);
        for (int z = 0; z < 9; z++) {
            float t; V nn; int L = walk(c, p, r, &t, &nn); if (!L) break;
            if (q == 0 && z < 5) K = K * 1315423911u + (uint64_t)L;
            p = mad(p, r, t); float ci = dot(r, nn); if (ci < 0) { nn = v3(-nn.x, -nn.y, -nn.z); ci = -ci; }
            float k = 1 - ior * ior * (1 - ci * ci), F = 1;
            if (k > 0) {
                float ct = sqrtf(k), rs = (ior * ci - ct) / (ior * ci + ct), rp = (ior * ct - ci) / (ior * ct + ci); F = .5f * (rs * rs + rp * rp);
                float g = ct - ior * ci; V u = v3(ior * r.x + g * nn.x, ior * r.y + g * nn.y, ior * r.z + g * nn.z); float wo = w * (1 - F);
                if (u.z < 0) { u.z = -u.z; wo *= .85f; }                    // 背后衬一层银箔，老首饰的做法：漏下去的光再折回来
                if (u.z > .02f) {
                    if (cc == 1) { if (wo > bw[0]) { bw[1] = bw[0]; bd[1] = bd[0]; bw[0] = wo; bd[0] = u; got = z; } else if (wo > bw[1]) { bw[1] = wo; bd[1] = u; } }
                    else if (z == got && wo > .03f) cd[cc] = u;
                }
            }
            w *= F; float c2 = 2 * dot(r, nn); r = v3(r.x - c2 * nn.x, r.y - c2 * nn.y, r.z - c2 * nn.z); p = mad(p, nn, -.12f); if (w < .03f) break;
        }
    }
    o[0] = bd[0].x; o[1] = bd[0].y; o[2] = bw[0]; o[3] = bd[1].x; o[4] = bd[1].y; o[5] = bw[1]; o[6] = o[7] = 0;
    if (cd[0].z > 0 && cd[2].z > 0) { o[6] = (cd[2].x - cd[0].x) * .5f; o[7] = (cd[2].y - cd[0].y) * .5f; }
    return K;
}

// ---- 描边、取直 ----

static void thin(const P2 *p, int a, int b, float eps, uint8_t *keep) {     // 道格拉斯-普克：离直线不远的点都去掉
    if (b - a < 2) return;
    P2 d = { p[b].x - p[a].x, p[b].y - p[a].y }; float l = sqrtf(d.x * d.x + d.y * d.y), best = -1; int at = a;
    for (int i = a + 1; i < b; i++) { float x = p[i].x - p[a].x, y = p[i].y - p[a].y, q = l > 1e-4f ? fabsf(x * d.y - y * d.x) / l : sqrtf(x * x + y * y); if (q > best) { best = q; at = i; } }
    if (best <= eps) return;
    keep[at] = 1; thin(p, a, at, eps, keep); thin(p, at, b, eps, keep);
}
/// 沿着像素的边走一圈，里面总在左手边；取直，再把挨得太近的角并掉。返回角数
static int outline(const int *lab, int n, int who, int sx, int sy, uint8_t *seen, P2 *raw, uint8_t *keep, float eps, float close, P2 *out, int cap) {
    static const int DX[4] = { 1, 0, -1, 0 }, DY[4] = { 0, 1, 0, -1 };
    int x = sx, y = sy, d = 0, c = 0;                                         // 从一格的上边往右走：下面那格在里面（y 朝下，里面在右手边）
#define IN(X, Y) ((X) >= 0 && (Y) >= 0 && (X) < n && (Y) < n && lab[(Y) * n + (X)] == who)
    do {
        if (d == 0) seen[y * n + x] = 1;
        raw[c].x = (float)x; raw[c].y = (float)y; if (++c >= 4 * n * 8) break;
        x += DX[d]; y += DY[d];
        // 前面两格：左前、右前
        int lx = x + (d == 0 ? 0 : d == 1 ? 0 : -1), ly = y + (d == 0 ? -1 : d == 1 ? 0 : d == 2 ? 0 : -1), rx = x + (d == 0 ? 0 : d == 1 ? -1 : d == 2 ? -1 : 0), ry = y + (d == 0 ? 0 : d == 1 ? 0 : d == 2 ? -1 : -1);
        if (d == 2) { lx = x - 1; ly = y; rx = x - 1; ry = y - 1; }
        if (d == 3) { lx = x - 1; ly = y - 1; rx = x; ry = y - 1; }
        if (d == 1) { lx = x; ly = y; rx = x - 1; ry = y; }
        if (!IN(rx, ry)) d = (d + 1) & 3; else if (IN(lx, ly)) d = (d + 3) & 3;
    } while (x != sx || y != sy || d != 0);
#undef IN
    if (c < 8) return 0;
    // 从离中心最远的角起头
    float mx = 0, my = 0, far = -1; int k = 0; for (int i = 0; i < c; i++) { mx += raw[i].x; my += raw[i].y; } mx /= c; my /= c;
    for (int i = 0; i < c; i++) { float q = (raw[i].x - mx) * (raw[i].x - mx) + (raw[i].y - my) * (raw[i].y - my); if (q > far) { far = q; k = i; } }
    P2 *r = malloc(sizeof(P2) * (c + 1)); for (int i = 0; i <= c; i++) r[i] = raw[(k + i) % c];
    memset(keep, 0, c + 1); keep[0] = 1;
    int m = 0; float md = -1; for (int i = 1; i < c; i++) { float q = (r[i].x - r[0].x) * (r[i].x - r[0].x) + (r[i].y - r[0].y) * (r[i].y - r[0].y); if (q > md) { md = q; m = i; } }
    keep[m] = 1; thin(r, 0, m, eps, keep); thin(r, m, c, eps, keep);
    int o = 0; for (int i = 0; i < c && o < cap; i++) if (keep[i]) out[o++] = r[i];
    free(r);
    for (int i = 0; i < o && o > 4;) {
        int j = (i + 1) % o; float q = hypotf(out[j].x - out[i].x, out[j].y - out[i].y);
        if (q < close) { out[i].x = (out[i].x + out[j].x) / 2; out[i].y = (out[i].y + out[j].y) / 2; for (int z = j; z < o - 1; z++) out[z] = out[z + 1]; o--; i = j ? (i > 0 ? i - 1 : 0) : 0; } else i++;
    }
    return o;
}
/// 连在一起的一块编一个号，太小的不要。返回块数
static int islands(const uint8_t *cov, int n, int least, int *lab, int *stack) {
    memset(lab, 0, sizeof(int) * n * n); int k = 0;
    for (int s = 0; s < n * n; s++) {
        if (cov[s] <= 127 || lab[s]) continue;
        int c = 0, top = 0; k++; lab[s] = k; stack[top++] = s;
        while (c < top) { int i = stack[c++], x = i % n, y = i / n; int q[4] = { x > 0 ? i - 1 : -1, x < n - 1 ? i + 1 : -1, y > 0 ? i - n : -1, y < n - 1 ? i + n : -1 }; for (int j = 0; j < 4; j++) if (q[j] >= 0 && cov[q[j]] > 127 && !lab[q[j]]) { lab[q[j]] = k; stack[top++] = q[j]; } }
        if (top < least) { for (int i = 0; i < top; i++) lab[stack[i]] = -1; k--; }
    }
    return k;
}
/// 笔画的半宽，取脊线上的中数（像素）
static float median(const float *d, int n, float floor_) {
    float *v = malloc(sizeof(float) * n * n / 4 + 16); int c = 0;
    for (int y = 2; y < n - 2; y++) for (int x = 2; x < n - 2; x++) {
        float q = d[y * n + x]; if (q < floor_) continue; int top = 1;
        for (int j = -2; j <= 2 && top; j++) for (int i = -2; i <= 2; i++) if (d[(y + j) * n + x + i] > q + .35f) { top = 0; break; }
        if (top && c < n * n / 4) v[c++] = q;
    }
    float m = floor_; if (c) { qsort(v, c, sizeof(float), cmpf); m = v[c / 2]; } free(v); return m;
}

enum { EDGES = 700, FACES = 4000, PATHS = 400 };
typedef struct { uint64_t key; int area; double x, y; float o[8]; } Path;
static int cmpp(const void *a, const void *b) { return ((const Path *)b)->area - ((const Path *)a)->area; }

int32_t gem_cut(const uint8_t *cov, int32_t n, float px, uint32_t seed, int32_t most, float dot_, uint8_t *ids, float *table) {
    const int M = n * n; memset(ids, 0, M * 2); memset(table, 0, sizeof(float) * 16);
    int *lab = malloc(sizeof(int) * M), *stack = malloc(sizeof(int) * M), *lc = calloc(M, sizeof(int)), *lp = calloc(M, sizeof(int)), *e0 = malloc(sizeof(int) * M);
    float *zc = calloc(M, sizeof(float)), *zp = calloc(M, sizeof(float)), *dist = malloc(sizeof(float) * M), *loc = malloc(sizeof(float) * M), *wt = malloc(sizeof(float) * M), *tmp = malloc(sizeof(float) * M), *pe = malloc(sizeof(float) * M), *se = malloc(sizeof(float) * M);
    uint8_t *seen = calloc(M, 1), *keep = malloc(n * 34 + 16), *in = calloc(M, 1); P2 *raw = malloc(sizeof(P2) * (n * 34 + 16)); V *N = malloc(sizeof(V) * FACES); int faces = 1, count = 1; N[0] = v3(0, 0, 1);
    uint32_t r = seed * 2654435761u | 1; for (int i = 0; i < 8; i++) rnd(&r);
    for (int i = 0; i < M; i++) dist[i] = cov[i] > 127 ? 1e12f : 0;
    relief_edt(dist, n); for (int i = 0; i < M; i++) dist[i] = sqrtf(dist[i]);
    const float med = fmaxf(3, median(dist, n, 3)), S = med / 22.f, U = 1 / S;               // 一律按「笔画半宽是 22」来切，大字小字切出来一个样
    const int k = islands(cov, n, (int)(med * med * .8f), lab, stack);
    P2 *A = malloc(sizeof(P2) * EDGES), *Z = malloc(sizeof(P2) * EDGES), *T = malloc(sizeof(P2) * EDGES), *Q = malloc(sizeof(P2) * EDGES); float *ln = malloc(sizeof(float) * EDGES);
    for (int w = 1; w <= k; w++) {
        // 这一块的外圈和里面的洞，都描成直边
        int E = 0;
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            if (lab[y * n + x] != w || (y > 0 && lab[(y - 1) * n + x] == w) || seen[y * n + x]) continue;
            int c = outline(lab, n, w, x, y, seen, raw, keep, 2.6f * S, .6f * med, Q, EDGES); if (c < 3) continue;
            for (int i = 0; i < c && E < EDGES; i++) { P2 a = Q[i], b = Q[(i + 1) % c]; float l = hypotf(b.x - a.x, b.y - a.y); if (l < 1e-3f) continue; Z[E].x = b.x * U; Z[E].y = b.y * U; A[E].x = a.x * U; A[E].y = a.y * U; T[E].x = (b.x - a.x) / l; T[E].y = (b.y - a.y) / l; ln[E++] = l * U; }
        }
        if (E < 3) continue;
        float x0 = 1e9f, y0 = 1e9f, x1 = -1, y1 = -1; for (int i = 0; i < E; i++) { x0 = fminf(x0, A[i].x); x1 = fmaxf(x1, A[i].x); y0 = fminf(y0, A[i].y); y1 = fmaxf(y1, A[i].y); }
        int X0 = (int)fmaxf(0, x0 * S - 1), X1 = (int)fminf(n - 1, x1 * S + 1), Y0 = (int)fmaxf(0, y0 * S - 1), Y1 = (int)fminf(n - 1, y1 * S + 1);
        memset(in, 0, M);
        for (int y = Y0; y <= Y1; y++) for (int x = X0; x <= X1; x++) {
            float X = (x + .5f) * U, Y = (y + .5f) * U; int odd = 0; for (int i = 0; i < E; i++) { float ay = A[i].y, by = Z[i].y; if ((ay > Y) != (by > Y) && X < A[i].x + (Y - ay) / (by - ay) * (Z[i].x - A[i].x)) odd ^= 1; }
            int q = y * n + x; if (!odd || lc[q]) continue; in[q] = 1;
            float best = 1e9f; int e = 0; float pb = 0, sb = 0;
            for (int i = 0; i < E; i++) { float vx = X - A[i].x, vy = Y - A[i].y, s = vx * T[i].x + vy * T[i].y, p = -vx * T[i].y + vy * T[i].x, ov = fmaxf(fmaxf(-s, s - ln[i]), 0), d = sqrtf(ov * ov + p * p) + ov * .02f; if (p < -.6f) continue; if (d < best) { best = d; e = i; pb = p; sb = s; } }
            e0[q] = e; pe[q] = fminf(best, 1e6f); se[q] = sb; (void)pb;
        }
        // 每一处附近有多宽：脊线上的半宽往两边抹开
        memset(loc, 0, sizeof(float) * M); memset(wt, 0, sizeof(float) * M); float widest = 0;
        for (int y = Y0 + 2; y < Y1 - 2; y++) for (int x = X0 + 2; x < X1 - 2; x++) { int q = y * n + x; if (!in[q]) continue; float d = pe[q]; widest = fmaxf(widest, d); if (d < 9) continue; int top = 1; for (int j = -2; j <= 2 && top; j++) for (int i = -2; i <= 2; i++) { int z = q + j * n + i; if (in[z] && pe[z] > d + .3f) { top = 0; break; } } if (top) { loc[q] = d; wt[q] = 1; } }
        { int o = Y0 * n + X0, W = X1 - X0 + 1, H = Y1 - Y0 + 1; relief_blur_in(loc + o, n, W, H, .5f * med, tmp); relief_blur_in(wt + o, n, W, H, .5f * med, tmp); }      // 只抹这一块，别处都是零
        // 每条边分几段，段与段的界线斜着切、左右交错，拼出来是梯形和三角，不是砖
        int first[2][EDGES]; float cl[2][EDGES], sg[2][EDGES], cutAt[2][EDGES][24]; int segs[2][EDGES];
        for (int side = 0; side < 2; side++) for (int i = 0; i < E; i++) {
            float step = side ? 4 * 22.f : 5 * 22.f, s0 = side ? .88f : .42f, var = .10f; int z = (int)(ln[i] / step + .35f); z = z < 1 ? 1 : z > 24 ? 24 : z; if (faces + z + 2 >= FACES) z = 1;
            segs[side][i] = z; cl[side][i] = ln[i] / z; sg[side][i] = rnd(&r) < .5f ? 1.f : -1.f; first[side][i] = faces;
            for (int j = 0; j < z; j++) {
                float v = side ? s0 * (1 + pick(&r, -var, var)) : s0, y = pick(&r, -.14f, .14f), sx = v * (-T[i].y + y * T[i].x), sy = v * (T[i].x + y * T[i].y), l = 1 / sqrtf(sx * sx + sy * sy + 1); float up = side ? -1.f : 1.f;
                cutAt[side][i][j] = pick(&r, -.1f, .1f); if (faces < FACES - 2) { N[faces] = v3(-sx * l, -sy * l, up * l); dist[faces] = v; faces++; }
            }
        }
        float tx = pick(&r, -.02f, .02f), ty = pick(&r, -.02f, .02f); int table_ = faces; if (faces < FACES - 1) N[faces++] = v3(-tx, -ty, 1);
        for (int y = Y0; y <= Y1; y++) for (int x = X0; x <= X1; x++) {
            int q = y * n + x; if (!in[q]) continue; int e = e0[q]; float p = pe[q], h[2]; int f[2];
            for (int side = 0; side < 2; side++) { float c = cl[side][e], tau = side ? 1.1f : .9f; int u = 0; for (int j = 1; j < segs[side][e]; j++) u += se[q] > j * c + cutAt[side][e][j] * c + sg[side][e] * (j & 1 ? -1.f : 1.f) * tau * p; f[side] = first[side][e] + u; h[side] = dist[f[side]] * p; }
            float wide = wt[q] > 1e-4f ? loc[q] / wt[q] : widest, top = .42f * .42f * 1.15f * wide;
            if (h[0] > top) { h[0] = top; f[0] = table_; }
            zc[q] = h[0] + 1e-3f; zp[q] = -h[1] - 1.5f; lc[q] = f[0]; lp[q] = f[1];
        }
    }
    // 每个刻面里：走同一条路的光算一片，太小的不要；再按面积用直线重新划开，边都是直的，不碎
    Cut cut = { zc, zp, lc, lp, N, n, S }; Path *H = malloc(sizeof(Path) * PATHS); int *start = calloc(faces + 1, sizeof(int)), *order = malloc(sizeof(int) * M);
    for (int i = 0; i < M; i++) if (lc[i]) start[lc[i]]++;
    for (int i = 0, s = 0; i <= faces; i++) { int c = start[i]; start[i] = s; s += c; }
    { int *at = malloc(sizeof(int) * (faces + 1)); memcpy(at, start, sizeof(int) * (faces + 1)); for (int i = 0; i < M; i++) if (lc[i]) order[at[lc[i]]++] = i; free(at); }
    const float back = px * S;                                                              // 一个切割单位等于样本里几个像素
    for (int f = 1; f < faces; f++) {
        int a = start[f], b = f + 1 <= faces ? start[f + 1] : a, area = b - a, c = 0; if (area < 1) continue;
        for (int z = a; z < b; z++) {
            int i = order[z], x = i % n, y = i / n; if (area > 60 && ((x | y) & 1)) continue;   // 隔一点走一条就够认路
            float o[8]; uint64_t K = trace(&cut, (x + .5f) * U, (y + .5f) * U, f, zc[i], o); int j = 0; while (j < c && H[j].key != K) j++;
            if (j == c) { if (c >= PATHS) continue; c++; memset(H + j, 0, sizeof(Path)); H[j].key = K; memcpy(H[j].o, o, sizeof o); }
            H[j].area++; H[j].x += x; H[j].y += y;
        }
        if (!c) continue;
        qsort(H, c, sizeof(Path), cmpp); int all = 0; for (int j = 0; j < c; j++) all += H[j].area;
        float lim = fminf(260 * S * S * (float)all / area, .28f * all); int g = 1; while (g < c && g < 40 && H[g].area >= lim) g++;
        if (count + g > most) g = 1; if (count + g > most) count = most - 1;                     // 太多了：剩下的刻面合用最后一片
        for (int j = 0; j < g; j++) { H[j].x /= H[j].area; H[j].y /= H[j].area; }
        float W[40] = { 0 }, sum = 0, sxx = 0, sxy = 0, syy = 0, mx = 0, my = 0; for (int j = 0; j < g; j++) sum += H[j].area;
        // 整个刻面拉长的方向，大家共用
        for (int z = a; z < b; z++) { mx += order[z] % n; my += order[z] / n; } mx /= area; my /= area;
        for (int z = a; z < b; z++) { float x = order[z] % n - mx, y = order[z] / n - my; sxx += x * x; sxy += x * y; syy += y * y; }
        float th = .5f * atan2f(2 * sxy, sxx - syy), cs = cosf(th), sn = sinf(th), e1 = cs * cs * sxx + 2 * cs * sn * sxy + sn * sn * syy + area, e2 = sn * sn * sxx - 2 * cs * sn * sxy + cs * cs * syy + area, lg = powf(e1 / e2, .125f); lg = fminf(lg, 1.6f);
        P2 C[40]; for (int j = 0; j < g; j++) { float x = (float)H[j].x - mx, y = (float)H[j].y - my; C[j].x = (x * cs + y * sn) / lg; C[j].y = (y * cs - x * sn) * lg; }
        int jump = area > 3000 ? area / 3000 : 1; float R = (float)area / 3.1416f / g, pace = 2.2f;
        for (int t = 0; t <= (g > 1 ? 24 : 0); t++, pace *= .93f) {
            int last = t == (g > 1 ? 24 : 0), hit[40] = { 0 }, tot = 0; double cx[40] = { 0 }, cy[40] = { 0 };
            for (int z = a; z < b; z += last ? 1 : jump) {
                int i = order[z]; float x = i % n - mx, y = i / n - my, X = (x * cs + y * sn) / lg, Y = (y * cs - x * sn) * lg, best = 1e18f; int w = 0;
                for (int j = 0; j < g; j++) { float d = (X - C[j].x) * (X - C[j].x) + (Y - C[j].y) * (Y - C[j].y) - W[j]; if (d < best) { best = d; w = j; } }
                hit[w]++; tot++; if (last) { int q = count + w; ids[i * 2] = (uint8_t)q; ids[i * 2 + 1] = (uint8_t)(q >> 8); cx[w] += i % n + .5; cy[w] += i / n + .5; }
            }
            if (!last) for (int j = 0; j < g; j++) W[j] += (H[j].area / sum - (float)hit[j] / tot) * R * pace;
            else for (int j = 0; j < g; j++) {
                float *o = table + (count + j) * 16, m = hit[j] > 0 ? (float)hit[j] : 1; const float *h = H[j].o;
                o[0] = N[f].x; o[1] = N[f].y; o[2] = h[0]; o[3] = h[1]; o[4] = h[2]; o[5] = h[3]; o[6] = h[4]; o[7] = (float)hit[j] / (S * S); o[8] = h[5]; o[9] = 0; o[10] = h[6]; o[11] = h[7];
                o[12] = (float)cx[j] / m * px; o[13] = (float)cy[j] / m * px; o[14] = rnd(&r) * 6.283f; o[15] = (rnd(&r) < .5f ? -1.f : 1.f) / back;
            }
        }
        count += g;
    }
    table[0] = 15; table[1] = (float)count; table[2] = back;                                // 第 0 片：哪一种、几片、一个切割单位等于样本里几个像素
    // 外圈一道细亮边，暗的那几笔也看得清字形
    for (int i = 0; i < M; i++) dist[i] = lc[i] ? 1e12f : 0;
    relief_edt(dist, n);
    for (int i = 0; i < M; i++) if (lc[i]) { float rim = fmaxf(1.7f * S, 1.25f * dot_), q = (rim - sqrtf(dist[i])) / (rim * .6f); q = q < 0 ? 0 : q > 1 ? 1 : q; ids[i * 2 + 1] |= (uint8_t)((int)(q * 15 + .5f) << 4); }
    free(lab); free(stack); free(lc); free(lp); free(e0); free(zc); free(zp); free(dist); free(loc); free(wt); free(tmp); free(pe); free(se); free(seen); free(keep); free(in); free(raw); free(N); free(A); free(Z); free(T); free(Q); free(ln); free(H); free(start); free(order);
    return count;
}

// ---- 镶在金字上的 ----

/// 从一点顺着笔势往一头走，贴着笔心，窄了或者拐急了就停
static int stride_(const float *d, const float *c2, const float *s2, int n, float x, float y, float way, float least, P2 *out, int cap) {
    float a = .5f * atan2f(s2[(int)y * n + (int)x], c2[(int)y * n + (int)x]), dx = cosf(a) * way, dy = sinf(a) * way; const float ox = dx, oy = dy; int c = 0;
    while (c < cap) {
        x += dx; y += dy; if (x < 3 || y < 3 || x > n - 4 || y > n - 4) break;
        // 往旁边挪到最宽的地方
        float best = -1, at = 0; for (float o = -2.5f; o <= 2.5f; o += .5f) { float q = d[(int)(y + dx * o) * n + (int)(x - dy * o)] - fabsf(o) * .12f; if (q > best) { best = q; at = o; } }
        x -= dy * at * .5f; y += dx * at * .5f; if (d[(int)y * n + (int)x] < least) break;
        a = .5f * atan2f(s2[(int)y * n + (int)x], c2[(int)y * n + (int)x]); float ex = cosf(a), ey = sinf(a); if (ex * dx + ey * dy < 0) { ex = -ex; ey = -ey; }
        if (ex * dx + ey * dy < .9f || ex * ox + ey * oy < .84f) break;
        dx = dx * .7f + ex * .3f; dy = dy * .7f + ey * .3f; float l = 1 / hypotf(dx, dy); dx *= l; dy *= l; out[c].x = x; out[c++].y = y;
    }
    return c;
}

int32_t gem_set(const uint8_t *cov, int32_t n, float px, int32_t row, float *stones) {
    const int M = n * n; float *d = malloc(sizeof(float) * M), *c2 = calloc(M, sizeof(float)), *s2 = calloc(M, sizeof(float)), *t = malloc(sizeof(float) * M); int *lab = malloc(sizeof(int) * M), *st = malloc(sizeof(int) * M), count = 0;
    for (int i = 0; i < M; i++) d[i] = cov[i] > 127 ? 1e12f : 0;
    relief_edt(d, n); for (int i = 0; i < M; i++) d[i] = sqrtf(d[i]);
    const float med = median(d, n, 3); islands(cov, n, (int)(med * med * .8f), lab, st);
    if (!row) {
        // 找「点」：周围空得多的地方。独立的一点四面都空，笔画的一头空大半，交叉处空得少；一样空就挑靠上的
        int best = 0; float top = -1;
        for (int y = 3; y < n - 3; y++) for (int x = 3; x < n - 3; x++) {
            int i = y * n + x; float w = d[i]; if (lab[i] <= 0 || w < med * .85f) continue; int peak = 1;
            for (int v = -3; v <= 3 && peak; v++) for (int u = -3; u <= 3; u++) if (d[i + v * n + u] > w) { peak = 0; break; }
            if (!peak) continue; int out = 0;
            for (int j = 0; j < 48; j++) { float a = j * .1309f; int X = (int)(x + cosf(a) * w * 1.9f), Y = (int)(y + sinf(a) * w * 1.9f); out += X < 0 || Y < 0 || X >= n || Y >= n || cov[Y * n + X] <= 127; }
            float q = out / 48.f + 1.3f * (1 - (float)y / n) + .06f * fminf(w / med, 2); if (q > top) { top = q; best = i; }
        }
        if (best) { float *o = stones; o[0] = (best % n + .5f) * px; o[1] = (best / n + .5f) * px; o[2] = fmaxf(d[best], med) * 1.3f * px; o[3] = -1; o[4] = 1; o[5] = 0; o[6] = .215f; o[7] = 0; count = 1; }
    } else {
        for (int y = 1; y < n - 1; y++) for (int x = 1; x < n - 1; x++) { int i = y * n + x; if (d[i] < 1) continue; float gx = d[i + 1] - d[i - 1], gy = d[i + n] - d[i - n], g = gx * gx + gy * gy; if (g < .2f) continue; c2[i] = (gy * gy - gx * gx) / g; s2[i] = -2 * gx * gy / g; }
        relief_blur(c2, n, med * .55f, t); relief_blur(s2, n, med * .55f, t);
        P2 *a = malloc(sizeof(P2) * n * 2), *b = malloc(sizeof(P2) * n), *keep = malloc(sizeof(P2) * n * 2); int have = 0; float score = 0, half = 0; int many = 0, hop = (int)fmaxf(3, med * .5f);
        for (int y = 3; y < n - 3; y += hop) for (int x = 3; x < n - 3; x += hop) {
            int i = y * n + x; if (d[i] < med * .85f) continue;
            // 石头半宽取这里的六成多，两边都露出金来
            float hw = fminf(d[i] * .70f, med * 1.15f), hl = hw * 27 / 19, gap = hw * 6 / 19, least = hw * 1.18f;
            int p = stride_(d, c2, s2, n, x, y, -1, least, b, n - 1), q; for (int j = 0; j < p; j++) a[j] = b[p - 1 - j]; a[p].x = x; a[p].y = y; q = p + 1 + stride_(d, c2, s2, n, x, y, 1, least, a + p + 1, n - 1);
            int fit = (int)((q - hl * .6f + gap) / (2 * hl + gap)); if (fit > 5) fit = 5; if (fit < 2) continue;
            float v = fit * hw * (y > n / 2 ? 1.08f : 1.f); if (v > score) { score = v; half = hw; many = fit; have = q; memcpy(keep, a, sizeof(P2) * q); }
        }
        if (have) {
            // 走过的路抹顺，等距排开
            for (int r = 0; r < 40; r++) for (int j = 1; j < have - 1; j++) { keep[j].x = keep[j].x * .5f + (keep[j - 1].x + keep[j + 1].x) * .25f; keep[j].y = keep[j].y * .5f + (keep[j - 1].y + keep[j + 1].y) * .25f; }
            static const float seed[6] = { .57f, .93f, .21f, .43f, .15f, .81f }; float hl = half * 27 / 19, gap = half * 6 / 19, at = (have - (many * 2 * hl + (many - 1) * gap)) / 2 + hl;
            for (int j = 0; j < many; j++, at += 2 * hl + gap) {
                int u = (int)fmaxf(0, at - hl), v = (int)fminf(have - 1, at + hl), m = (int)fminf(have - 1, fmaxf(0, at)); float ex = keep[v].x - keep[u].x, ey = keep[v].y - keep[u].y, l = 1 / fmaxf(1e-3f, hypotf(ex, ey)); float *o = stones + count++ * 8;
                o[0] = ((keep[u].x + keep[v].x) / 4 + keep[m].x / 2 + .5f) * px; o[1] = ((keep[u].y + keep[v].y) / 4 + keep[m].y / 2 + .5f) * px; o[2] = half * px; o[3] = 27 / 19.f; o[4] = ex * l; o[5] = ey * l; o[6] = seed[j]; o[7] = 0;
            }
        }
        free(a); free(b); free(keep);
    }
    free(d); free(c2); free(s2); free(t); free(lab); free(st); return count;
}
