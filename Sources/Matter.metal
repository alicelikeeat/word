#include <metal_stdlib>
using namespace metal;

// 纸是真的东西：每种材料一张烤好的贴图（起伏、高低、明暗），屋里只有左上一扇窗。
// 字按那种材料该有的工艺落上去：压、洇、描、刻、蚀、嵌、镶。
// 一共就画一遍：先铺材料，再放字。没有东西在动就不画。

struct Inst {
    float2 from, to, uv;
    float page, ink, t0, dur, a0, a1, mat, big, born, seed, ax, ay, grow, pad;
};
// ink：0 书，1 你写的，2 题目，3 AI 新写的，4 退回的改动，5 还没上屏的拼音
// 题目：ax, ay 是它的左上角；别的字：ax 是题目有多高。拉远时题目放大 grow 倍，下面的字让开

// u[0] 视图宽高、镜头；u[1] 缩放、时间、AI 扫光（-1 是没有）、每点多少像素；u[2] 光的方向、深色、湿多久
// u[3] 字格尺寸、字格 uv、笔尖偏移；u[4] 几块材料、几块圈选、字模每点多少像素；u[5..7] 圈选的矩形
// u[8...] 材料，两格一块：矩形；哪种、是不是漫开的那张、多厚
constant int SEL = 5, PIECE = 8, ST = 6;
constant float TEXEL = 1. / 2048., DRY = 5.;

static float hash1(float x) { return fract(abs(sin(x * 127.1 + 3.7)) * 437.585453); }
static float enc1(float c) { return c <= .0031308 ? c * 12.92 : 1.055 * pow(max(c, 1e-6), 1. / 2.4) - .055; }
static float3 enc(float3 c) {
    c = max(c, float3(0.)); c = c / (1. + max(c - .85, float3(0.)) * .6);       // 高光留一点余地，不死白
    return float3(enc1(min(c.x, 1.)), enc1(min(c.y, 1.)), enc1(min(c.z, 1.)));
}
static float3 nz(float2 g) { return float3(g.x, g.y, 1.) / sqrt(dot(g, g) + 1.); }
static float fall(float2 p, constant float4 *u) {
    float2 q = p / u[0].xy; return 1.045 - .13 * length(float2(q.x - .18, (q.y - .10) * 1.15));
}
// 屋里的样子：一扇大窗，对面墙上一点反光。越糙，窗影越散
static float room(float2 n, float rough, float2 p, constant float4 *u, float power) {
    float3 v = nz(n); float2 q = p / u[0].xy - .5, r = 2. * v.xy * v.z + q * float2(.55, .9);
    float2 w = float2(-.38, -.42) + (u[2].xy - float2(-.55, -.83)) * .8; float s = .16 + rough * .75;
    float2 a = (r - w) / float2(s, s * 1.15), b = (r - float2(.55, .4)) / float2(s * .8, s);
    return .16 + 1.35 * power * exp(-dot(a, a)) + .30 * exp(-dot(b, b));
}
static float3 sunDir(constant float4 *u) { float3 l = float3(u[2].x * .84, u[2].y * .84, .55); return l / sqrt(dot(l, l)); }

// 贴图：xy 起伏，z 高低，w 明暗，后两样大约在 -3 到 3 之间
static float4 grain(texture2d_array<float> t, float slice, float2 wp, constant float4 *u) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::repeat);
    float lod = max(0., -log2(u[1].x * u[1].w / 3.));
    float4 g = t.sample(s, wp * 3. / 1024., uint(slice + .5), level(lod));
    return float4(g.xy * 2. - 1., (g.z - .5) * 6., (g.w - .5) * 6.);
}

// 空白的材料，在这间屋里看起来什么样
static float3 surface(int mat, float2 wp, float2 p, constant float4 *u, constant float4 *m, texture2d_array<float> t) {
    constant float4 *q = m + mat * ST;
    int kind = int(q[0].w + .5); float4 g = grain(t, q[4].w, wp, u);
    float2 n = g.xy * q[1].w; float3 L = sunDir(u), base = q[0].rgb * (1. + g.w * q[2].w);
    float f = fall(p, u);
    if (kind == 5) {                                                   // 拉丝铜：几乎全靠反光
        float2 a = p / u[0].xy; float c = a.x + .22 * a.y + (u[2].x + .55) * .5;
        float b1 = (c - .36) / .26, b2 = (c - 1.12) / .16, band = exp(-b1 * b1) + .45 * exp(-b2 * b2);
        float3 s = base * 1.3 * (.36 + .30 * room(n, .34, p, u, 1.) + .52 * band) + .10 * band * float3(1., .815, .53);
        return s * (1. + g.w * .045) * (.5 + .5 * f);
    }
    float d = max(dot(nz(n), L), 0.) / L.z;
    float3 c = base * (.42 + .58 * d) * f;
    if (kind == 3) c += .035 * room(n, .55, p, u, 1.);
    if (kind == 4) c += float3(.905, .76, .503) * .17 * room(n, .35, p, u, 1.);
    if (kind == 6) c += .035 * room(n, .17, p, u, 1.);
    return c;
}

