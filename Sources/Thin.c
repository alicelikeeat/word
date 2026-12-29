#include "Thin.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
typedef struct { float x, y; } P2;
static inline P2 sub(P2 a, P2 b) { return (P2){a.x - b.x, a.y - b.y}; }
static inline P2 add(P2 a, P2 b) { return (P2){a.x + b.x, a.y + b.y}; }
static inline P2 mul(P2 a, float k) { return (P2){a.x * k, a.y * k}; }
static inline float dot(P2 a, P2 b) { return a.x * b.x + a.y * b.y; }
static inline float cross(P2 a, P2 b) { return a.x * b.y - a.y * b.x; }
static inline float len(P2 a) { return hypotf(a.x, a.y); }
static inline P2 unit(P2 a) { float l = len(a); return l < 1e-9f ? a : mul(a, 1 / l); }
static inline float clampf(float v, float a, float b) { return v < a ? a : v > b ? b : v; }
static P2 at(const ThinSeg *s, float t) {
    if (!s->quad) return (P2){s->x0 + (s->x1 - s->x0) * t, s->y0 + (s->y1 - s->y0) * t};
    float u = 1 - t; return (P2){u*u*s->x0 + 2*t*u*s->cx + t*t*s->x1, u*u*s->y0 + 2*t*u*s->cy + t*t*s->y1};
}
static P2 dir(const ThinSeg *s, float t) {
    P2 d = s->quad ? (P2){(1-t)*(s->cx - s->x0) + t*(s->x1 - s->cx), (1-t)*(s->cy - s->y0) + t*(s->y1 - s->cy)} : (P2){s->x1 - s->x0, s->y1 - s->y0};
    if (len(d) < 1e-4f) d = (P2){s->x1 - s->x0, s->y1 - s->y0};
    return unit(d);
}
static float chord(const ThinSeg *s) { return hypotf(s->x1 - s->x0, s->y1 - s->y0); }

