#include <metal_stdlib>
using namespace metal;

// 纸、绢、漆都是博物馆实物的照片，颜色按照片里的样子直接画，不另外打光。
// 字按那种材料的工艺落上去：墨顺着纤维咬边，泥金有厚有薄，螺钿一片片拼。
// 一共就画一遍：先铺卷子，再放字。没有东西在动就不画。

struct Inst {
    float2 from, to, uv;                 // 字心的位置，从那一卷的右上角量起
    float page, cell, span, ink;         // 字格在贴图里多大、在纸上多大
    float t0, dur, a0, a1;
    float row, born, seed, dry;          // 第几卷、什么时候落笔、这个字自己的编号、毛笔干到几分（-1 不是毛笔字）
};
// ink：0 书，1 你写的，2 题目，3 AI 新写的，4 退回的改动，5 还没上屏的拼音

// u[0] 视图宽高、缩放、每点多少像素；u[1] 时间、AI 扫光（-1 是没有）、远看几分、一共几卷
// u[2] 光、夜里、几块圈选；u[3] 字模每点多少像素、每卷多高、卷与卷隔多远、键盘把印章抬高了多少
// u[4..6] 圈选；u[7...] 卷子，三格一卷：右上角在屏幕哪里、多长、画从哪里开始；
// 材料、远山到哪里为止、是哪种样子（0 手卷 1 白页 2 磁青经 3 线装书）、往下翻了多少；第一条栏线、栏宽、栏画到哪里、右边多铺多少纸
constant int SEL = 4, ROW = 7, EACH = 3, ST = 5;
constant float PXPT = 2.975, DRY = 5.;                                  // 照片里 2600 像素 = 画心 874 点

static float hash1(float x) { return fract(abs(sin(x * 127.1 + 3.7)) * 437.585453); }
static float hash2(float2 p) { float3 q = fract(float3(p.x, p.y, p.x) * .1031); q += dot(q, float3(q.y, q.z, q.x) + 33.33); return fract((q.x + q.y) * q.z); }
static float vnoise(float2 p) {                                         // 大约 -1 到 1
    float2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    float a = mix(hash2(i), hash2(i + float2(1, 0)), f.x), b = mix(hash2(i + float2(0, 1)), hash2(i + float2(1, 1)), f.x);
    return (a + (b - a) * f.y) * 2. - 1.;
}

// 照片本身：rgb 是颜色，w 是纤维的高低，大约 -3 到 3
static float4 photo(texture2d_array<float> t, int mat, float2 lp, float row, constant float4 *u) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::repeat);
    float lod = max(0., -log2(u[0].z * u[0].w / PXPT));
    float2 uv = (lp + float2(hash1(row) * 516., hash1(row + 9.) * 688.)) * PXPT / float2(1536., 2048.);
    float4 c = t.sample(s, uv, uint(mat), level(lod));
    c.w = (c.w * 255. - 128.) / 42. * exp2(-lod); return c;
}
static float night(constant float4 *u, constant float4 *q) { return q[3].w > .5 ? 1. : mix(1., .74, u[2].z); }

// ---- 字 ----

struct V { float4 pos [[position]]; float2 uv; float2 lp; float page; float alpha; float wet; float seed; float scale; float span; float cell; float dry; float row; int ink [[flat]]; int mat [[flat]]; };

vertex V glyphV(uint vid [[vertex_id]], uint iid [[instance_id]], const device Inst *inst [[buffer(0)]], constant float4 *u [[buffer(1)]]) {
    Inst g = inst[iid];
    float k = u[0].z, now = u[1].x;
    float t = g.dur <= 0 ? 1 : clamp((now - g.t0) / g.dur, 0., 1.), e = 1 - pow(1 - t, 3.);
    float s = g.a0 < g.a1 ? mix(.92, 1., e) : 1., a = mix(g.a0, g.a1, e);
    int ink = int(g.ink + .5), r = ROW + int(g.row + .5) * EACH;
    if (ink == 2 && u[r + 1].z != 1) a *= 1 - u[1].z;                   // 远看时题目写在题签上；白页的题目够大，不用题签
    float2 c = float2(vid & 1, vid >> 1), lp = mix(g.from, g.to, e) + (c - .5) * g.span * s, p = u[r].xy + (lp - float2(0, u[r + 1].w)) * k;
    V o;
    o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1);
    o.uv = g.uv + c * g.cell; o.lp = lp; o.page = g.page; o.alpha = a; o.seed = g.seed; o.span = g.span; o.cell = g.cell; o.dry = g.dry; o.row = g.row;
    o.scale = k * s * u[0].w / (g.cell * 2048. / g.span);               // 屏幕像素比字模像素
    o.wet = g.born < 0 ? 0 : 1 - smoothstep(.15, 1., (now - g.born) / DRY);
    o.ink = ink; o.mat = int(u[r + 1].x + .5);
    return o;
}