// ---- 字 ----

struct V { float4 pos [[position]]; float2 uv; float2 wp; float2 sp; float page; float alpha; float wet; float seed; float scale; int ink [[flat]]; int mat [[flat]]; int big [[flat]]; };

vertex V glyphV(uint vid [[vertex_id]], uint iid [[instance_id]],
                const device Inst *inst [[buffer(0)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    Inst g = inst[iid];
    float k = u[1].x, now = u[1].y;
    float t = g.dur <= 0 ? 1 : clamp((now - g.t0) / g.dur, 0., 1.), e = 1 - pow(1 - t, 3.);
    float2 pen = mix(g.from, g.to, e);
    float s = g.a0 < g.a1 ? mix(.92, 1., e) : 1.;
    float far = 1 - smoothstep(.34, .60, k), a = mix(g.a0, g.a1, e);
    int ink = int(g.ink + .5);
    if (g.grow > 0) {
        float f = 1 + (g.grow - 1) * far;
        if (ink == 2) { pen = float2(g.ax, g.ay) + (pen - float2(g.ax, g.ay)) * f; s *= f; } else { pen.y += (f - 1) * g.ax; }
        if (ink != 2) a *= mix(1., .82, far);
    } else { a *= mix(1., .22, far); }                                  // 没有题目的一栏，远看时让位给首句
    float2 c = float2(vid & 1, vid >> 1), mid = float2(10, -8) * g.big;
    float2 wp = pen + mid + (c * u[3].x * g.big - u[3].zw * g.big - mid) * s, p = wp * k + u[0].zw;
    V o;
    o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1);
    o.uv = g.uv + c * u[3].y * g.big; o.wp = wp; o.sp = p; o.page = g.page; o.alpha = a; o.seed = g.seed; o.scale = k * s;
    o.wet = g.born < 0 ? 0 : 1 - smoothstep(.15, 1., (now - g.born) / DRY);
    o.ink = ink; o.mat = int(g.mat + .5); o.big = g.big > 1.5 ? 1 : 0;
    return o;
}

static float4 stamp(texture2d_array<float> a, texture2d_array<float> b, int big, float2 uv, uint pg, float lod) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    return big > 0 ? b.sample(s, uv, pg, level(lod)) : a.sample(s, uv, pg, level(lod));
}