/// 太短的碎段并掉；长直边两头各加一个点，拐角处的微调不会带歪整条边
static int tidy(const ThinSeg *in, int n, ThinSeg *out, int cap) {
    ThinSeg *r = malloc(sizeof(ThinSeg) * (n + 1)); int m = 0, k = 0;
    for (int i = 0; i < n; i++) {
        ThinSeg s = in[i]; float L = chord(&s);
        if (L < .01f && !s.quad) continue;
        if (m && L < 1.2f) { r[m-1].x1 = s.x1; r[m-1].y1 = s.y1; continue; }
        if (m) { s.x0 = r[m-1].x1; s.y0 = r[m-1].y1; }
        r[m++] = s;
    }
    if (m < 2) { free(r); return 0; }
    r[0].x0 = r[m-1].x1; r[0].y0 = r[m-1].y1;
    for (int i = 0; i < m; i++) {
        ThinSeg s = r[i]; float L = chord(&s);
        if (k + 3 > cap) { free(r); return -1; }
        if (s.quad || L <= 90) { out[k++] = s; continue; }
        float q = fminf(45, L * .3f) / L; P2 a = at(&s, q), b = at(&s, 1 - q);
        out[k++] = (ThinSeg){s.x0, s.y0, 0, 0, a.x, a.y, 0}; out[k++] = (ThinSeg){a.x, a.y, 0, 0, b.x, b.y, 0}; out[k++] = (ThinSeg){b.x, b.y, 0, 0, s.x1, s.y1, 0};
    }
    free(r); return k;
}
/// 毛笔字的毛边抹平：按 3 个单位重新取样，拐角留着，两个拐角之间平滑，再用二次样条接起来
static int soften(const ThinSeg *in, int n, float rough, ThinSeg *out, int cap) {
    float T = 0; for (int i = 0; i < n; i++) { P2 a = at(&in[i], 0); for (int j = 1; j <= 8; j++) { P2 b = at(&in[i], j / 8.f); T += len(sub(b, a)); a = b; } }
    int m = (int)(T / 3); if (m < 16) return tidy(in, n, out, cap);
    P2 *p = malloc(sizeof(P2) * m * 2), *q = p + m; char *co = calloc(m, 1); float *an = calloc(m, sizeof(float)), step = T / m, go = 0, need = 0; int k = 0;
    for (int i = 0; i < n; i++) { P2 a = at(&in[i], 0); int z = in[i].quad ? 16 : 1; for (int j = 1; j <= z; j++) { P2 b = at(&in[i], (float)j / z); float l = len(sub(b, a)); while (k < m && need <= go + l) { p[k++] = l > 0 ? add(a, mul(sub(b, a), (need - go) / l)) : a; need += step; } go += l; a = b; } }
    while (k < m) { p[k] = p[k ? k-1 : 0]; k++; }
    int W = (int)(3 * rough / step + .5f); if (W < 3) W = 3; if (W > m / 6) W = m / 6 > 1 ? m / 6 : 1;
    #define AT(i) (((i) % m + m) % m)
    for (int i = 0; i < m; i++) an[i] = acosf(clampf(dot(unit(sub(p[i], p[AT(i-W)])), unit(sub(p[AT(i+W)], p[i]))), -1, 1));
    int first = -1; for (int i = 0; i < m; i++) { if (an[i] < 1.05f) continue; int top = 1; for (int j = 1; j <= W && top; j++) if (an[AT(i+j)] >= an[i] || an[AT(i-j)] > an[i]) top = 0; if (top) { co[i] = 1; if (first < 0) first = i; } }
    int H = (int)(3 * rough / step) + 1;
    for (int i = 0; i < m; i++) {
        if (co[i]) { q[i] = p[i]; continue; }
        P2 s = p[i]; float w = 1; P2 back = p[i], fwd = p[i]; int sb = 0, sf = 0;      // 碰到拐角就停；两边对称着取，端点不缩
        for (int j = 1; j <= H; j++) { if (!sb) { back = p[AT(i-j)]; if (co[AT(i-j)]) sb = 1; } else break; if (!sf) { fwd = p[AT(i+j)]; if (co[AT(i+j)]) sf = 1; } else break;
            float x = j * step / rough, g = expf(-x*x/2); s = add(s, mul(add(back, fwd), g)); w += 2 * g; if (sb || sf) break; }
        q[i] = mul(s, 1 / w);
    }
    // 控制点隔 12 到 26 个单位一个，弯处密、直处稀
    int start = first < 0 ? 0 : first, o = 0; P2 on = first < 0 ? mul(add(q[0], q[AT(-4)]), .5f) : q[start], begin = on; int last = start;
    for (int i = 1; i <= m; i++) {
        int a = AT(start + i), corner = co[a] || i == m, gap = start + i - last; float dist = gap * step;
        if (!corner && dist < 12) continue;
        if (!corner && dist < 26) { P2 d0 = sub(q[a], q[AT(a-gap)]), d1 = sub(q[AT(a+2)], q[AT(a-2)]); if (acosf(clampf(dot(unit(d0), unit(d1)), -1, 1)) < .10f) continue; }
        if (o + 2 > cap) { free(p); free(co); free(an); return -1; }
        P2 l = q[AT(last)];
        if (corner) { P2 e = (i == m && first < 0) ? begin : q[a]; if (last == start || co[AT(last)]) { P2 c = q[AT(last + gap/2)]; c = sub(mul(c, 2), mul(add(on, e), .5f)); out[o++] = (ThinSeg){on.x, on.y, c.x, c.y, e.x, e.y, 1}; } else out[o++] = (ThinSeg){on.x, on.y, l.x, l.y, e.x, e.y, 1}; on = e; }
        else if (last != start && !co[AT(last)]) { P2 e = mul(add(l, q[a]), .5f); out[o++] = (ThinSeg){on.x, on.y, l.x, l.y, e.x, e.y, 1}; on = e; }
        last = start + i;
    }
    free(p); free(co); free(an);
    if (o < 3) return tidy(in, n, out, cap);
    out[o-1].x1 = out[0].x0; out[o-1].y1 = out[0].y0; return o;
}
typedef struct { P2 t[3], n[3]; int k, m; } Geo;              // 一段的头、中、尾的走向和朝里的方向；取样点从 k 起共 m 个
typedef struct { float d0, d1; P2 t0, t2; } Side;