constant float3 SHELL[8] = { float3(.63, .58, .47), float3(.78, .75, .66), float3(.66, .72, .60), float3(.80, .68, .64),
                             float3(.58, .64, .62), float3(.86, .84, .74), float3(.70, .66, .50), float3(.62, .74, .70) };

fragment float4 glyphF(V i [[stage_in]], texture2d_array<float> gly [[texture(0)]], texture2d_array<float> tex [[texture(2)]],
                       constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constant float4 *q = m + i.mat * ST;
    int kind = int(q[0].w + .5); uint pg = uint(i.page + .5);
    float lb = max(0., -log2(i.scale)), near = smoothstep(.45, .85, u[0].z * u[0].w / 3.);
    float2 uv = i.uv;
    if (i.dry >= 0) {                                                   // 手写的字，同一个字每次都差一点点
        float cell = i.cell * 2048.; float2 q = uv * 2048. / cell * 3.2 + i.seed * float2(1.7, 2.3);
        uv += float2(vnoise(q), vnoise(q + 31.7)) * cell * .010 / 2048.;
    }
    float2 two = gly.sample(s, uv, pg, level(lb)).xy; float cov = two.x, a = gly.sample(s, uv, pg, level(max(.55, lb))).x;
    float inner = gly.sample(s, uv, pg, level(max(2.4, lb + 1.))).x;
    float4 pap = photo(tex, i.mat, i.lp, i.row, u); float fb = pap.w * near; float3 rel = pap.rgb / max(q[0].rgb, float3(.02));
    bool mine = i.ink == 1 || i.ink == 5 || i.ink == 4, ai = i.ink == 3; float2 px = i.lp * PXPT;
    float3 tone = ai ? q[3].rgb : mine ? q[2].rgb : q[1].rgb, col; float depth = q[1].w;

    if (kind == 1 && !ai) {                                             // 泥金：厚处亮，薄处透出纸色；自己写的用泥银
        float e = saturate((a - .5 + .14 * fb * a * (1 - a) * 4.) / .44 + .5);
        float2 tilt = u[2].xy - float2(-.55, -.83); float grit = vnoise(px / 2.2);
        float th = inner * .55 + .34 + .15 * vnoise(px / 20.) + .10 * vnoise(px / 7.) + .06 * grit + (tilt.x + tilt.y) * (.35 + .5 * vnoise(px / 11. + 7.));
        th = saturate(mix(.62, th, near) + i.wet * .30);
        float3 lo = mine ? float3(.471, .475, .478) : float3(.541, .482, .353), md = mine ? float3(.620, .624, .620) : float3(.690, .620, .467), hi = mine ? float3(.769, .773, .761) : float3(.808, .729, .573);
        col = th < .5 ? mix(lo, md, th * 2.) : mix(md, hi, (th - .5) * 2.);
        col += max(0., th - .9) * float3(.9, .72, .42);
        a = mix(cov, e, near) * saturate(.84 + .30 * th);
    } else if (kind == 3 && !ai) {                                      // 螺钿：贝壳切成小片，一片片拼进笔画里
        float cell = 16.; float2 g = px / cell, c0 = floor(g); float d1 = 9., d2 = 9., id = 0.;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            float2 c = c0 + float2(x, y), o = c + float2(hash2(c), hash2(c + 41.)) * .9 + .05; float d = length(g - o);
            if (d < d1) { d2 = d1; d1 = d; id = hash2(c + 7.); } else if (d < d2) { d2 = d; }
        }
        float seam = mix(1., saturate((d2 - d1) * cell / 2.4), near); float2 tilt = u[2].xy - float2(-.55, -.83);
        float ph = fract(id * 7.31 + (tilt.x + tilt.y * .7) * 1.2) * 8.; int k0 = int(ph) & 7;
        col = mix(SHELL[k0], SHELL[(k0 + 1) & 7], smoothstep(.7, 1., fract(ph))) * (1. + .10 * vnoise(px / 9.));
        if (mine) col *= float3(1.04, .90, .70);                        // 自己写的偏金
        a = mix(cov, saturate((a - .5) / .34 + .5), near) * (.30 + .70 * seam);
    } else {                                                            // 墨、朱砂：顺着纤维的高低咬边
        float bite = kind == 4 ? .05 : i.ink == 2 ? .16 : .11;
        float e = saturate((a - .5 + bite * fb * .5 * a * (1 - a) * 4.) / .42 + .5);
        float d = depth * (1. + .05 * vnoise(px / 26.)) * (1. - .08 * (1. - inner));
        if (kind == 2) d *= .96 + .05 * clamp(fb, -2., 1.);             // 绢：墨留在丝线高处
        a = mix(cov, e, near) * d; col = tone * (.65 + .35 * rel);
    }
    if (i.dry > 0 && kind != 3) {                                       // 毛笔：越写越枯。毛一根根干掉，露出纸；字小的只变淡，不断开。螺钿是拼的，没有枯笔
        float grain = clamp(fb, -2., 2.) * .13 + vnoise(px / 1.7) * .05;
        float keep = smoothstep(i.dry - .13, i.dry + .13, two.y + grain * (.35 + i.dry));
        a *= mix(1., keep, saturate(i.dry * 9.) * near);
        if (kind != 1 && kind != 3) a *= 1. - i.dry * (1.2 - two.y) * mix(1.5, .34, smoothstep(50., 110., i.span));
    }
    float shine = 0;
    if (i.wet > .001 && near > 0) {                                     // 刚写下：水还鼓着，迎光的一边亮一线
        float2 o = float2(3.5, 4.5) / 2048.; float w = i.wet * near;
        float up = gly.sample(s, uv - o, pg, level(1.6)).x, dn = gly.sample(s, uv + o, pg, level(1.6)).x;
        if (kind != 1 && kind != 3) col *= 1 - .42 * w;
        shine = saturate(dn - up) * w * .20 * cov;
    }
    if (i.ink == 5) a *= .55;
    if (i.ink == 4) a *= .5;
    float4 page = u[ROW + int(i.row + .5) * EACH + 1]; float y = i.lp.y - page.w;          // 翻出这一卷上下边的不画
    if (page.z == 1) a *= 1 - (1 - u[1].z) * smoothstep(744., 784., y + u[3].w);      // 白页的字到了印章那里就淡进纸里，不压着印章；键盘起来，印章抬高多少它也抬高多少
    a = saturate(a) * i.alpha * step(0., y) * step(y, u[3].y); shine *= step(0., y) * step(y, u[3].y); float n = night(u, q);
    return float4(col * n * a + shine * i.alpha, a);
}

