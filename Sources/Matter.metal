#include <metal_stdlib>
using namespace metal;
#include "Craft.h"

// 纸、绢、漆都是博物馆实物的照片，颜色按照片里的样子直接画，不另外打光。
// 字按那种材料的工艺落上去：墨顺着纤维咬边，泥金有厚有薄，螺钿一片片拼。
// 一共就画一遍：先铺卷子，再放字。没有东西在动就不画。

struct Inst {
    float2 from, to, uv;                 // 字心的位置，从那一卷的右上角量起
    float page, cell, span, ink;         // 字格在贴图里多大、在纸上多大
    float t0, dur, a0, a1;
    float row, born, seed, dry;          // 第几卷、什么时候落笔、这个字自己的编号、毛笔干到几分（-1 不是毛笔字）
    float relief, gem;                   // 大字的起伏量在第几页（-1 没量）；钻石的光路从第几格开始（-1 没有）
    float act, layer, size, pad;         // 什么时候动起来的（-1 没在动）；1 是盖在最上面的那一遍，只画字；字号；写在哪种纸的纸条上（0 不是，别的减一）
};
// ink：0 书，1 你写的，2 题目，3 AI 新写的，4 退回的改动，5 还没上屏的拼音

// u[0] 视图宽高、缩放、每点多少像素；u[1] 时间、AI 扫光（-1 是没有）、远看几分、一共几卷
// u[2] 光、夜里、几块圈选；u[3] 字模每点多少像素、每卷多高、卷与卷隔多远、键盘把印章抬高了多少
// u[24..31] 圈选；u[7] 手指按着哪里（字心的坐标、第几卷、按得多实）；u[8..15] 手指擦过的几处（照片像素、几分、第几卷），u[16..23] 空着；u[32...] 卷子，七格一卷：右上角在屏幕哪里、多长、画从哪里开始；
// 材料、远山到哪里为止、是哪种样子（0 手卷 1 白页 2 磁青经 3 线装书）、往下翻了多少；第一条栏线、栏宽、栏画到哪里、右边多铺多少纸；
// 横排的格子：头一行多低、行高、框的下沿、哪一种（0 没有 1 手卷 2 白页 3 磁青经 4 线装书）；格线和边框的浓淡、颜色；后添的四种（5 简册 6 经折装 7 册页 8 羊皮）怎么弯、有几叶，见 Books.h
// h[]：每卷 HS 格：字的手艺（颜色一、哪一种；颜色二）、底的脾气（哪一种、高光那四个、吸水那四个）、小字的颜色（正文、自己写的）。正文那格的最后一个数：小数是小字底下的花纹淡几成；再一格的最后是闪光能比白纸亮多少；最后一格是眼前两个题目各从哪里到哪里
constant int SEL = 24, ROW = 32, EACH = 7, ST = 6, HS = 7;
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
// 横排四面有框的，纸和框钉在屏幕上，字从框里走过
static float2 nailed(float2 lp, constant float4 *r) { return r[3].w > 2.5 && r[3].w < 4.5 ? lp - float2(0., r[1].w) : lp; }
static float line1(float d, float hw, float s);
static float3 hue(float n);
#include "Books.h"
// 后添的四种：屏幕坐标换成纸面的坐标。竖着左右滑的从屏幕左边量起，别的从那一页的左边量起
static bool added(constant float4 *r) { return r[3].w > 4.5; }
static bool sheeted(constant float4 *r) { return r[1].z == 1. || r[3].w > 6.5 && r[3].w < 7.5; }
static float2 corner(constant float4 *r, float k) { return float2(sheeted(r) ? r[0].x - 402. * k : 0., r[0].y); }
static float width(constant float4 *r, constant float4 *u) { return sheeted(r) ? 402. + 2. * r[2].w : u[0].x / u[0].z; }
// 从纸面坐标（离这一卷的右上角）变成 Books.h 里用的：简册、经折装竖着是离卷首多远
static float2 along(float2 lp, constant float4 *r) { return sheeted(r) ? float2(lp.x + 402., lp.y) : float2(-lp.x, lp.y); }
static float4 plank(texture2d_array<float> t, int mat, Bed o, float row, constant float4 *q, constant float4 *u) {
    if (o.strip.x < 0. || q[4].w < 1.9) return photo(t, mat, o.at, row, u);
    constexpr sampler s(filter::linear, mip_filter::linear, address::repeat); float lod = max(0., -log2(u[0].z * u[0].w / 4.7)) , l2 = min(lod, 2.5); float4 c = t.sample(s, o.strip, uint(mat), level(l2)); c.w = (c.w * 255. - 128.) / 42. * exp2(-lod); return c;
}
// 这一卷的底：转成 Craft，照同一间屋子的光来画。at 是屏幕上哪里
static Craft craft(texture2d_array<float> tex, texture2d_array<float> ra, texture2d_array<float> rb, int mat, float2 lp, float row, float2 at, constant float4 *u, constant float4 *h) {
    Craft c; c.pic = tex; c.slice = uint(mat); c.ra = ra; c.rb = rb; c.page = 0; c.lod = max(0., -log2(u[0].z * u[0].w / PXPT));
    c.off = float2(hash1(row) * 516., hash1(row + 9.) * 688.) * PXPT; c.size = float2(1536., 2048.);
    c.org = lp * PXPT; c.at = float2(0.); c.scale = float2(0.); c.lo2 = float2(0.); c.hi2 = float2(1.);
    c.tilt = (u[2].xy - float2(-.55, -.83)) * .8; c.pn = at / u[0].xy - .5;
    c.hd.kind = int(h[0].w + .5); c.hd.c1 = h[0].rgb; c.hd.c2 = h[1].rgb; c.gd.kind = int(floor(h[1].w + .5)); c.gd.look = h[2]; c.gd.temper = h[3]; return c;
}
// 走近了是会反光的实物，远看就是一张平的照片
static float close(constant float4 *u) { return smoothstep(.34, .62, u[0].z * u[0].w / 3.); }
static float3 floorColor(float3 pic, float look) { return gam(lin(pic) * (look > 0. ? look : 1.)); }
// 纯白、纯黑：一点纹理和深浅都没有，深色模式里也不变暗
static bool pure(constant float4 *q) { return q[2].w > .5; }
static float night(constant float4 *u, constant float4 *q) { return q[3].w > .5 || pure(q) ? 1. : mix(1., .74, u[2].z); }