/// 按 d 把每条边往里挪，重新接上
static void move(const ThinSeg *S, const int *cnt, int nc, const Geo *G, const float *d, const float *slope, ThinSeg *out, Side *sd, P2 *J, char *smooth) {
    int o = 0;
    for (int c = 0; c < nc; o += cnt[c++]) {
        int n = cnt[c]; const ThinSeg *s = S + o; const Geo *g = G + o;
        for (int i = 0; i < n; i++) {
            int k = g[i].k, m = g[i].m; float a = clampf(slope[k], -.3f, .3f), b = clampf(slope[k+m-1], -.3f, .3f);
            sd[i] = (Side){d[k], d[k+m-1], unit(add(g[i].t[0], mul(g[i].n[0], a))), unit(add(g[i].t[2], mul(g[i].n[2], b)))};
        }
        for (int i = 0; i < n; i++) {
            int p = (i + n - 1) % n; P2 n1 = g[p].n[2], n2 = g[i].n[0], mv; float d1 = sd[p].d1, d2 = sd[i].d0, cr = cross(n1, n2), dt = dot(n1, n2);
            if (dt > .94f || fabsf(cr) < .2f) mv = mul(unit(add(n1, n2)), (d1 + d2) / 2);
            else {
                mv = (P2){(d1 * n2.y - d2 * n1.y) / cr, (n1.x * d2 - n2.x * d1) / cr};
                float lim = 2.2f * fmaxf(d1, d2), l = len(mv); if (l > lim && l > 0) mv = mul(mv, lim / l);
            }
            J[i] = (P2){s[i].x0 + mv.x, s[i].y0 + mv.y}; smooth[i] = dt > .94f;
        }
        for (int i = 0; i < n; i++) {
            int j = (i + 1) % n, p = (i + n - 1) % n; P2 p0 = J[i], p2 = J[j]; ThinSeg r = {p0.x, p0.y, 0, 0, p2.x, p2.y, s[i].quad};
            if (s[i].quad) {
                P2 t0 = sd[i].t0, t2 = sd[i].t2; if (smooth[i]) t0 = unit(add(t0, sd[p].t2)); if (smooth[j]) t2 = unit(add(t2, sd[j].t0));   // 接得顺的地方两边用同一条切线
                float cr = cross(t0, t2); P2 v = sub(p2, p0), q = {s[i].cx + (p0.x - s[i].x0 + p2.x - s[i].x1) / 2, s[i].cy + (p0.y - s[i].y0 + p2.y - s[i].y1) / 2};
                if (fabsf(cr) > .02f) { float u = cross(v, t2) / cr, w = cross(t0, v) / cr, L = len(v); if (u > .08f*L && u < 1.5f*L && w > .08f*L && w < 1.5f*L) q = add(p0, mul(t0, u)); }
                r.cx = q.x; r.cy = q.y;
            }
            out[o + i] = r;
        }
    }
}
static int cmpf(const void *a, const void *b) { float x = *(const float *)a, y = *(const float *)b; return (x > y) - (x < y); }
typedef struct { int seg, ia, ib, z; P2 u; float want; } Neck;

/// 半宽 h 削到多少。第一遍 a + b*h；第二遍（knee 大于 0）只收比 knee 宽的地方：笔画挤在一起留下的墨疙瘩
typedef struct { float a, b, knee; } Goal;
static inline float goal(float h, Goal g) { float v = g.knee > 0 ? (h > g.knee ? g.knee + g.b * (h - g.knee) : h) : g.a + g.b * h; return fminf(h, v); }