// ---- 卷子 ----

struct B { float4 pos [[position]]; float2 p; };
vertex B paperV(uint vid [[vertex_id]], constant float4 *u [[buffer(1)]]) {
    float2 c = float2((vid << 1) & 2, vid & 2);
    B o; o.pos = float4(c * float2(2, -2) + float2(-1, 1), 0, 1); o.p = c * u[0].xy; return o;
}

static float box(float2 p, float4 r, float rad) {
    float2 h = r.zw * .5; float2 q = abs(p - r.xy - h) - h + rad;
    return length(max(q, float2(0.))) + min(max(q.x, q.y), 0.) - rad;
}

// 画：正文后面那一幅山水，和正文下面的一条远山。都是原画的墨色深浅
static float scene(float2 lp, constant float4 *r, texture2d_array<float> land, texture2d_array<float> hill, constant float4 *u) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float lod = max(0., -log2(u[0].z * u[0].w / PXPT)), d = -lp.x, o = 0.;
    float2 a = float2(1. - (d - r[0].w) * PXPT / 2788., lp.y / 874.);
    if (a.x > 0 && a.x < 1) o = land.sample(s, a, 0, level(lod)).x;
    if (d < r[1].y && lp.y > 556 && lp.y < 740) {
        float n = floor(d / 900.), x = (d - n * 900.) * PXPT / 1728.; float2 b = float2(1. - x, (lp.y - 560.) * PXPT / 530.);
        if (fract(n * .5) > .25) b.x = x;                               // 隔一段翻个面，不重样
        if (x < 1 && b.y > 0 && b.y < 1) {
            float e = hill.sample(s, b, 0, level(lod)).x * (1 - smoothstep(r[1].y - 180., r[1].y, d));
            if (n > 0) e *= smoothstep(0., .16, x) * (1 - smoothstep(.84, 1., x));
            o = max(o, e);
        }
    }
    return o;
}

// 一条线：离它多远、半宽多少（点），s 是一点等于多少像素。太细就画淡，不画断
static float line1(float d, float hw, float s) { float w = max(hw * s, .5); return saturate(w + .5 - abs(d) * s) * min(1., hw * s * 2.); }