// 玻璃主题的夜光：书封的颜色化成一片很静的光。3×3 九个点，深浅和浓淡是定好的，只有色相跟着书封，所以什么书封都不会太艳太亮
static float3 oklch(float L, float C, float hue) {
    float a = C * cos(hue), b = C * sin(hue); float3 l = float3(L + .3963377774 * a + .2158037573 * b, L - .1055613458 * a - .0638541728 * b, L - .0894841775 * a - 1.2914855480 * b); l = l * l * l;
    float3 c = saturate(float3(4.0767416621 * l.x - 3.3077115913 * l.y + .2309699292 * l.z, -1.2684380046 * l.x + 2.6097574011 * l.y - .3413193965 * l.z, -.0041960863 * l.x - .7034186147 * l.y + 1.7076147010 * l.z));
    return select(1.055 * pow(c, float3(1. / 2.4)) - .055, c * 12.92, c < .0031308);
}
// 从三个点中间平平地穿过去
static float2 through(float2 a, float2 b, float2 c, float t) { return a * (1. - t) * (1. - 2. * t) + b * 4. * t * (1. - t) + c * t * (2. * t - 1.); }
static float3 dusk(float2 at, float hue) {
    at = saturate(at); float my = mix(.42, .40, at.x) - .062 * 4. * at.x * (1. - at.x), mx = .5 + .12 * 4. * at.y * (1. - at.y) * .92;
    float v = pow(max(at.y, 1e-4), log(.5) / log(my)), h = pow(max(at.x, 1e-4), log(.5) / log(mx));
    float2 q = through(through(float2(.270, .024), float2(.377, .032), float2(.460, .024), h), through(float2(.229, .021), float2(.334, .029), float2(.440, .030), h), through(float2(.181, .015), float2(.223, .021), float2(.294, .027), h), v);
    return oklch(clamp(q.x, .17, .460), clamp(q.y, .010, .034), hue * M_PI_F / 180.);
}

// 黄金主题里的记号：批注、AI 写的
static float3 gilt(bool dark) { return dark ? float3(.890, .682, .353) : float3(.612, .427, .137); }

// ---- 小字动的时候 ----
// 正文滑进来，照它自己那门手艺做一遍，两秒多就静了。大字是一笔一笔做，小字只取那个意思：不离开自己那一格，字影一直在，动着也读得下去
constant float BODY = 2.4;
static void smallMove(int hand, float t, float seed, float2 px, float2 at, float cov, float wide, bool dark, thread float3 &col, thread float &a, thread float3 &under, thread float &veil) {
    float shade = a * mix(1., .86, smoothstep(0., .12, t)), n = vnoise(px / 9.) * .5 + .5, halo = saturate(wide * 1.5) * (1. - cov); float2 in = abs(at - .5);
    if (hand == 15) {                                                   // 钻石：一道光从字上扫过去
        float g = (at.x + at.y * .5) * 1.1 - t * 1.35 + .45, w = exp(-g * g * 22.); a = mix(shade, a, smoothstep(0., .5, t));
        col = mix(col, dark ? float3(1.) : float3(.78, .90, 1.), w * .95); under = float3(1.); veil = halo * w * .42;
    } else if (hand == 24 || hand == 14 || hand == 16 || hand == 17 || hand == 0 || hand == 7 || hand == 8) {
        // 金：倒进来是烫的，从边上凉起。浅色的纸上看不清亮黄，就从橙红开始
        float K = mix(dark ? 1720. : 1430., 800., smoothstep(.10, 2.1, t + (1. - wide) * .25)), w = smoothstep(860., 1180., K) * smoothstep(0., .10, t); float3 hot = saturate(gam(glow(K) * 1.5)); if (!dark) hot *= float3(.93, .66, .55);
        a = mix(shade, max(a, cov), smoothstep(0., .14, t)); col = mix(col, hot, w);
        if (hand == 24) {                                               // 熔金：纸烫出一圈焦边，火走一下就灭，灰吹掉
            float r = smoothstep(0., .55, t), lim = mix(.95, .24, r), v = wide + (n - .5) * .16, ring = smoothstep(lim, lim + .10, v) * (1. - cov * .6), edge = ring * (1. - smoothstep(lim + .05, lim + .22, v)) * (1. - smoothstep(.55, .95, t));
            under = mix(float3(.12, .065, .035), float3(1., .48, .12), saturate(edge * 1.8)); veil = ring * (1. - smoothstep(.70, 1.35, t + n * .3)) * (dark ? .80 : .66);
        } else { under = hot; veil = halo * w * w * (dark ? .36 : .22); }
    } else if (hand == 21) {                                            // 金箔：一个字一整张贴上，再从左往右扫掉多的
        // 一行贴成一条，边上毛一点；扫的时候一口气扫过去，不碎成一片片
        float run = (at.x - .5) * .03, torn = (n - .5) * .10, sheet = step(in.x, .312) * (1. - smoothstep(.33, .36, in.y + torn)), wipe = smoothstep(-.07, .07, t - .80 - run - (n - .5) * .05 - (at.y - .5) * .16);
        float3 gold = gam(float3(1., .755, .32) * (.95 + .10 * hash1(seed) + .35 * n)); under = gold; float lay = smoothstep(0., .16, t - run); veil = lay * sheet * (1. - wipe) * .95;
        a = mix(max(shade, a * .96 * smoothstep(0., .16, t)), a, wipe); col = mix(mix(col, gam(float3(1., .55, .16) * .018), lay), mix(gold * 1.15, col, smoothstep(1.3, BODY, t)), wipe);
    } else if (hand == 5 || hand == -2 || hand == -4) {                 // 泥金、泥银、螺钿：笔走过去，跟着一道亮
        float g = at.x + (n - .5) * .3 - t * 1.05 + .25, w = exp(-g * g * 30.); a = mix(shade, a, smoothstep(.10, -.10, g)); col = mix(col, saturate(col * 1.7 + .14), w);
    } else if (hand == 19) {                                            // 铜锈：刚铸出来是亮铜，绿锈一点点爬上来
        float r = smoothstep(n * 1.3 + .35, n * 1.3 + .75, t), line = r * (1. - r) * 4.; float3 cu = gam(float3(.98, .55, .24) * (.55 + .5 * n)); if (!dark) cu *= .72;
        a = mix(shade, a, smoothstep(0., .25, t)); col = mix(mix(cu, col, r), float3(.42, .78, .64), line * .5);
    } else if (hand == 22) {                                            // 拓片：湿纸蒙上，墨一拍一拍拓
        float3 d = float3(length(at - float2(.38, .36)), length(at - float2(.64, .52)), length(at - float2(.42, .72))) + (n - .5) * .10;
        float3 on = step(float3(.35, .62, .89), float3(t)) * (1. - smoothstep(float3(.24), float3(.36), d)); float w = max(max(on.x, max(on.y, on.z)), smoothstep(1., 1.35, t));
        a = mix(shade, a, w); under = float3(.93, .925, .91); veil = (1. - smoothstep(1.25, BODY, t)) * smoothstep(0., .16, t) * smoothstep(.312, .306, in.x) * (1. - smoothstep(.34, .42, in.y + (n - .5) * .05)) * (dark ? .42 : .66);
    } else if (hand == 11 || hand == 12 || hand == 10) {                // 织、绣：一行一行线走过去
        float row = floor(px.y / 3.), k = t * 1.1 - (at.y * .75 + (fmod(row, 2.) < 1. ? at.x : 1. - at.x) * .22), w = smoothstep(0., .05, k), tip = exp(-k * k * 260.);
        a = mix(shade, a, w); col = mix(col, saturate(col * 1.6 + .12), tip) * (1. - .22 * step(.72, fract(px.y / 3.)) * (1. - smoothstep(1.5, BODY, t)));
    } else if (hand == 1 || hand == 4) {                                // 填朱、填绿、石青：颜料抹进刻好的槽里，抹平了才匀
        float g = (at.y * .8 + at.x * .4) + (n - .5) * .5 - t * .95 + .12, w = smoothstep(.12, -.12, g); a = mix(shade, a, w); col = mix(col, saturate(col * 1.25 + (n - .5) * .22), 1. - smoothstep(1., BODY, t));
    } else {                                                            // 墨：刚落笔是湿的，深；水往外洇，再收干
        float dry = smoothstep(1., BODY, t), run = smoothstep(.05, 1., t); a = saturate(mix(shade, max(a, cov), smoothstep(0., .25, t + (cov - .6) * .2)) + (1. - dry) * cov * .12);
        float lim = mix(.95, hand == 20 ? .06 : .10, run), v = wide + (n - .5) * .20; under = col; veil = smoothstep(lim, lim + .22, v) * (1. - cov) * (1. - dry) * (hand == 20 ? .50 : .42); col *= dark ? 1. : 1. - .30 * (1. - dry);
    }
}