/// 返回量到的半宽中位数
static float core(const ThinSeg *full, const ThinSeg *ref, const int *cnt, int nc, int S, Goal gl, ThinSeg *thin) {
    float half = 0; int nn = 0;
    Geo *G = malloc(sizeof(Geo) * S); int N = 0; float area = 0;
    for (int i = 0; i < S; i++) {
        float L = chord(&full[i]); int m = (int)(L / 5) + 1; m = m < 2 ? 2 : m > 80 ? 80 : m; G[i].k = N; G[i].m = m; N += m;
        P2 p = at(&full[i], 0), q = at(&full[i], .5f), r = at(&full[i], 1); area += cross(p, q) + cross(q, r);
    }
    float sg = area < 0 ? -1 : 1;                                // 墨在走向的哪一侧
    // 一整块浮点数，分成几份用
    float *mem = calloc(N * 18 + 8, sizeof(float)), *M = mem;
    #define PART(name) float *name = M; M += N
    PART(X); PART(Y); PART(NX); PART(NY); PART(r); PART(ds); PART(e); PART(lo); PART(h); PART(d); PART(slope); PART(want); PART(face); PART(back); PART(tmp); PART(extra); PART(u); PART(w);
    int *opp = malloc(sizeof(int) * N); int *run = malloc(sizeof(int) * (N + S * 2 + 8)), *runAt = malloc(sizeof(int) * (S + nc + 2)), nr = 0; runAt[0] = 0;
    float *R = malloc(sizeof(float) * (N + 8));                   // 每个取样点在自己那一笔里走了多远，跟 run 对齐
    Side *sd = malloc(sizeof(Side) * S); P2 *J = malloc(sizeof(P2) * S); char *sm = malloc(S); Neck *neck = malloc(sizeof(Neck) * S);
    for (int i = 0; i < S; i++) {
        for (int z = 0; z < 3; z++) { P2 t = dir(&full[i], z * .5f); G[i].t[z] = t; G[i].n[z] = (P2){-t.y * sg, t.x * sg}; }
        for (int j = 0; j < G[i].m; j++) { float t = (j + .5f) / G[i].m; P2 p = at(&full[i], t), q = dir(&full[i], t); int k = G[i].k + j; X[k] = p.x; Y[k] = p.y; NX[k] = -q.y * sg; NY[k] = q.x * sg; }
    }
    // 第二遍：第一遍里翻了面的碎段不算数，也不当对岸
    char *dead = calloc(N, 1);
    if (ref) for (int i = 0; i < S; i++) if (dot(dir(&full[i], .5f), dir(&ref[i], .5f)) < .5f) for (int j = 0; j < G[i].m; j++) { dead[G[i].k + j] = 1; }
    float *BX = malloc(sizeof(float) * N * 2), *BY = BX + N;
    // 每个点往里能放下多大的圆，和圆碰到的对岸
    // 半径最多量到 most，所以只用看 2*most 以内的点；分格子，从近的一圈圈往外找，圈子比已经找到的圆还大就停
    float most = ref ? 60 : 150, x0 = 1e9f, y0 = 1e9f, x1 = -1e9f, y1 = -1e9f; float C = 40;
    for (int i = 0; i < N; i++) { x0 = fminf(x0, X[i]); y0 = fminf(y0, Y[i]); x1 = fmaxf(x1, X[i]); y1 = fmaxf(y1, Y[i]); }
    C = fmaxf(C, fmaxf(x1 - x0, y1 - y0) / 500);
    int gw = (int)((x1 - x0) / C) + 1, gh = (int)((y1 - y0) / C) + 1, *head = calloc((size_t)gw * (size_t)gh + 1, sizeof(int)), *at_ = malloc(sizeof(int) * N), *cell = malloc(sizeof(int) * N);
    for (int i = 0; i < N; i++) { cell[i] = (int)((Y[i] - y0) / C) * gw + (int)((X[i] - x0) / C); head[cell[i] + 1]++; }
    for (int i = 0; i < gw * gh; i++) head[i+1] += head[i];
    { int *fill = malloc(sizeof(int) * (size_t)gw * (size_t)gh); memcpy(fill, head, sizeof(int) * (size_t)gw * (size_t)gh); for (int i = 0; i < N; i++) at_[fill[cell[i]]++] = i; free(fill); }
    for (int i = 0; i < N; i++) { BX[i] = X[at_[i]]; BY[i] = Y[at_[i]]; }
    for (int i = 0; i < N; i++) {
        if (dead[i]) { r[i] = 0; opp[i] = i; continue; }
        float px = X[i], py = Y[i], nx = NX[i], ny = NY[i], best = 1 / most; int bj = i, gx = cell[i] % gw, gy = cell[i] / gw;
        for (int ring = 0; (ring - 1) * C * best < 2; ring++) {
            if (gx - ring < 0 && gy - ring < 0 && gx + ring >= gw && gy + ring >= gh) break;
            for (int yy = gy - ring; yy <= gy + ring; yy++) {
                if (yy < 0 || yy >= gh) continue;
                int edge = yy == gy - ring || yy == gy + ring;
                for (int part = 0; part < (edge || !ring ? 1 : 2); part++) {
                    int a0 = edge ? gx - ring : part ? gx + ring : gx - ring, a1 = edge ? gx + ring : a0; if (a0 < 0) a0 = 0; if (a1 >= gw) a1 = gw - 1; if (a0 > a1) continue;
                    if (!edge && (part ? gx + ring >= gw : gx - ring < 0)) continue;
                    int k0 = head[yy * gw + a0], k1 = head[yy * gw + a1 + 1];
                    for (int k = k0; k < k1; k++) { float vx = BX[k] - px, vy = BY[k] - py, g = vx*nx + vy*ny; if (g <= .01f) continue;
                        float q = vx*vx + vy*vy + 1e-6f; if (2 * g > best * q) { int o = at_[k]; if (dead[o]) continue;
                            best = 2 * g / q; bj = o; } }
                }
            }
        }
        r[i] = 1 / best; opp[i] = bj;
        if (ref && (NX[i]*NX[bj] + NY[i]*NY[bj] > -.1f || r[i] >= most)) r[i] = 0;
    }
    free(head); free(at_); free(cell); free(BX);
    for (int c = 0, f = 0; c < nc; f += cnt[c++]) {
        int n = cnt[c], k0 = G[f].k, m = G[f+n-1].k + G[f+n-1].m - k0; float T = 0;
        for (int i = 0; i < m; i++) { int j = k0 + (i + 1) % m; ds[k0+i] = hypotf(X[j] - X[k0+i], Y[j] - Y[k0+i]); T += ds[k0+i]; e[k0+i] = r[k0+i]; }
        for (int q = 0; q < 2 * m; q++) { int i = q % m, j = (i + 1) % m; float v = e[k0+i] - .32f * ds[k0+i]; if (v > e[k0+j]) e[k0+j] = v; }     // 拐角处的宽度从旁边借，尖梢不借
        for (int q = 2 * m; q > 0; q--) { int j = q % m, i = (j + m - 1) % m; float v = e[k0+j] - .32f * ds[k0+i]; if (v > e[k0+i]) e[k0+i] = v; }
        for (int pass = 0; pass < 2; pass++) for (int i = 0; i < m; i++) {                 // 笔画相接处鼓出来的抹平
            float *src = pass ? lo : e, w0 = fminf(e[k0+i] * 1.1f, T / 8), v = src[k0+i], D = 0;
            for (int q = i, z = 0; z < m; z++) { D += ds[k0+q]; if (D > w0) break; q = (q + 1) % m; v = pass ? fmaxf(v, src[k0+q]) : fminf(v, src[k0+q]); }
            D = 0; for (int q = i, z = 0; z < m; z++) { q = (q + m - 1) % m; D += ds[k0+q]; if (D > w0) break; v = pass ? fmaxf(v, src[k0+q]) : fminf(v, src[k0+q]); }
            (pass ? tmp : lo)[pass ? 0 : k0+i] = v; if (pass) u[k0+i] = v;
        }
        for (int i = 0; i < m; i++) e[k0+i] = fminf(e[k0+i], u[k0+i]);
        // 一笔的一边：两个拐角之间
        float *turn = malloc(sizeof(float) * n); int first = -1;
        for (int j = 0; j < n; j++) { turn[j] = acosf(clampf(dot(G[f + (j+n-1)%n].t[2], G[f+j].t[0]), -1, 1)) * 57.29578f; if (turn[j] > 22 && first < 0) first = j; }
        for (int st = first < 0 ? 0 : first, done = 0; done < n; ) {
            int at0 = runAt[nr], q = at0, j = st, cntj = 0; float U = 0;
            do { for (int i = 0; i < G[f+j].m; i++) { int k = G[f+j].k + i; run[q] = k; R[q] = U; U += ds[k]; q++; } j = (j + 1) % n; cntj++; } while (done + cntj < n && !(turn[j] > 22));
            U = R[q-1] + 1e-6f; int L = q - at0; for (int i = 0; i < L; i++) { tmp[i] = e[run[at0+i]]; w[i] = 1; }
            if (first >= 0) {                                       // 直角附近量不准，少算；尖梢照实
                float *so = malloc(sizeof(float) * L); memcpy(so, tmp, sizeof(float) * L); qsort(so, L, sizeof(float), cmpf); float md = (L % 2 ? so[L/2] : (so[L/2-1] + so[L/2]) / 2) * 1.3f; free(so);
                for (int i = 0; i < L; i++) { float x = R[at0+i]; if ((turn[st] < 100 && x < fminf(md, U*.3f)) || (turn[j] < 100 && U - x < fminf(md, U*.3f))) w[i] = .02f; }
            }
            for (int i = 0; i < L; i++) { float A = 0, B = 0; for (int s = 1; s >= -1; s -= 2) for (int z = s > 0 ? i : i - 1; z >= 0 && z < L; z += s) { float x = (R[at0+z] - R[at0+i]) / 28; if (fabsf(x) > 3) break; float g = expf(-x*x) * w[z]; A += g * tmp[z]; B += g; } h[run[at0+i]] = A / B; }
            runAt[++nr] = q; st = j; done += cntj;
        }
        free(turn);
    }
    memcpy(tmp, h, sizeof(float) * N); qsort(tmp, N, sizeof(float), cmpf); half = tmp[N/2];
    for (int i = 0; i < N; i++) {
        d[i] = dead[i] ? 0 : fmaxf(h[i] - goal(h[i], gl), 0); int j = opp[i]; float m = fmaxf(fminf(h[i], r[i]), 1e-3f);
        want[i] = ((X[j]-X[i])*NX[i] + (Y[j]-Y[i])*NY[i]) * (goal(m, gl) / m);
        face[i] = NX[i]*NX[j] + NY[i]*NY[j] < -.35f;                 // 只管真正隔着墨相对的两岸
    }
    // 内拐角：两笔相接最窄的那一处，也不许断
    for (int c = 0, f = 0; c < nc; f += cnt[c++]) for (int j = 0; j < cnt[c]; j++) {
        int p = f + (j + cnt[c] - 1) % cnt[c], s = f + j; P2 n1 = G[p].n[2], n2 = G[s].n[0];
        if (dot(n1, n2) >= .9f || cross(G[p].t[2], G[s].t[0]) * sg >= 0) continue;
        P2 bi = unit(add(n1, n2)); float bl = 70; int z = -1; float vx = full[s].x0, vy = full[s].y0;
        for (int i = 0; i < N; i++) { float x = X[i]-vx, y = Y[i]-vy, l = hypotf(x, y) + 1e-9f; if (l < bl && (x*bi.x + y*bi.y) > .15f*l && (x*NX[i] + y*NY[i]) < -.15f*l) { bl = l; z = i; } }
        if (z < 0) continue;
        float g = h[z] > 0 ? h[z] : 1;
        neck[nn++] = (Neck){s, G[p].k + G[p].m - 1, G[s].k, z, {(X[z]-vx)/bl, (Y[z]-vy)/bl}, bl * (goal(g, gl) / g)};
    }
    for (int it = 0; ; it++) {
        for (int q = 0; q < nr; q++) { int s = runAt[q], L = runAt[q+1] - s; int ok = L > 2 && R[s+L-1] > 12;
            for (int i = 0; i < L; i++) { int k = run[s+i];
                if (!ok) { slope[k] = 0; continue; } int A = i ? i-1 : 0, B = i < L-1 ? i+1 : L-1; float x = R[s+B] - R[s+A]; slope[k] = x > 1e-6f ? (d[run[s+B]] - d[run[s+A]]) / x : 0; } }
        move(full, cnt, nc, G, d, slope, thin, sd, J, sm);
        if (it == 6) break;
        float worst = 0;
        for (int i = 0; i < S; i++) for (int j = 0; j < G[i].m; j++) { P2 p = at(&thin[i], (j + .5f) / G[i].m); lo[G[i].k+j] = p.x; e[G[i].k+j] = p.y; }     // lo、e 用完了，借来放新位置
        memset(extra, 0, sizeof(float) * N);
        for (int i = 0; i < nn; i++) { Neck *K = neck + i; float lk = K->want * .42f - ((lo[K->z] - thin[K->seg].x0) * K->u.x + (e[K->z] - thin[K->seg].y0) * K->u.y); if (lk > .2f) { worst = fmaxf(worst, lk * 1.2f); int q[3] = {K->ia, K->ib, K->z}; for (int z = 0; z < 3; z++) extra[q[z]] = fmaxf(extra[q[z]], lk * .6f); } }
        for (int i = 0; i < N; i++) back[i] = extra[i];
        for (int i = 0; i < N; i++) { if (!face[i]) continue; int j = opp[i]; float lk = want[i] * .85f - ((lo[j] - lo[i]) * NX[i] + (e[j] - e[i]) * NY[i]); if (lk <= 0) continue;     // 削过头、两岸要碰上的地方退回来一点
            worst = fmaxf(worst, lk); back[i] = fmaxf(back[i], lk * .55f); back[j] = fmaxf(back[j], lk * .55f); }
        if (worst < .4f) break;
        for (int q = 0; q < nr; q++) { int s = runAt[q], L = runAt[q+1] - s;
            for (int i = 0; i < L; i++) { float v = 0; for (int dr = 1; dr >= -1; dr -= 2) for (int z = i; z >= 0 && z < L; z += dr) { float x = (R[s+z] - R[s+i]) / 7; if (fabsf(x) > 3) break; float g = back[run[s+z]]; if (g > v) v = fmaxf(v, g * expf(-x*x)); } tmp[i] = v * .9f; }
            for (int i = 0; i < L; i++) d[run[s+i]] = fmaxf(d[run[s+i]] - tmp[i], 0); }
    }
    free(G); free(mem); free(opp); free(run); free(runAt); free(R); free(sd); free(J); free(sm); free(neck); free(dead);
    return half;
}