// 栏线：经纸上是银栏，浅色纸上是朱丝栏；书是木板刻的，外粗里细，墨有断口
static float3 rules(float3 v, float2 lp, constant float4 *r, bool dark, float s, constant float4 *u) {
    float d = -lp.x, g0 = r[2].x, gp = r[2].y, end = r[2].z; bool book = r[1].z > 2.5;
    float y0 = book ? 186.7 : 83., y1 = book ? 770. : 777., q = (d - g0) / gp, n = floor(q + .5), a = 0.;
    if (lp.y > y0 && lp.y < y1 && d > g0 - 1. && d < end + 1. && !(n == 1. && !book)) a = line1((q - n) * gp, book ? .5 : .42, s);
    if (d < end) { a = max(a, line1(lp.y - y0, book ? .5 : .55, s)); a = max(a, line1(lp.y - y1, book ? .5 : .55, s)); }
    float w = vnoise(lp * 1.1) * .5 + vnoise(lp * .31) * .5;
    if (!book) return mix(v, dark ? float3(.375, .375, .395) : float3(.70, .36, .28), a * saturate(.72 + .28 * w));
    if (d < end + 8.6) { a = max(a, line1(lp.y - (y0 - 6.7), 2., s)); a = max(a, line1(lp.y - (y1 + 6.7), 2., s)); }
    if (lp.y > y0 - 8.6 && lp.y < y1 + 8.6) a = max(a, line1(d - end - 6.7, 2., s));
    a *= saturate(1.02 + .55 * w - .35 * smoothstep(.55, .8, vnoise(lp * .47 + 40.)));
    v = mix(v, dark ? float3(.62, .56, .44) : float3(.19, .165, .14), a * .84);
    return v * (1. - (.32 * exp(-d / 11.) + .13 * exp(-d / 50.)) * (1. - u[1].z * .5));   // 书脊那边暗下去
}

fragment float4 paperF(B i [[stage_in]], texture2d_array<float> tex [[texture(2)]], texture2d_array<float> land [[texture(3)]], texture2d_array<float> hill [[texture(4)]],
                       constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    float k = u[0].z, px = u[0].w, H = u[3].y, P = H + u[3].z; float2 p = i.p; int n = int(u[1].w);
    int at = clamp(int(floor((p.y - u[ROW].y) / (P * k) + .5 * u[3].z / P)), 0, max(0, n - 1));   // 离哪一卷最近
    // 桌面：一张浅灰的毡
    float3 col = mix(float3(.871, .851, .820), float3(.125, .118, .110), u[2].z) * (1.02 - .06 * p.y / u[0].y) + (vnoise(p * 1.7) * .006);
    for (int j = max(0, at - 1); j <= min(n - 1, at + 1); j++) {
        constant float4 *r = u + ROW + j * EACH; float4 b = float4(r[0].x - r[0].z * k, r[0].y, (r[0].z + r[2].w) * k, H * k);
        float s1 = 1 - smoothstep(-2., 5., box(p - float2(0, 2), b, 1.)), s2 = 1 - smoothstep(-9., 20., box(p - float2(0, 7), b, 2.));
        col *= (1 - .24 * s1) * (1 - .26 * s2);
    }
    constant float4 *r = u + ROW + at * EACH; float2 lp = (p - r[0].xy) / k + float2(0, r[1].w); int mat = int(r[1].x + .5);
    float4 b = float4(r[0].x - r[0].z * k, r[0].y, (r[0].z + r[2].w) * k, H * k); float in = n > 0 ? saturate(.5 - box(p, b, 0.) * px) : 0.;
    if (in > 0) {
        constant float4 *q = m + mat * ST; float4 c = photo(tex, mat, lp, float(at), u); bool dark = q[3].w > .5;
        float d = scene(lp, r, land, hill, u) * q[4].w;
        float3 v = dark ? mix(c.rgb, q[4].rgb, saturate(d)) : c.rgb * (1 - saturate(d) * (1 - q[4].rgb));
        if (r[1].z > 1.5) v = rules(v, lp, r, dark, k * px, u);
        float yy = lp.y - r[1].w, e = min(yy, H - yy); v *= 1 - u[1].z * (.20 * (1 - smoothstep(5., 9., e)));   // 远看时上下的镶边
        // 圈起来的字：纸上润了一片；AI 在想的时候，一道光从右往左走过去
        int sel = int(u[2].w);
        if (sel > 0) {
            float d = 1e4, x0 = 1e4, x1 = -1e4;
            for (int j = 0; j < sel; j++) { float4 z = u[SEL + j]; d = min(d, box(p, z, 5.)); x0 = min(x0, z.x); x1 = max(x1, z.x + z.z); }
            float a = saturate(.5 - d * px * .5), w = 1., t = u[1].y;
            if (t >= 0) { float g = (x1 - p.x + p.y * .15) / max(x1 - x0, 60.) - mix(-.3, 1.6, t); w += 1.6 * exp(-g * g * 22.); }
            float3 z = dark ? v + float3(.075, .070, .055) * w : v * (1 - float3(.075, .115, .160) * w);
            v = mix(v, z, a);
            float ln = saturate(1. - abs(d) * px * .6); v = mix(v, float3(.66, .27, .20), ln * .55 * (t >= 0 ? .4 : 1.));
        }
        col = mix(col, v * night(u, q), in);
    }
    float2 cell = floor(p * px); float dn = hash2(cell) - .5;
    return float4(col + dn / 255., 1);
}