fragment float4 glyphF(V i [[stage_in]], texture2d_array<float> sm [[texture(0)]], texture2d_array<float> bg [[texture(1)]],
                       texture2d_array<float> tex [[texture(2)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    constant float4 *q = m + i.mat * ST;
    int kind = int(q[0].w + .5), big = i.big; uint pg = uint(i.page + .5); float2 uv = i.uv;
    float lb = max(0., -log2(i.scale * u[1].w / u[4].z));
    float4 S = stamp(sm, bg, big, uv, pg, lb); float a = S.x;
    bool title = i.ink == 2, mine = i.ink == 1 || i.ink == 5 || i.ink == 4;
    float3 col = mine ? q[2].rgb : i.ink == 3 ? q[3].rgb : title ? q[4].rgb : q[1].rgb;
    float near = smoothstep(.40, .75, i.scale);                        // 太小就不做细节
    float L1 = max(1., lb), b1 = stamp(sm, bg, big, uv, pg, L1).x, b2 = stamp(sm, bg, big, uv, pg, max(2., lb)).x;
    float d = 1.5 * TEXEL;
    float2 gr = float2(stamp(sm, bg, big, uv + float2(d, 0), pg, L1).x - stamp(sm, bg, big, uv - float2(d, 0), pg, L1).x,
                       stamp(sm, bg, big, uv + float2(0, d), pg, L1).x - stamp(sm, bg, big, uv - float2(0, d), pg, L1).x) / 3.;
    float4 g = grain(tex, q[4].w, i.wp, u); float3 L = sunDir(u); float f = fall(i.sp, u);
    float2 gn = g.xy * q[1].w; float lit = .42 + .58 * max(dot(nz(gn), L), 0.) / L.z;
    float shade = 0, glint = 0;                                        // 字的外沿：多暗、多亮

    if (kind == 0) {                                                   // 铅印：墨压进纸里
        float dens = saturate(.98 - .04 * g.z + .05 * (1 - b2) * smoothstep(.25, .75, a));
        a = saturate(a * 1.12) * dens; col *= f * lit; col += .018 * room(gn + gr, .5, i.sp, u, 1.);
        float r = dot(gr, L.xy) / L.z * .67 * (1 - .5 * a) * near; glint = max(r, 0.); shade = max(-r, 0.) * 1.4;
    } else if (kind == 1) {                                            // 水墨：顺着纤维洇开，越写越淡，写干了飞白
        float th = title ? .40 : .42, b = title ? mix(b1, b2, .6) : b1;
        float edge = .055 * g.w + .03 * g.z, core = mix(a, smoothstep(th - .17, th + .17, b + edge), near);
        float cyc = fract(i.seed / 13.), h = hash1(i.seed);
        float tone = clamp(1. - (title ? .20 * smoothstep(.2, 1.7, g.w) : .20 * cyc) - .05 * h, .5, 1.);
        float ring = smoothstep(.15, .6, core) * (1 - smoothstep(.75, 1., b2));
        float halo = saturate(stamp(sm, bg, big, uv, pg, max(3., lb)).x) * .13 * (.75 + .3 * g.w) * near;
        float fly = smoothstep(.9, 1.7, g.z) * smoothstep(.5, 1., cyc) * core * .22 * near;
        a = clamp(core * (.86 * tone + .10 * ring) + halo - fly, 0., .97); col *= f;
    } else if (kind == 3) {                                            // 刻石：题目是凿出来的斜面，小字填白
        float2 e = gr * .42;
        if (big > 0) {
            float D = 1.5 * TEXEL; e = -float2(stamp(sm, bg, big, uv + float2(D, 0), pg, lb).y - stamp(sm, bg, big, uv - float2(D, 0), pg, lb).y,
                                              stamp(sm, bg, big, uv + float2(0, D), pg, lb).y - stamp(sm, bg, big, uv - float2(0, D), pg, lb).y) * 12. / 3.;
        }
        float2 cut = gn * .45 - e * (big > 0 ? 1.5 : 1.) ;
        float w = max(dot(nz(cut), L), 0.) / L.z, up = stamp(sm, bg, big, uv + L.xy * TEXEL * (big > 0 ? 7. : 2.4), pg, L1).x;
        float dark = saturate(a - up);                                 // 迎光那道边在自己的影子里
        col *= (1. + .08 * g.w) * (.42 + .58 * w) * f * (1 - (big > 0 ? .60 : .12) * dark);
        a = saturate(a * 1.15) * .97;
        float lip = stamp(sm, bg, big, uv - L.xy * TEXEL * 1.6, pg, L1).x - b1; glint = max(lip, 0.) * .10 * near;
    } else if (kind == 4) {                                            // 绢：墨落在经纬上，线缝里浅一点
        a = mix(a, smoothstep(.22, .66, max(b1, a * .85) + .05 * g.z), near) * (.99 - .03 * max(-g.z, 0.)); col *= f;
    } else if (kind == 5) {                                            // 蚀铜：陷下去填了黑
        a = saturate(a * 1.05); col *= 1. + .05 * g.w;
        float lip = stamp(sm, bg, big, uv + TEXEL * 1.4, pg, L1).x - b1; glint = max(lip, 0.) * .30 * near;
        shade = max(-lip, 0.) * .5 * near;
    } else {                                                           // 描上去、嵌上去的：金、银、螺钿、碎钻
        float4 lf = grain(tex, 8., i.wp, u); lf.xy *= .3844; float fz = lf.w;
        float under = stamp(sm, bg, big, uv - 2.2 * TEXEL, pg, max(1.4, lb)).x;
        shade = saturate(under - a) * (kind == 2 ? .5 : .35) * near;
        if (kind == 2) {                                               // 泥金：一粒粒金粉，光走过去会亮
            float2 n = gn * .5 + lf.xy * .42 - gr * 1.5; float e = room(n, .42, i.sp, u, 1.15);
            float x = saturate(a * 1.12) * (1 - .10 * smoothstep(.7, 1.6, g.z - .2 * fz));
            col = (col * (.26 + .92 * e + .06 * fz * e) + .16 * saturate(fz / 3. - .55) * e) * (.5 + .5 * f); a = x;
        } else if (kind == 6 && title) {                               // 螺钿：贝壳一层层的生长线，颜色跟着光走
            float band = lf.z / 3.; float ph = 6.2832 * (band * 1.5 + .0024 * i.wp.x + .0022 * i.wp.y + hash1(i.seed) * .5 + (u[2].x + .55) * .6);
            float3 w = clamp(float3(cos(ph), cos(ph + 2.1), cos(ph + 4.2)), -.4, 1.);
            float line = .5 + .5 * sin(band * 82. + i.wp.y * .11), crack = smoothstep(.93, .99, abs(sin((band * 3. + fz * .016) * 7.)));
            col = (float3(.333, .584, .552) * (.62 + .04 * fz) + float3(.30, .17, .26) * w * .62) * (.72 + .10 * line + .55 * room(lf.xy * .2, .3, i.sp, u, 1.));
            col *= (1 - .22 * crack) * (.5 + .5 * f); a = saturate(a * 1.08);
        } else if (kind == 7 && title && big > 0) {                    // 碎钻：一颗颗密镶，每个刻面按窗的方向亮暗
            float stone = S.w, code = stamp(sm, bg, big, uv, pg, lb).z * 255.;
            float fc = floor(code / 16.), rnd = fract(code / 16.) * 16. / 15.; // 高位是刻面朝哪，低位是这颗的脾气
            float ang = fc * .3927 + .19, sun = atan2(u[2].y, u[2].x), c = saturate(cos(ang - sun));
            float v = fract(rnd * 7.3 + fc * .37 + (u[2].x + u[2].y + 1.38) * 2.2);
            float b = .20 + .95 * c * c + .80 * step(.72, v) + .10 * v;
            float3 fire = 1. + .42 * step(.6, v) * float3(cos(6.28 * rnd), cos(6.28 * rnd + 2.1), cos(6.28 * rnd + 4.2));
            float3 seat = float3(.27, .288, .305) * (.10 + .30 * room(lf.xy * .2, .4, i.sp, u, 1.));
            col = mix(seat, b * float3(.90, .96, 1.05) * fire, stone) * (.5 + .5 * f); a = saturate(a * 1.1);
        } else {                                                       // 银粉、白箔
            float e = room(lf.xy * .28 - gr * .8, .5, i.sp, u, 1.);
            col *= (.60 + .38 * e + .010 * fz) * (.5 + .5 * f); a = saturate(a * 1.08);
        }
    }
    if (i.wet > .001 && near > 0) {                                    // 刚写下：一层水还鼓着，映着窗
        float2 n = -float2(stamp(sm, bg, big, uv + float2(3. * TEXEL, 0), pg, max(1.6, lb)).x - stamp(sm, bg, big, uv - float2(3. * TEXEL, 0), pg, max(1.6, lb)).x,
                           stamp(sm, bg, big, uv + float2(0, 3. * TEXEL), pg, max(1.6, lb)).x - stamp(sm, bg, big, uv - float2(0, 3. * TEXEL), pg, max(1.6, lb)).x) * .9;
        float w = i.wet * near, hl = pow(max(dot(nz(n), float3(-.30, -.38, .87)), 0.), 40.);
        col = col * (1 - .38 * w) + hl * w * (q[3].w > .5 ? .45 : .55); shade = max(shade, w * .20 * saturate(stamp(sm, bg, big, uv - 3. * TEXEL, pg, max(2., lb)).x - a));
    }
    if (i.ink == 5) a *= .55;
    if (i.ink == 4) a *= .5;
    a *= i.alpha; shade *= i.alpha * (1 - a); glint *= i.alpha * (1 - a);
    float3 b0 = q[0].rgb * f, add = enc(b0 * (1. + glint * 1.2) + glint * .25) - enc(b0);
    return float4(enc(col) * a + add, saturate(a + shade));
}

// ---- 纸 ----

struct B { float4 pos [[position]]; float2 p; };
vertex B paperV(uint vid [[vertex_id]], constant float4 *u [[buffer(1)]]) {
    float2 c = float2((vid << 1) & 2, vid & 2);
    B o; o.pos = float4(c * float2(2, -2) + float2(-1, 1), 0, 1); o.p = c * u[0].xy; return o;
}

static float box(float2 p, float4 r, float rad) {
    float2 h = r.zw * .5; float2 q = abs(p - r.xy - h) - h + rad;
    return length(max(q, float2(0.))) + min(max(q.x, q.y), 0.) - rad;
}
// 第 j 块离这一点多远。漫开铺满屏幕的那张排在前面，一块块摆着的在后面
static float reach(int j, float2 p, constant float4 *u) { return box(p, u[PIECE + j * 2], u[PIECE + j * 2 + 1].z > 1.05 ? 2.5 : 1.); }

fragment float4 paperF(B i [[stage_in]], texture2d_array<float> tex [[texture(2)]],
                       constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    float k = u[1].x, px = u[1].w; float2 p = i.p, wp = (p - u[0].zw) / k;
    int n = int(u[4].x), first = -1;
    for (int j = n - 1; j >= 0; j--) if (reach(j, p, u) < -5) { first = j; break; }         // 盖住的就不算了
    float3 col; int cur = -1;
    if (first >= 0) { cur = int(u[PIECE + first * 2 + 1].x); col = surface(cur, wp, p, u, m, tex); }
    else {                                                             // 最底下：一片中性的灰石膏
        float4 g = grain(tex, 0., wp, u); float3 L = sunDir(u);
        col = (u[2].z > .5 ? float3(.031, .031, .033) : float3(.545, .53, .49)) * (1.12 - .30 * length(p / u[0].xy - float2(.15, .05)))
            * (1. + .55 * dot(g.xy * .152, L.xy) / L.z + g.w * .008);
    }
    for (int j = first + 1; j < n; j++) {
        float d = reach(j, p, u); if (d > 60) continue;
        float4 r = u[PIECE + j * 2], o = u[PIECE + j * 2 + 1]; int mat = int(o.x);
        if (mat == cur) continue;                                      // 同一种材料接着就是一张，没有边
        float th = o.z; constant float4 *q = m + mat * ST;
        if (q[5].x > 0 && d > -8) {                                    // 手撕的毛边
            float4 g = grain(tex, 1., wp * 1.7, u), h = grain(tex, 2., wp * .5, u); d += (1.1 + .8 * h.w + .5 * g.z) * q[5].x;
        }
        // 影子：贴着边的一道，和往右下散开的一大片。光从左上来
        float big = 0.;
        if (o.y < .5) {
            float s1 = 1 - smoothstep(-1.5, 2.5, box(p - float2(1.2, 1.8), r, 1.)), s2 = 1 - smoothstep(-7. * th, 9. * th, box(p - float2(5, 7) * th, r, 2.));
            float s3 = 1 - smoothstep(-20. * th, 26. * th, box(p - float2(11, 17) * th, r, 4.));
            big = 1 - (1 - .34 * s1) * (1 - .28 * s2) * (1 - .15 * s3);
        } else { big = .30 * (1 - smoothstep(0., 14., d)); }
        col *= 1 - big;
        float a = saturate(.5 - d * px * .5);
        if (a > 0) {
            float3 c = surface(mat, wp, p, u, m, tex);
            float2 g = float2(reach(j, p + float2(1, 0), u), reach(j, p + float2(0, 1), u)) - reach(j, p, u);
            float e = exp(-abs(d + .5) / (.8 * min(th, 1.6))), l = dot(g, u[2].xy);
            c *= 1 + e * (.55 * max(l, 0.) - .42 * max(-l, 0.));       // 厚度：迎光的棱亮，背光的棱暗
            c += e * .035 * max(l, 0.) * q[3].w;
            col = mix(col, c, a); if (a > .5) cur = mat;
        }
    }
    // 圈起来的字：底下染一层自己的墨色；AI 在想的时候，一道光扫过去
    int sel = int(u[4].y);
    if (sel > 0) {
        float d = 1e4; float x0 = 1e4, x1 = -1e4;
        for (int j = 0; j < sel; j++) { float4 r = u[SEL + j]; d = min(d, box(p, r, 7.)); x0 = min(x0, r.x); x1 = max(x1, r.x + r.z); }
        float in = saturate(.5 - d * px * .5);
        if (in > 0 && cur >= 0) {
            float3 c = m[cur * ST + 2].rgb; float dark = m[cur * ST + 3].w, t = u[1].z;
            float w = mix(.13, .20, dark) + .30 * exp(-abs(d + .5) * 1.6);
            if (t >= 0) { float s = (p.x + p.y * .25 - x0) / max(x1 - x0, 1.) - mix(-.3, 1.5, t); w += .30 * exp(-s * s * 26.); }
            col = mix(col, c, in * w);
        }
    }
    float2 cell = floor(p * px); float dn = fract(sin(dot(cell, float2(12.9898, 78.233))) * 43758.5453) - .5;
    return float4(enc(col) + dn / 255., 1);
}