// ---- 字 ----

struct V { float4 pos [[position]]; float2 uv; float2 lp; float page; float alpha; float wet; float seed; float scale; float span; float cell; float dry; float row; float relief [[flat]]; int gem [[flat]]; float2 lo [[flat]]; float slip [[flat]]; float3 s0 [[flat]]; float3 s1 [[flat]]; float3 s2 [[flat]]; float3 s3 [[flat]]; int ink [[flat]]; int mat [[flat]]; float dim; int leaf [[flat]]; float age [[flat]]; float layer [[flat]]; float size [[flat]]; float ext [[flat]]; };

vertex V glyphV(uint vid [[vertex_id]], uint iid [[instance_id]], const device Inst *inst [[buffer(0)]], constant float4 *u [[buffer(1)]],
                 constant float4 *hs [[buffer(3)]], const device float4 *cuts [[buffer(4)]]) {
    Inst g = inst[iid];
    float k = u[0].z, now = u[1].x;
    float t = g.dur <= 0 ? 1 : clamp((now - g.t0) / g.dur, 0., 1.), e = 1 - pow(1 - t, 3.);
    float s = g.a0 < g.a1 ? mix(.92, 1., e) : 1., a = mix(g.a0, g.a1, e);
    int ink = int(g.ink + .5), r = ROW + int(g.row + .5) * EACH;
    if (ink == 2 && u[r + 1].z != 1) a *= 1 - u[1].z;                   // 远看时题目写在题签上；白页的题目够大，不用题签
    int hand0 = int(floor(hs[int(g.row + .5) * HS].w + .5)); float age = g.act < -1.5 ? 0. : g.act < 0. || now <= 0. ? 1e3 : max(0., now - g.act), ext = age < 100. && g.relief > -.5 && g.layer < .5 && (hand0 == 20 || hand0 == 21 || hand0 == 24) ? 1.6 : 1.;       // 火苗和飞着的金箔会出格子
    float2 c = (float2(vid & 1, vid >> 1) - .5) * ext + .5, lp = mix(g.from, g.to, e) + (c - .5) * g.span * s, p = u[r].xy + (lp - float2(0, u[r + 1].w)) * k;
    V o; o.dim = 0.; o.leaf = 0;
    if (added(u + r)) {
        constant float4 *q = u + r; float2 org = corner(q, k), mid = mix(g.from, g.to, e); float lift = 0.; bool album = q[3].w > 6.5 && q[3].w < 7.5;
        if (album) { float n = floor(mid.y / 874.); lift = n * 874. - q[1].w; o.leaf = int(n) * 2 + (mid.y - n * 874. > SEAM ? 1 : 0); }          // 册页的字印在自己那半开上，不跟着手指走
        float wide = width(q, u); float4 at = above((p - org) / k - float2(0., lift), o.leaf, q, wide), c0 = above((u[r].xy + (mid - float2(0., q[1].w)) * k - org) / k - float2(0., lift), o.leaf, q, wide);
        p = org + at.xy * k; o.dim = at.z; a *= c0.w;
    }
    o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1);
    o.uv = g.uv + c * g.cell; o.lp = lp; o.page = g.page; o.alpha = a; o.seed = g.seed; o.span = g.span; o.cell = g.cell; o.dry = g.dry; o.row = g.row; o.relief = g.relief; o.lo = g.uv;
    o.scale = k * s * u[0].w / (g.cell * 2048. / g.span);               // 屏幕像素比字模像素
    o.wet = g.born < 0 ? 0 : 1 - smoothstep(.15, 1., (now - g.born) / DRY);
    o.ink = ink; o.mat = int(u[r + 1].x + .5); o.age = age; o.layer = g.layer; o.size = g.size; o.ext = ext;
    o.slip = g.pad > .5 ? 1. : 0.; if (g.pad > .5) o.mat = int(g.pad + .5) - 1;       // 写在纸条上的，用纸条那种纸的墨
    // 钻石：先看眼下哪几片最亮，在那里起星芒。一个字最多四颗，隔得开，大小有别
    o.gem = int(g.gem); o.s0 = o.s1 = o.s2 = o.s3 = float3(0.); int hand = int(floor(hs[int(g.row + .5) * HS].w + .5));
    if (g.gem > -.5 && hand >= 15 && hand <= 17 && u[1].z < .5) {
        const device float4 *c = cuts + o.gem; int kind = int(c[0].x + .5), n = int(c[0].y + .5); float unit = c[0].z; float2 tilt = (u[2].xy - float2(-.55, -.83)) * .8; float3 best[4] = { float3(0.), float3(0.), float3(0.), float3(0.) };
        if (kind == 15) for (int i = 1; i < n; i++) {
            const device float4 *t = c + i * 4; float big = t[1].w; if (big < 90.) continue; float gl = 0.; chipLight(t[0], t[1], t[2], t[3], float2(0.), tilt, gl); if (gl < .2) continue;
            float3 now = float3(t[3].xy, gl * min(big, 700.));
            // 离已经选中的太近，只留亮的那个
            int near = -1, low = 0; for (int j = 0; j < 4; j++) { if (best[j].z > 0. && length(best[j].xy - now.xy) < 62. * unit) near = j; if (best[j].z < best[low].z) low = j; }
            int to = near >= 0 ? near : low; if (now.z > best[to].z) best[to] = now;
        }
        if (kind == 16 || kind == 17) for (int i = 0; i < n && i < 6; i++) {
            float4 a = c[1 + i * 2], b = c[2 + i * 2]; bool round = a.w < 0.; float2 wob = (h2(float2(b.z * 917., 3.)) - .5) * (round ? .12 : .34) + tilt * .04; float top = 0., all = 0.; float2 at = float2(0.);
            for (int j = 0; j < 9; j++) { float2 q = (float2(j % 3, j / 3) - 1.) * (round ? float2(.42) : float2(a.w * .55, .5)) + .07; float gl = 0.; fire(stoneLight(q, a.w, b.xy, wob, tilt) * (round ? 1.3 : 1.15), gl); all += gl; if (gl > top) { top = gl; at = q; } }
            float3 now = float3(a.xy + turn(b.xy, at) * a.z, all / 9. * (round ? 2600. : 1100.)); int low = 0; for (int j = 0; j < 4; j++) if (best[j].z < best[low].z) low = j; if (now.z > best[low].z) best[low] = now;
        }
        int first = 0; for (int j = 1; j < 4; j++) if (best[j].z > best[first].z) first = j;
        for (int j = 0; j < 4; j++) best[j].z = best[j].z < 12. ? 0. : min(1., pow(best[j].z / 420., .4)) * (j == first ? 1. : .62);
        o.s0 = best[0]; o.s1 = best[1]; o.s2 = best[2]; o.s3 = best[3];
    }
    return o;
}