/// 笔画头上的短边削过头会翻个面，变成一根小刺：翻了面的短边收成一点
static void blunt(const ThinSeg *full, const int *cnt, int nc, ThinSeg *t) {
    for (int c = 0, f = 0; c < nc; f += cnt[c++]) {
        int n = cnt[c]; const ThinSeg *F = full + f; ThinSeg *T = t + f;
        for (int it = 0, hit = 1; it < 6 && hit; it++) {
            hit = 0;
            for (int j = 0; j < n; j++) {
                float fx = F[j].x1 - F[j].x0, fy = F[j].y1 - F[j].y0, x = T[j].x1 - T[j].x0, y = T[j].y1 - T[j].y0;
                if (fx*fx + fy*fy > 8100 || fx*x + fy*y >= 0 || x*x + y*y < 1e-4f) continue;
                int p = (j + n - 1) % n, q = (j + 1) % n; float mx = (T[j].x0 + T[j].x1) / 2, my = (T[j].y0 + T[j].y1) / 2; hit = 1;
                T[j].x0 = T[j].x1 = T[j].cx = T[p].x1 = T[q].x0 = mx; T[j].y0 = T[j].y1 = T[j].cy = T[p].y1 = T[q].y0 = my;
            }
        }
        // 控制点跑到两头外面去的，拉回来
        for (int j = 0; j < n; j++) if (T[j].quad) {
            float fx = F[j].x1 - F[j].x0, fy = F[j].y1 - F[j].y0, lf = fx*fx + fy*fy + 1e-6f, x = T[j].x1 - T[j].x0, y = T[j].y1 - T[j].y0, k = sqrtf((x*x + y*y) / lf);
            float mx = (T[j].x0 + T[j].x1) / 2, my = (T[j].y0 + T[j].y1) / 2, far = hypotf(F[j].cx - (F[j].x0 + F[j].x1) / 2, F[j].cy - (F[j].y0 + F[j].y1) / 2) * fmaxf(k, .1f) * 1.6f + 2, dx = T[j].cx - mx, dy = T[j].cy - my, l = hypotf(dx, dy);
            if (l > far) { T[j].cx = mx + dx * far / l; T[j].cy = my + dy * far / l; }
        }
    }
}