constant float3 SHELL[8] = { float3(.63, .58, .47), float3(.78, .75, .66), float3(.66, .72, .60), float3(.80, .68, .64),
                             float3(.58, .64, .62), float3(.86, .84, .74), float3(.70, .66, .50), float3(.62, .74, .70) };

// 墨在这种纸上怎么落：洇多远、干了边上深几分、蜡面漏几丝。三样都是零的纸不走这里。now 是刚落笔时洇到了几分
static float soak(texture2d_array<float> gly, float2 uv, uint pg, float2 lo, float cell, float3 habit, float A, float cov, float inner, float fb, float2 px, float size, float S, float now) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); float d = A;
    if (habit.x > 0.) {
        float big = smoothstep(30., 90., size), R = habit.x * size * (.030 + .012 * big) * (.35 + .65 * now), L = clamp(log2(max(R * S * 1.25, 1.)), 1., 4.), o = .5 * exp2(L) / 2048., m = .5 * exp2(ceil(L)) / 2048., far = 0.;
        for (int k = 0; k < 4; k++) far += .25 * gly.sample(s, clamp(uv + o * float2(k & 1 ? 1. : -1., k & 2 ? 1. : -1.), lo + m, lo + cell - m), pg, level(L)).x;          // 四下取平均，不然看得出方块
        float f = .5 + .05 * fb + .16 * vnoise(px / 5.) + .12 * vnoise(px / 14.);                    // 纸浆厚薄不匀
        float run = smoothstep(.06, .70, far + (f - .5) * (.34 + .10 * big)) * smoothstep(0., .10, far) * now; d *= .90 + .10 * f; d = max(d, run * (.42 + .30 * habit.x) * (1. - cov) + d * cov);
        if (big > .2 && habit.x > .5) {                                 // 大字外面再有一圈很淡的水
            float z = 0., w = 16. / 2048., q = 8. / 2048.; for (int k = 0; k < 4; k++) z += .25 * gly.sample(s, clamp(uv + w * float2(k & 1 ? 1. : -1., k & 2 ? 1. : -1.), lo + q, lo + cell - q), pg, level(4.)).x;
            d = max(d, smoothstep(.05, .30, z + (f - .5) * .05) * .09 * big * now);
        }
    }
    d *= 1. - habit.y * (1. - min(1., 2. * (1. - inner) + .25));
    return d * (1. - habit.z * .30 * smoothstep(.9, 2.2, vnoise(float2(px.x / 2.2, px.y / 9.)) * 1.4 + fb * .6));
}

fragment float4 glyphF(V i [[stage_in]], texture2d_array<float> gly [[texture(0)]], texture2d_array<float> tex [[texture(2)]], texture2d_array<float> ra [[texture(5)]], texture2d_array<float> rb [[texture(6)]], texture2d_array<float> ids [[texture(7)]], texture2d_array<float> fires [[texture(8)]],
                       constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]], constant float4 *hs [[buffer(3)]], const device float4 *cuts [[buffer(4)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constant float4 *q = m + i.mat * ST, *h = hs + int(i.row + .5) * HS; bool worn = h[0].w > -.5 && i.slip < .5;      // 换过字的材质
    int kind = worn ? 0 : int(q[0].w + .5); uint pg = uint(i.page + .5);
    float lb = max(0., -log2(i.scale)), near = smoothstep(.45, .85, u[0].z * u[0].w / 3.);
    float2 uv = i.uv; if (i.ext > 1.) uv = clamp(uv, i.lo + 1. / 2048., i.lo + i.cell - 1. / 2048.);
    if (i.dry >= 0) {                                                   // 手写的字，同一个字每次都差一点点
        float cell = i.cell * 2048.; float2 q = uv * 2048. / cell * 3.2 + i.seed * float2(1.7, 2.3);
        uv += float2(vnoise(q), vnoise(q + 31.7)) * cell * .010 / 2048.;
    }
    float2 two = gly.sample(s, uv, pg, level(lb)).xy; float cov = two.x, a = gly.sample(s, uv, pg, level(max(.55, lb))).x;
    float inner = gly.sample(s, uv, pg, level(max(2.4, lb + 1.))).x;
    constant float4 *sheet = u + ROW + int(i.row + .5) * EACH; float2 still = i.slip < .5 ? nailed(i.lp, sheet) : i.lp;
    bool more = added(sheet); if (more && sheet[3].w > 6.5 && sheet[3].w < 7.5 && under((i.pos.xy / u[0].w - corner(sheet, u[0].z)) / u[0].z, sheet, width(sheet, u)).leaf != i.leaf) return float4(0.);          // 让掀着的那半开盖住了
    Bed on; if (more && i.slip < .5) { on = bed(along(i.lp, sheet), i.leaf, sheet, pure(q), u[0].z * u[0].w, u); still = on.at; }
    float4 pap = more && i.slip < .5 ? plank(tex, i.mat, on, i.row, q, u) : photo(tex, i.mat, still, i.row, u); float fb = pap.w * near; float3 rel = pap.rgb / max(q[0].rgb, float3(.02));
    if (h[1].w > -.5 && i.ink != 2 && i.slip < .5) rel = mix(rel, float3(1.), fract(h[4].w));                    // 小字底下的花纹淡了，字也少沾一点花纹的颜色
    if (pure(q)) rel = float3(1.);
    bool mine = i.ink == 1 || i.ink == 5 || i.ink == 4, ai = i.ink == 3; float2 px = still * PXPT;
    float3 tone = ai ? (h[5].w < -.5 && h[5].w > -1.5 ? gilt(q[3].w > .5) : q[3].rgb) : i.slip < .5 && (worn || kind != 1 && kind != 3) ? (mine ? h[5].rgb : h[4].rgb) : mine ? q[2].rgb : q[1].rgb, col; float depth = q[1].w;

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
        float bite = kind == 4 ? .05 : sheet[3].w > 4.5 && sheet[3].w < 5.5 ? .16 : i.ink == 2 ? .16 : .11;
        float e = saturate((a - .5 + bite * fb * .5 * a * (1 - a) * 4.) / .42 + .5);
        float d = depth * (1. + .05 * vnoise(px / 26.)) * (1. - .08 * (1. - inner));
        if (kind == 2) d *= .96 + .05 * clamp(fb, -2., 1.);             // 绢：墨留在丝线高处
        a = mix(cov, e, near) * d; col = tone * (.65 + .35 * rel);
        float3 habit = q[5].rgb; int hand = int(h[0].w + .5);
        if (habit.x + habit.y + habit.z > 0. && near > 0. && (!worn || hand == 3 || hand == 20)) a = mix(a, soak(gly, uv, pg, i.lo, i.cell, habit, a, cov, inner, fb, px, i.size, u[3].x, i.ink == 2 && i.age < 1.5 ? 1. - pow(1. - i.age / 1.5, 2.4) : 1.), near);
    }
    if (i.dry > 0 && kind != 3) {                                       // 毛笔：越写越枯。毛一根根干掉，露出纸；字小的只变淡，不断开。螺钿是拼的，没有枯笔
        float grain = clamp(fb, -2., 2.) * .13 + vnoise(px / 1.7) * .05;
        float keep = smoothstep(i.dry - .13, i.dry + .13, two.y + grain * (.35 + i.dry));
        a *= mix(1., keep, saturate(i.dry * 9.) * near);
        if (kind != 1 && kind != 3) a *= 1. - i.dry * (1.2 - two.y) * mix(1.5, .34, smoothstep(50., 110., i.span));
    }
    float shine = 0, blaze = 0; float2 to = still - u[7].xy; float held = abs(u[7].z - i.row) < .5 ? max(0., u[7].w) : 0.;
    if (worn && i.ink != 2) {                                           // 小字也照那种材质落笔：金属是烫的，凉下来才亮；墨和颜料湿的时候深
        int hk = int(h[0].w + .5); float w = max(u[7].w < -.5 ? 0. : i.wet * near, held * exp(-dot(to, to) / 1500.) * .8); bool hotly = hk == 24 || hk == 14 || hk == 16 || hk == 17 || hk == 0 || hk == 7 || hk == 8;
        if (hotly && w > 0.) { float t = w * w; col = mix(col, saturate(gam(glow(mix(900., 1650., t)) * 1.4)), saturate(t * 1.6)); }
        else if (w > 0.) col *= 1. - .3 * w;
    }
    if (i.wet > .001 && near > 0) {                                     // 刚写下：水还鼓着，迎光的一边亮一线
        float2 o = float2(3.5, 4.5) / 2048.; float w = i.wet * near;
        float up = gly.sample(s, uv - o, pg, level(1.6)).x, dn = gly.sample(s, uv + o, pg, level(1.6)).x;
        if (kind != 1 && kind != 3) col *= 1 - .42 * w;
        shine = saturate(dn - up) * w * .20 * cov;
    }
    float3 under = float3(0.); float veil = 0.;                         // 垫在小字底下的：烧焦的边、洇开的水、没扫掉的金箔
    if (i.relief < -.5 && i.age < BODY && (worn || i.ink != 2 || q[5].x < .4) && i.ink != 3 && i.ink <= 5 && near > 0) {
        float wide = gly.sample(s, uv, pg, level(3.6)).x;
        smallMove(worn ? int(h[0].w + .5) : -1 - kind, i.age, i.seed, px, (uv - i.lo) / i.cell, cov, wide, q[3].w > .5, col, a, under, veil);
    }
    a = saturate(a); float3 out = col * a + shine; veil = saturate(veil) * near; out += under * veil * (1. - a); a = a + veil * (1. - a);
    if (worn && i.relief > -.5 && i.ink <= 2 && near > 0) {             // 大字：按那门手艺做出来。只记下它把底变暗、变亮了多少，叠在旁边的字上也不脏
        Craft c = craft(tex, ra, rb, i.mat, still, i.row, i.pos.xy / u[0].w, u, h);
        c.page = uint(i.relief + .5); c.at = i.uv; c.scale = float2(i.cell / (i.span * PXPT)); c.lo2 = i.lo + .5 / 1024.; c.hi2 = i.lo + i.cell - .5 / 1024.;
        c.burn = fires; c.age = i.age; c.time = u[1].x; c.wide = i.span * PXPT; c.body = i.size * PXPT; c.unit = clamp(c.body / 420., .5, 1.15); c.press = held * exp(-dot(to, to) / (2000. * c.unit * c.unit)); c.rub = u + (abs(u[8].w - i.row) < .5 ? 8 : 16);
        c.org0 = px - (i.uv - i.lo) / c.scale; c.px1 = PXPT / (u[0].z * u[0].w); c.ids = ids; c.leaf = uint(i.relief + .5); c.fine = float2(4096.); bool stone = c.hd.kind >= 15 && c.hd.kind <= 17;
        // 钻石还没切好，先是一块没开的暗料（镶钻的先是金字），切好了慢慢亮起来；位子不够、切不了的一直是银字
        float grow = 1.; float3 raw = c.hd.kind == 15 ? c.hd.c1 * .14 : c.hd.c1;
        if (stone) {
            c.cut = cuts + (i.gem < 0 ? 0 : i.gem);
            if (i.gem < 0) { c.hd.kind = 14; stone = false; }
            else if (c.cut[0].y < .5) { c.hd.kind = 14; c.hd.c1 = raw; stone = false; }
            else { float dt = u[1].x - c.cut[0].w; grow = u[1].x <= 0. || dt < 0. ? 1. : smoothstep(0., .5, dt); }
        }
        float have = smoothstep(.2, .5, c.A(px).y), ready = have * near; // 还没量好的先按平常的写法画，淡淡一个字影
        out *= mix(.42, 1., have); a *= mix(.42, 1., have);
        if (i.layer > .5 && (ready <= 0 || c.SD(px) < -2.)) return float4(0.);
        if (ready > 0) {
            float3 b0, t = gam(c.shade(px, b0)); b0 = gam(b0);
            if (stone && grow < 1.) { Craft d = c; d.hd.kind = 14; d.hd.c1 = raw; float3 b1; t = mix(gam(d.shade(px, b1)), t, grow); }
            if (stone) { float un = c.cut[0].z; float2 w = px - c.org0; float g = star(w, i.s0, un, c.px1) + star(w, i.s1, un, c.px1) + star(w, i.s2, un, c.px1) + star(w, i.s3, un, c.px1); g *= grow; t = 1. - (1. - saturate(t)) * (1. - saturate(float3(1., .99, .965) * g * 1.3)); blaze = h[5].w * smoothstep(.35, 1., g) * ready; }
            float2 e = (min(i.uv - i.lo, i.lo + i.cell - i.uv) / i.cell + (i.ext - 1.) * .5) / i.ext;
            if (i.layer > .5) { out = t * c.cvr * ready; a = c.cvr * ready; } else {
            t = mix(b0, t, smoothstep(0., .04, min(e.x, e.y))); float3 z = (b0 - t) / max(b0, .004); float a2 = saturate(max(max(z.x, c.over * smoothstep(0., .04, min(e.x, e.y))), max(z.y, z.z)));
            out = mix(out, max(t - (1. - a2) * b0, 0.), ready); a = mix(a, a2, ready); }
        }
    }
    float fade = i.alpha * (i.ink == 5 ? .55 : i.ink == 4 ? .5 : i.ink == 6 ? .86 : 1.);
    float4 page = sheet[1]; float y = i.lp.y - page.w;          // 翻出这一卷上下边的不画
    if (more) { fade *= pure(q) && sheet[3].w < 5.5 ? 1. - saturate(i.dim / .609) : 1.; if (!pure(q)) out *= 1. - i.dim; if (sheet[3].w > 7.5 || page.z == 1. && sheet[3].w > 5.5 && sheet[3].w < 6.5) fade *= 1 - (1 - u[1].z) * smoothstep(744., 784., y + u[3].w); if (sheet[3].w > 6.5 && sheet[3].w < 7.5) y = 1.; }
    else if (sheet[3].w > 2.5) { float e = u[0].z * u[0].w; fade *= saturate((y - 66.) * e + .5) * saturate((sheet[3].z - y) * e + .5); }          // 四面有框的，出了框就裁掉
    else if (page.z == 1 && h[5].w < -1.9) fade *= 1 - (1 - u[1].z) * saturate(-2. - h[5].w) * smoothstep(792., 822., y);             // 玻璃主题：工具栏在的时候一直铺到底，从玻璃底下过
    else if (page.z == 1) fade *= 1 - (1 - u[1].z) * smoothstep(744., 784., y + u[3].w);      // 白页的字到了印章那里就淡进纸里，不压着印章；键盘起来，印章抬高多少它也抬高多少
    fade *= step(0., y) * step(y, u[3].y);
    return float4(out * night(u, q) + float3(1., .99, .965) * blaze, a) * fade;       // 屏幕亮得过白纸时，钻石的闪光真的比纸亮；别处一点不变
}