/// 削过头的地方，轮廓自己打个小结，翻了面的小圈会被涂成黑三角。找到结口，把整圈收成一个点
static void unknot(const int *cnt, int nc, ThinSeg *t) {
    for (int c = 0, f = 0; c < nc; f += cnt[c++]) {
        int n = cnt[c]; ThinSeg *T = t + f; float ring = 0;
        for (int i = 0; i < n; i++) ring += T[i].x0 * T[i].y1 - T[i].x1 * T[i].y0;
        for (int i = 0; i < n; i++) {
            P2 a = {T[i].x0, T[i].y0}, d = {T[i].x1 - a.x, T[i].y1 - a.y}; float way = 0;
            for (int s = 2; s <= 16 && s < n - 2; s++) {
                int j = (i + s) % n; way += s > 2 ? chord(&T[(i + s - 1) % n]) : chord(&T[(i + 1) % n]); if (way > 260) break;
                P2 b = {T[j].x0, T[j].y0}, e = {T[j].x1 - b.x, T[j].y1 - b.y}, w = sub(b, a); float k = cross(d, e);
                if (fabsf(k) < 1e-3f) continue;
                float u = cross(w, e) / k, v = cross(w, d) / k; if (u < 0 || u > 1 || v < 0 || v > 1) continue;
                P2 p = add(a, mul(d, u)), last = {T[i].x1, T[i].y1}; float area = 0;
                for (int q = 1; q < s; q++) { ThinSeg *g = &T[(i + q) % n]; P2 z = {g->x1, g->y1}; area += cross(sub(last, p), sub(z, p)); last = z; }
                way += len(sub((P2){T[i].x1, T[i].y1}, p)) + len(sub(b, p));
                if (area * ring >= 0 || fabsf(area) * 6.3f < .3f * way * way) { way -= len(sub((P2){T[i].x1, T[i].y1}, p)) + len(sub(b, p)); continue; }   // 细长的是笔尖，留着
                T[i].x1 = p.x; T[i].y1 = p.y; T[j].x0 = p.x; T[j].y0 = p.y;
                for (int q = 1; q < s; q++) { ThinSeg *g = &T[(i + q) % n]; g->x0 = g->x1 = g->cx = p.x; g->y0 = g->y1 = g->cy = p.y; }
                // 长弯边只截短，不拉直：拉直了，一整笔就又胖回去
                if (T[i].quad) { T[i].cx = T[i].x0 + (T[i].cx - T[i].x0) * u; T[i].cy = T[i].y0 + (T[i].cy - T[i].y0) * u; }
                if (T[j].quad) { T[j].cx += (T[j].x1 - T[j].cx) * v; T[j].cy += (T[j].y1 - T[j].cy) * v; }
                break;
            }
        }
    }
}