// ---- 卷子 ----

// ---- 纸条 ----
// 从书上裁下来的一条：那本书的纸，边是撕的，底下压着一层薄影
struct Strip { float4 rect, line, from; float row, mat, seed, look; };
struct SV { float4 pos [[position]]; float2 lp; uint id [[flat]]; };
static float box(float2 p, float4 r, float rad);
static float line1(float d, float hw, float s);

vertex SV stripV(uint vid [[vertex_id]], uint iid [[instance_id]], const device Strip *all [[buffer(0)]], constant float4 *u [[buffer(1)]]) {
    Strip g = all[iid]; int r = ROW + int(g.row + .5) * EACH; float2 c = float2(vid & 1, vid >> 1), lp = g.rect.xy - 14. + c * (g.rect.zw + 28.);
    float t = g.from.w <= 0. ? 1. : clamp((u[1].x - g.from.z) / g.from.w, 0., 1.), e = 1. - pow(1. - t, 3.);
    float2 p = u[r].xy + (lp + g.from.xy * (1. - e) - float2(0, u[r + 1].w)) * u[0].z;
    if (added(u + r)) { constant float4 *q = u + r; float2 org = corner(q, u[0].z); float mid = g.rect.y + g.rect.w * .5, lift = 0.; int leaf = 0; if (q[3].w > 6.5 && q[3].w < 7.5) { float n = floor(mid / 874.); lift = n * 874. - q[1].w; leaf = int(n) * 2 + (mid - n * 874. > SEAM ? 1 : 0); } p = org + above((p - org) / u[0].z - float2(0., lift), leaf, q, width(q, u)).xy * u[0].z; }
    SV o; o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1); o.lp = lp; o.id = iid; return o;
}
fragment float4 stripF(SV i [[stage_in]], const device Strip *all [[buffer(0)]], texture2d_array<float> tex [[texture(2)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    Strip g = all[i.id]; float2 lp = i.lp; float s = u[0].z * u[0].w; int mat = int(g.mat + .5); constant float4 *q = m + mat * ST; bool dark = q[3].w > .5;
    // 撕出来的边：大处慢慢弯，小处起毛，咬进去两三点
    float2 w = lp + g.seed * float2(3.1, 7.7); float n = vnoise(w * .085) * .9 + vnoise(w * .42) * .7 + vnoise(w * 1.7) * .45;
    float d = box(lp, g.rect, 1.) + 1.5 + n, a = saturate(.5 - d * s);
    float4 c = photo(tex, mat, lp + g.seed * float2(1.3, 2.1), 0., u); float3 v = g.look > 0. ? floorColor(c.rgb, g.look) : c.rgb;
    float rim = smoothstep(-1.5, -.1, d); v = dark ? mix(v, float3(.81, .82, .84), rim * .42) : mix(v, saturate(v * 1.05 + .02), rim * .8);          // 撕口露出纸芯，浅一点
    // 出处底下一道点线
    bool flat = g.line.w < .5; float at = flat ? lp.x : lp.y, off = flat ? abs(lp.y - g.line.y) : abs(lp.x - g.line.x); float2 end = flat ? g.line.xz : g.line.yz;
    if (at > end.x && at < end.y) v = mix(v, q[1].rgb, line1(off, .45, s) * step(fract(at / 3.4), .46) * .5);
    float s1 = 1. - smoothstep(-1.5, 2.2, box(lp - float2(0., .7), g.rect, 1.) + n * .6 + .6), s2 = 1. - smoothstep(-5., 8., box(lp - float2(0., 3.2), g.rect, 3.)), sh = (1. - (1. - s1 * .30) * (1. - s2 * .17));
    constant float4 *sheet = u + ROW + int(g.row + .5) * EACH; float y = lp.y - sheet[1].w, in = sheet[3].w > 2.5 && sheet[3].w < 4.5 ? step(66., y) * step(y, sheet[3].z) : 1.;          // 四面有框的，出了框就裁掉
    return float4(v * night(u, q) * a, a + (1. - a) * sh) * in;
}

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
static float3 rules(float3 v, float2 lp, constant float4 *r, bool dark, bool bare, bool gold, float s, constant float4 *u) {
    float d = -lp.x, g0 = r[2].x, gp = r[2].y, end = r[2].z; bool book = r[1].z > 2.5;
    float y0 = book ? 186.7 : 83., y1 = book ? 770. : 777., q = (d - g0) / gp, n = floor(q + .5), a = 0.;
    if (lp.y > y0 && lp.y < y1 && d > g0 - 1. && d < end + 1. && !(n == 1. && !book)) a = line1((q - n) * gp, book ? .5 : .42, s);
    if (d < end) { a = max(a, line1(lp.y - y0, book ? .5 : .55, s)); a = max(a, line1(lp.y - y1, book ? .5 : .55, s)); }
    float w = vnoise(lp * 1.1) * .5 + vnoise(lp * .31) * .5;
    if (!book) return mix(v, gold ? (dark ? float3(.36, .29, .18) : float3(.80, .66, .42)) : dark ? float3(.375, .375, .395) : r[4].z > 0. ? hue(r[4].z) : float3(.70, .36, .28), a * saturate(.72 + .28 * w));
    if (d < end + 8.6) { a = max(a, line1(lp.y - (y0 - 6.7), 2., s)); a = max(a, line1(lp.y - (y1 + 6.7), 2., s)); }
    if (lp.y > y0 - 8.6 && lp.y < y1 + 8.6) a = max(a, line1(d - end - 6.7, 2., s));
    a *= saturate(1.02 + .55 * w - .35 * smoothstep(.55, .8, vnoise(lp * .47 + 40.)));
    v = mix(v, dark ? float3(.62, .56, .44) : float3(.19, .165, .14), a * .84);
    return bare ? v : v * (1. - (.32 * exp(-d / 11.) + .13 * exp(-d / 50.)) * (1. - u[1].z * .5));   // 书脊那边暗下去
}

// 横排的格线和边框，w 是那两格，y 是在屏幕上多高
static float3 hue(float n) { int c = int(n + .5); return float3(c >> 16, (c >> 8) & 255, c & 255) / 255.; }
static float3 ruled(float3 v, float2 lp, float y, constant float4 *r, constant float4 *ends, float s, constant float4 *u) {
    constant float4 *w = r + 3; int kind = int(w[0].w + .5); float x = lp.x + 402., P = w[0].y, y1 = w[0].z, a = 0., b = 0., x0 = kind == 4 ? 22. : kind == 3 ? 24. : kind == 1 ? 17. : -1e4;
    float g = vnoise(lp * 1.1) * .5 + vnoise(lp * .31) * .5, wear = kind == 4 ? saturate(1.02 + .55 * g - .35 * smoothstep(.55, .8, vnoise(lp * .47 + 40.))) : saturate(.78 + .3 * g);
    float foot = 1. - (1. - u[1].z) * smoothstep(744., 784., y + u[3].w), n = floor((lp.y - w[0].x) / P + .5), at = w[0].x + n * P;
    float4 z = *ends; bool title = (at > z.x + 1. && at < z.y - 1.) || (at > z.z + 1. && at < z.w - 1.);
    if (n > -.5 && !title && x > x0 && x < 402. - x0) a = line1(lp.y - at + .4, kind == 4 ? .45 : .4, s) * w[1].x;
    if (kind > 2) {
        a *= step(66.6, y) * step(y, y1 - P * .5);
        if (kind == 4) {                                                // 里细外粗，跟竖排的那几道一样
            bool in = y > 65. && y < y1 + 1., mid = x > 21.5 && x < 380.5, out = x > 13.3 && x < 388.7 && y > 56.8 && y < y1 + 9.2;
            if (mid) b = max(line1(y - 65.5, .5, s), line1(y - y1 - .5, .5, s));
            if (in) b = max(b, max(line1(x - 22., .5, s), line1(x - 380., .5, s)));
            if (out) b = max(b, max(max(line1(y - 58.8, 2., s), line1(y - y1 - 7.2, 2., s)), max(line1(x - 15.3, 2., s), line1(x - 386.7, 2., s))));
        } else {                                                        // 左右的边线是先拉好的，比字长出一截
            if (y > 43.5 && y < y1 + 15.9) b = max(max(line1(x - 24., .5, s), line1(x - 19.5, .5, s)), max(line1(x - 378., .5, s), line1(x - 382.5, .5, s)));
            if (x > 12. && x < 390.) b = max(b, max(line1(y - 65.5, .55, s), line1(y - y1 - .5, .55, s)));
        }
    } else if (r[6].w > 1.5 && r[6].w < 2.5) {                           // 花笺：线只画在每一张里，纸外面没有
        float i = floor((lp.y - 40.) / 796.), top = 40. + i * 796., yy = lp.y - top - 17., m = floor(yy / P + .5); a = m > -.5 && m < y1 + .5 && !title && x > 15. && x < 387. ? line1(yy - m * P + .4, .4, s) * w[1].x : 0.; bool on = lp.y > top + 1. && lp.y < top + 779.;
        b = on ? kind == 2 ? line1(x - 39., .5, s) : max(line1(x - 26., .5, s), line1(x - 376., .5, s)) : 0.; if (!on) a = 0.; a *= foot; b *= foot;
    } else if (kind == 2) { a *= foot; b = line1(x - 39., .5, s); }
    else { a *= foot; b = max(line1(x - 17., .5, s), line1(x - 385., .5, s)) * foot; }
    return mix(mix(v, hue(w[1].z), a * wear), hue(w[1].w), b * w[1].y * wear);
}
// 手卷横过来：一章的末尾放卷末那幅山水。题目那一段从画的上沿算起
static float after(float2 lp, constant float4 *ends, texture2d_array<float> land, constant float4 *u) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); float lod = max(0., -log2(u[0].z * u[0].w / PXPT)) + 1.22, o = 0.; float4 z = *ends;
    for (int i = 0; i < 2; i++) { float top = i ? z.z : z.x; float2 a = float2((lp.x + 402.) / 402., (lp.y - top - 14.) / 375.); if (top > -9e4 && top < 9e5 && a.x > 0. && a.x < 1. && a.y > 0. && a.y < 1.) o = max(o, land.sample(s, a, 0, level(lod)).x); }
    return o;
}

fragment float4 paperF(B i [[stage_in]], texture2d_array<float> tex [[texture(2)]], texture2d_array<float> land [[texture(3)]], texture2d_array<float> hill [[texture(4)]],
                       texture2d_array<float> ra [[texture(5)]], texture2d_array<float> rb [[texture(6)]], texture2d<float> rope [[texture(9)]], texture2d<float> art [[texture(10)]], texture2d<float> prints [[texture(11)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]], constant float4 *hs [[buffer(3)]]) {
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
    float rough = 1.;
    if (in > 0) {
        constant float4 *q = m + mat * ST; bool more = added(r), dark = q[3].w > .5; float2 still = nailed(lp, r), flat = lp; Spot spot; Bed on; spot.dim = 0.;
        if (more) {                                                     // 弯着、折着、掀着的：先找到这一点是纸的哪里
            float2 org = corner(r, k), s2 = (p - org) / k; spot = under(s2, r, width(r, u)); bool album = r[3].w > 6.5 && r[3].w < 7.5;
            flat = sheeted(r) ? float2(spot.p.x, spot.p.y + (album ? 0. : r[1].w)) : float2((r[0].x - org.x) / k - spot.p.x, spot.p.y); on = bed(flat, spot.leaf, r, pure(q), k * px, u); on.in *= spot.there; still = on.at;
        }
        float4 c = more ? plank(tex, mat, on, float(at), q, u) : photo(tex, mat, still, float(at), u); constant float4 *h = hs + at * HS;
        if (r[6].w > .5) c.rgb = letter(c.rgb, photo(tex, mat, still + float2(217., 331.), float(at) + 3., u).rgb, more ? flat : still, lp, on, spot.leaf, r, k * px, prints, u);          // 花笺：衬纸、一张张小纸、印的淡画
        if (h[1].w < -2.5) { float y = mix(p.y / u[0].y, (p.y - b.y) / b.w, saturate(u[1].z)); c.rgb = dusk(float2(p.x / u[0].x, y), h[2].w); }          // 走近了铺满屏幕，不跟着纸走；看全部时每本书一小片
        if (h[1].w > -.5) {                                             // 新的底：走近了照着光画
            float w = close(u); float3 far = floorColor(c.rgb, h[2].w); if (w > 0) { Craft g = craft(tex, ra, rb, mat, still, float(at), p, u, h); far = mix(far, gam(g.ground(still * PXPT)), w); }
            // 过了题目，花纹就淡下去，让小字好读；走近下一章的题目，又浓起来。深底再沉一点，浅底再亮一点，字更跳得出来
            float run = more ? (sheeted(r) ? flat.y : flat.x) : r[1].z == 1 ? lp.y : -lp.x; float2 off = max(smoothstep(float2(-12.), float2(44.), run - h[6].yw), smoothstep(float2(-12.), float2(44.), h[6].xz - run));
            far = mix(far, saturate(q[0].rgb * (dark ? .76 : 1.12)), fract(h[4].w) * min(off.x, off.y)); c.rgb = far;
        }
        float d = (more ? 0. : r[3].w > .5 && r[3].w < 1.5 ? after(lp, h + 6, land, u) : scene(lp, r, land, hill, u)) * (q[4].w > 1.9 ? q[4].w - 2. : q[4].w);
        float3 v = dark ? mix(c.rgb, q[4].rgb, saturate(d)) : c.rgb * (1 - saturate(d) * (1 - q[4].rgb));
        if (more) {
            bool album = r[3].w > 6.5 && r[3].w < 7.5; if (album && on.across > .5 && !pure(q)) {} else if (album && !pure(q)) v *= float3(1.03, 1.05, 1.05);          // 托纸比画心浅一点
            float4 pic = float4(0.); if (album && spot.leaf == 1 && r[6].x > .5) { constexpr sampler ps(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 z = float2(art.get_width(), art.get_height()), a = float2(362., 349.); float j = max(a.x / z.x, a.y / z.y); float2 w = a / j / z; pic = float4(art.sample(ps, (1. - w) * float2(.45, .8) + w * (flat - float2(20., 429.)) / a, level(max(0., -log2(j * k * px)))).rgb, 1.); }
            v = dressed(v, flat, on, r, h + 6, pure(q), spot.dim, k * px, pic, u);
        } else if (r[1].z > 1.5) v = rules(v, lp, r, dark, pure(q), h[5].w < -.5 && h[5].w > -1.5, k * px, u);
        else if (r[3].w > .5) v = ruled(v, lp, lp.y - r[1].w, r, h + 6, k * px, u);
        float yy = lp.y - r[1].w, e = min(yy, H - yy); v *= 1 - u[1].z * (.20 * (1 - smoothstep(5., 9., e)));   // 远看时上下的镶边
        // 圈起来的字：纸上润了一片；AI 在想的时候，一道光从右往左走过去
        int sel = int(u[2].w);
        if (sel > 0) {
            float d = 1e4, x0 = 1e4, x1 = -1e4;
            for (int j = 0; j < sel; j++) { float4 z = u[SEL + j]; d = min(d, box(p, z, 5.)); x0 = min(x0, z.x); x1 = max(x1, z.x + z.z); }
            float a = saturate(.5 - d * px * .5), w = 1., t = u[1].y;
            if (t >= 0) { float g = (x1 - p.x + p.y * .15) / max(x1 - x0, 60.) - mix(-.3, 1.6, t); w += 1.6 * exp(-g * g * 22.); }
            float3 z = dark ? v + float3(.075, .070, .055) * w : v * (1 - float3(.075, .115, .160) * w);
            bool gold = h[5].w < -.5; if (gold) z = mix(v, dark ? float3(1., .859, .596) : float3(.937, .851, .659), saturate((dark ? .19 : .60) * w));      // 黄金主题：圈起来的一句垫一层淡金
            if (h[5].w < -1.5) z = mix(v, float3(dark ? 1. : 0.), saturate(.10 * w));                       // 玻璃主题：只垫一层黑白的淡底
            v = mix(v, z, a);
            float ln = saturate(1. - abs(d) * px * .6); if (!gold) v = mix(v, float3(.66, .27, .20), ln * .55 * (t >= 0 ? .4 : 1.));
        }
        if (more) {
            v = corded(v, flat, r, pure(q), spot.dim, k * px, rope, u); if (!pure(q)) { v *= 1. - spot.dim; v = mix(table(int(r[3].w + .5) - 1), v, on.in); }
        }
        col = mix(col, v * night(u, q), in); if (pure(q)) rough = 1. - in;
    }
    float2 cell = floor(p * px); float dn = hash2(cell) - .5;
    return float4(col + dn * rough / 255., 1);
}