int thin_glyph(const ThinSeg *in, const int *counts, int contours, float a, float b, float rough, ThinSeg *full, ThinSeg *thin, int *cnt, int cap, float *half) {
    int S = 0, nc = 0, o = 0; if (half) *half = 0;
    if (contours < 1) return 0;
    float ink = 0, *ar = calloc(contours, sizeof(float));
    for (int c = 0, q = 0; c < contours; q += counts[c++]) { for (int i = q; i < q + counts[c]; i++) { P2 x = at(&in[i], 0), y = at(&in[i], .5f), z = at(&in[i], 1); ar[c] += (cross(x, y) + cross(y, z)) / 2; } ink += ar[c]; }
    for (int c = 0; c < contours; c++) {
        // 飞白里的小洞和溅出来的墨点，削细以后只会变成一个个小圈，去掉
        if (rough > 0) { float v = ink < 0 ? -ar[c] : ar[c]; if (v > -900 && v < 160) { o += counts[c]; continue; } }
        int k = rough > 0 ? soften(in + o, counts[c], rough, full + S, cap - S) : tidy(in + o, counts[c], full + S, cap - S); o += counts[c]; if (k < 0) { free(ar); return -1; } if (k) { cnt[nc++] = k; S += k; } }
    free(ar); if (!S) return 0;
    float m = core(full, NULL, cnt, nc, S, (Goal){a, b, 0}, thin); if (half) *half = m;
    blunt(full, cnt, nc, thin);
    // 笔画挤在一起的地方会留下墨疙瘩，再收两遍；收出毛病的接头就用上一遍的
    ThinSeg *t = malloc(sizeof(ThinSeg) * S);
    for (int i = 0; i < 3; i++) {
        memcpy(t, thin, sizeof(ThinSeg) * S); core(t, full, cnt, nc, S, (Goal){0, .25f, 1.35f * (a + b * m)}, thin);
        for (int c = 0, f = 0; c < nc; f += cnt[c++]) {
            int n = cnt[c]; ThinSeg *A = t + f, *B = thin + f;           // A 是上一遍，B 是这一遍；哪个接头挪得离谱，那个接头就不挪
            for (int j = 0; j < n; j++) { int q = (j + 1) % n; float x = B[q].x0 - A[q].x0, y = B[q].y0 - A[q].y0; if (!(x*x + y*y < 676)) { B[q].x0 = A[q].x0; B[q].y0 = A[q].y0; B[j].x1 = A[j].x1; B[j].y1 = A[j].y1; } }
            for (int j = 0; j < n; j++) if (B[j].quad) { float mx = (B[j].x0 - A[j].x0 + B[j].x1 - A[j].x1) / 2, my = (B[j].y0 - A[j].y0 + B[j].y1 - A[j].y1) / 2, x = B[j].cx - A[j].cx - mx, y = B[j].cy - A[j].cy - my; if (!(x*x + y*y < 100)) { B[j].cx = A[j].cx + mx; B[j].cy = A[j].cy + my; } }
        }
        blunt(full, cnt, nc, thin);
    }
    free(t); unknot(cnt, nc, thin); return S;
}
