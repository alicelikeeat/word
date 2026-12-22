#include <metal_stdlib>
using namespace metal;

// 整张纸是一面液体，每个字是浮在上面的一片。
// 位移全在顶点着色器里算，CPU 不管单个字；水静下来就停止绘制。

struct Inst {
    float2 from, to, uv;
    float page, ink, t0, dur, a0, a1, mat, adv;
};
// ink：0 书，1 你写的，2 题目，3 AI 新写的，4 退回的改动，5 还没上屏的拼音

// u[0] 视图宽高、镜头；u[1] 缩放、时间、按压、柔软度；u[2] 手指、速度
// u[3] 字格尺寸、字格 uv、笔尖偏移；u[4] 涟漪数、色池数、像素比、光
// u[29] 圈选块数；u[30..32] 圈选的矩形，屏幕坐标
// u[5..12] 涟漪 (x, y, 开始时间, 力度)，纸面坐标；u[13...] 色池：两格一个
// u[33] 光的方向、水流的相位、玻璃多透；u[34..35] 手指底下那滴：头和尾 (x, y, 半径)
constant int RIP = 5, POOL = 13, SEL = 29, OPT = 33, TOUCH = 34, ST = 10;

struct V { float4 pos [[position]]; float2 uv; float2 wp; float page; float ink; float alpha; float lift; int mat [[flat]]; };

// 用整数算，编译器怎么重排浮点都不会在格子边上裂开
static float hash(float2 p) {
    uint a = uint(int(floor(p.x * 10 + .5))) * 1597334677u, b = uint(int(floor(p.y * 10 + .5))) * 3812015801u;
    uint h = a ^ b; h = (h ^ (h >> 15)) * 2246822519u; h = (h ^ (h >> 13)) * 3266489917u; h ^= h >> 16;
    return float(h & 0xffffffu) / 16777216.;
}
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y);
}
static float fbm(float2 p) { return noise(p) * .5 + noise(p * 2.1 + 7) * .3 + noise(p * 4.3 + 3) * .2; }

// 液面在屏幕某点把东西推开多少；z 是抬起的高度
static float3 flow(float2 p, constant float4 *u) {
    float k = u[1].x, now = u[1].y, press = u[1].z, soft = u[1].w;
    float2 out = 0; float lift = 0;
    float2 d = p - u[2].xy; float r = length(d) + .001;
    float g = exp(-r * r / 9000.);
    out += d / r * press * 24. * g * smoothstep(0., 26., r);
    lift += press * g;
    out -= clamp(u[2].zw * .011, -26., 26.) * exp(-r * r / 42000.) * press;
    int n = int(u[4].x);
    for (int i = 0; i < n; i++) {
        float4 q = u[RIP + i];
        float age = now - q.z;
        if (age < 0 || age > 2.4) continue;
        float2 e = p - (q.xy * k + u[0].zw); float l = length(e) + .001;
        float x = (l - age * 250.) / 38.;
        float w = q.w * exp(-x * x) * exp(-age * 1.7);
        out += e / l * w; lift += w * .02;
    }
    return float3(out * soft, lift * soft);
}

// 一个字此刻在屏幕哪里、多大、多实。字和它脚下那滴水共用，所以永远在一起
struct Place { float2 c, push; float s, a, lift; };
static Place place(Inst g, float2 mid, constant float4 *u, constant float4 *m) {
    float k = u[1].x, now = u[1].y;
    float t = g.dur <= 0 ? 1 : clamp((now - g.t0) / g.dur, 0., 1.);
    float e = 1 - pow(1 - t, 3.);
    float back = t - 1;
    float over = 1 + 1.7 * back * back * back + .7 * back * back;      // 稍微冲过头再回来
    Place o;
    o.a = mix(g.a0, g.a1, e);
    float2 c = (mix(g.from, g.to, over) + mid) * k + u[0].zw;
    float soft = m[int(g.mat) * ST + 6].x;
    float3 f = flow(c, u);
    o.s = 1 + .30 * f.z * soft; o.lift = f.z; o.push = f.xy * soft;
    float rise = 0;
    if (g.a0 < g.a1) { o.s *= mix(.35, 1., over); rise = (1 - e) * 16; }  // 从水下浮上来
    if (g.a1 < g.a0) { o.s *= mix(1., .45, e); rise = e * 14; }           // 沉下去
    o.c = c + o.push + float2(0, rise * k);
    return o;
}

vertex V glyphV(uint vid [[vertex_id]], uint iid [[instance_id]],
                const device Inst *inst [[buffer(0)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    Inst g = inst[iid];
    float k = u[1].x;
    float2 c01 = float2(vid & 1, vid >> 1);
    Place o1 = place(g, float2(10, -8), u, m);
    float2 q = (c01 * u[3].x - u[3].zw - float2(10, -8)) * k * o1.s;
    float ang = o1.push.x * .006; float2 sc = float2(sin(ang), cos(ang));
    q = float2(q.x * sc.y - q.y * sc.x, q.x * sc.x + q.y * sc.y);
    float2 p = o1.c + q;
    V o;
    o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1);
    o.uv = g.uv + c01 * u[3].y;
    o.wp = (p - u[0].zw) / k;
    o.page = g.page; o.ink = g.ink; o.alpha = o1.a; o.lift = o1.lift; o.mat = int(g.mat);
    return o;
}

// ---- 每个字脚下的一滴水：都画进一张高度图，靠得近的自己融成一片 ----
struct D { float4 pos [[position]]; float2 q; float w; float tint; };
constant float2 DROP = float2(46, 42);
vertex D dropV(uint vid [[vertex_id]], uint iid [[instance_id]],
               const device Inst *inst [[buffer(0)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    Inst g = inst[iid];
    float2 q = float2(vid & 1, vid >> 1) * 2 - 1;
    Place o1 = place(g, float2(g.adv * .5, -7.5), u, m);
    float2 p = o1.c + q * DROP * u[1].x * mix(1., o1.s, .5);
    D o;
    o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1);
    o.q = q; o.w = o1.a * o1.a * clamp(g.adv / 20., .3, 1.2);
    int ink = int(g.ink + .5);
    o.tint = ink == 1 || ink == 5 ? 1 : ink == 3 ? -1 : 0;
    return o;
}
fragment float4 dropF(D i [[stage_in]]) {
    float f = max(0., 1 - dot(i.q, i.q)); f = f * f * f * i.w;
    return float4(f, f * max(i.tint, 0.), f * max(-i.tint, 0.), 0);
}

fragment float4 glyphF(V i [[stage_in]], texture2d_array<float> tex [[texture(0)]],
                       constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constant float4 *q = m + i.mat * ST;
    uint pg = uint(i.page + .5);
    float metal = q[0].w, facet = q[1].w, bleed = q[2].w, sparkle = q[3].w, glow = q[4].w, rainbow = q[5].w;
    float a = tex.sample(s, i.uv, pg).r;
    int ink = int(i.ink + .5);
    float3 col = ink == 1 || ink == 5 ? q[2].rgb : ink == 3 ? q[3].rgb : ink == 4 ? mix(q[2].rgb, float3(.85, .6, .1), .7)
               : ink == 2 ? mix(q[0].rgb, q[4].rgb, mix(.42, .22, q[6].w)) : q[0].rgb;
    float alpha = a;
    if (metal + facet + bleed + glow > 0.01) {
        float far = saturate(u[1].x * 1.6 - .5);                       // 缩远了就不做细节
        float b = tex.sample(s, i.uv, pg, level(2.6)).r;
        float w = u[3].y * .045;
        float2 n = float2(tex.sample(s, i.uv + float2(w, 0), pg, level(2.)).r - tex.sample(s, i.uv - float2(w, 0), pg, level(2.)).r,
                          tex.sample(s, i.uv + float2(0, w), pg, level(2.)).r - tex.sample(s, i.uv - float2(0, w), pg, level(2.)).r);
        float shine = u[4].w + i.lift * 2.5;
        if (metal > 0) {
            float t = .5 - (n.x * .7 + n.y) * 1.5 + .28 * sin((i.wp.x * .8 + i.wp.y) * .045 + shine);
            float3 ramp = t < .5 ? mix(col * .38, col, saturate(t * 2)) : mix(col, q[1].rgb, saturate(t * 2 - 1));
            col = mix(col, ramp, metal * far);
        }
        if (facet > 0) {
            float2 g = i.wp / 3.6, id = floor(g), f = fract(g); float best = 9; float2 who = 0;
            for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) {
                float2 o = float2(x, y), h = float2(hash(id + o), hash(id + o + 31.7)); float d = length(o + h - f);
                if (d < best) { best = d; who = id + o; }
            }
            float r = hash(who + 3.1), tw = .5 + .5 * sin(r * 40 + shine * 3);
            float3 fac = mix(col * .78, q[1].rgb, r * .7 + tw * .3);
            fac += rainbow * .15 * cos(6.28 * (r + shine * .1 + float3(0, .33, .67)));
            col = mix(col, fac, facet * far);
        }
        if (sparkle > 0) {
            float2 g = i.wp / 7., id = floor(g), c = fract(g) - .5; float r = hash(id + 9.7);
            float on = pow(max(0., sin(r * 60 + shine * 2)), 18.);
            col += sparkle * on * far * exp(-dot(c, c) * 26) * 1.6;
        }
        if (bleed > 0) {
            float f = fbm(i.wp * .33), fine = noise(i.wp * 1.7);
            float load = smoothstep(.30, .72, fbm(i.wp * float2(.035, .055) + 11));    // 笔里的墨有多有少
            float wet = smoothstep(.30 + .22 * f, .62 + .1 * fine, max(a, b * 1.25));
            alpha = mix(a, max(a * (.62 + .5 * f), wet * (.55 + .5 * f)), bleed * far);
            alpha = max(alpha, b * bleed * far * (.10 + .55 * load * f));            // 湿的地方洇开
            alpha *= mix(1., .72 + .28 * load, bleed * far);
            col = mix(col, q[1].rgb, bleed * far * (.55 * smoothstep(.45, .8, f) + .5 * (1 - load)) * .8);
        }
        if (glow > 0) {
            float h = saturate(b * 1.3) * glow * .5;
            float cover = max(alpha, h * (1 - alpha));
            col = mix(q[0].rgb, col, saturate(alpha / max(cover, .001)));
            alpha = cover;
        }
    }
    if (ink == 5) alpha *= .55;
    // 字浮在玻璃上面，底下落一点影子
    float under = tex.sample(s, i.uv - float2(.0005, .0021) * (1 + i.lift * 3), pg, level(1.4 + i.lift * 1.5)).r;
    float sh = under * mix(.09, .5, q[6].w) * (1 + i.lift);
    float keep = i.alpha * mix(.20, 1., smoothstep(.36, .60, u[1].x));  // 远看时正文淡下去，让题目站出来
    alpha *= keep; sh *= keep * (1 - alpha);
    return float4(saturate(col) * alpha, alpha + sh);
}

struct B { float4 pos [[position]]; float2 p; };
vertex B paperV(uint vid [[vertex_id]], constant float4 *u [[buffer(1)]]) {
    float2 c = float2((vid << 1) & 2, vid & 2);
    B o; o.pos = float4(c * float2(2, -2) + float2(-1, 1), 0, 1); o.p = c * u[0].xy; return o;
}

static float box(float2 p, float4 r, float rad) {
    float2 h = r.zw * .5; rad = min(rad, min(h.x, h.y));
    float2 q = abs(p - r.xy - h) - h + rad;
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - rad;
}
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }

// 每个宇宙是一汪玻璃水：离边多远（里面是负的），靠近的几汪会融到一起
static float pools(float2 p, constant float4 *u, thread float *w, thread int *mi) {
    float k = u[1].x, d = 1e4; int n = int(u[4].y);
    float2 wp = (p - u[0].zw) / k;
    float wob = (sin(wp.x * .013 + 1.) + sin(wp.y * .016 + 2.3) + sin((wp.x - wp.y) * .008)) * 6 * k;
    for (int j = 0; j < n; j++) {
        float e = box(p, u[POOL + j * 2], 92 * k) + wob;
        float full = u[POOL + j * 2 + 1].y;                            // 走近了就漫开，铺满屏幕
        e -= full * (length(u[0].xy) + 160);
        w[j] = e; mi[j] = int(u[POOL + j * 2 + 1].x);
        d = smin(d, e, 46 * k);
    }
    return d;
}

// ---- 水底的光：低分辨率画一次，玻璃从这里取色去折 ----
fragment float4 deepF(B i [[stage_in]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    float w[8]; int mi[8]; int n = int(u[4].y);
    float d = pools(i.p, u, w, mi);
    float3 c0 = m[4].rgb, c1 = m[5].rgb, ca = m[8].rgb, cb = m[9].rgb; float stars = 0, grain = 0, dark = m[6].w;
    if (n > 0 && d < -1.5) {
        float lo = 1e4; for (int j = 0; j < n; j++) lo = min(lo, w[j]);
        float sum = 0; c0 = c1 = ca = cb = 0; dark = 0;
        for (int j = 0; j < n; j++) {
            float a = exp(-(w[j] - lo) / 9.); sum += a; constant float4 *q = m + mi[j] * ST;
            c0 += a * q[4].rgb; c1 += a * q[5].rgb; ca += a * q[8].rgb; cb += a * q[9].rgb;
            stars += a * q[6].y; grain += a * q[6].z; dark += a * q[6].w;
        }
        c0 /= sum; c1 /= sum; ca /= sum; cb /= sum; stars /= sum; grain /= sum; dark /= sum;
    }
    float k = u[1].x, ph = u[OPT].z;
    float2 v = (i.p - u[0].zw * .72) / pow(k, .35) * .0042 + 40;       // 水底比字走得慢，就有了深浅；拉远了花纹也不变碎
    float2 warp = float2(noise(v * 1.3 + ph), noise(v * 1.3 + 9 - ph));
    float n1 = fbm(v + warp * 1.6), n2 = noise(v * .9 + warp * 2.2 + 21), n3 = noise(v * .8 - warp * 1.8 + 57);
    float3 col = mix(c0, c1, smoothstep(.3, .75, n1));
    col = mix(col, ca, .85 * smoothstep(.42, .85, n2));
    col = mix(col, cb, .75 * smoothstep(.45, .88, n3));
    // 水面投到水底的光网
    float2 cv = v * 3.6 + warp * 1.6;
    float l1 = 1 - abs(2 * noise(cv + ph * 2) - 1), l2 = 1 - abs(2 * noise(cv * 1.23 + 13 - ph * 2) - 1);
    float net = pow(l1 * l2, 3.);
    col += net * mix(float3(.13), ca * .42 + .05, dark);
    col -= (1 - dark) * .05 * smoothstep(.35, .8, noise(cv * .6 + 5));
    if (grain > .01) col = mix(col, c1, grain * .4 * smoothstep(.45, .9, fbm(v * float2(5, 12))));
    if (stars > .01) {
        float2 g = (i.p - u[0].zw * .8) / max(k, .25) / 24., id = floor(g), c = fract(g) - .5; float r = hash(id);
        float2 off = (float2(hash(id + 1.3), hash(id + 2.7)) - .5) * .7;
        col += stars * step(.66, r) * exp(-dot(c - off, c - off) * (200 + 400 * r)) * r;
    }
    return float4(saturate(col), 1);
}

// ---- 玻璃 ----
// d：离边多远（里面是负的）；out：朝外的方向；宽 w 的一圈是圆边，光在那里弯
struct Rim { float2 bend; float light, shade; };
static Rim rim(float d, float2 out, float w, float power, float2 L) {
    Rim o; float t = saturate(1 + d / w);                              // 边上 1，进去 w 就是 0
    float in = (1 - smoothstep(-.6, .6, d));
    o.bend = -out * power * t * t * t * in;
    float n = dot(out, L);
    float line = exp(-(d + .9) * (d + .9) / .55);                     // 贴边的一根亮线，迎光和背光两头最亮
    o.light = line * (.14 + .95 * pow(abs(n), 2.5) * (n > 0 ? 1. : .7));
    o.light += in * exp(min(d, 0.) / (w * .45)) * (.16 * pow(max(n, 0.), 2.) + .24 * pow(max(-n, 0.), 2.));  // 光穿过去，在对面聚起来
    o.shade = in * exp(-(d + 3.4) * (d + 3.4) / 6.) * (1 - .6 * abs(n)); // 亮线里侧压一道暗边
    return o;
}

fragment float4 paperF(B i [[stage_in]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]],
                       texture2d<float> deep [[texture(0)]], texture2d<float> drops [[texture(1)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::mirrored_repeat);
    constexpr sampler z(filter::linear, address::clamp_to_edge);
    float k = u[1].x; float2 size = u[0].xy, L = u[OPT].xy;
    float w[8]; int mi[8]; int n = int(u[4].y);

    // 1. 液面起伏：手指和涟漪推起来的坡，把底下的光折歪
    float2 off = 0; float slope = 0;
    if (u[1].z > .004 || u[4].x > 0) {
        float h = flow(i.p, u).z;
        float2 g = float2(flow(i.p + float2(3, 0), u).z - h, flow(i.p + float2(0, 3), u).z - h) / 3;
        off += g * 900; slope = dot(g, -L) * 11;
    }
    // 2. 宇宙的边
    float dp = pools(i.p, u, w, mi), dark = m[6].w;
    float light = 0, shade = 0;
    if (n > 0 && dp < 40) {
        float a[8]; int b[8];
        float2 g = float2(pools(i.p + float2(1, 0), u, a, b) - dp, pools(i.p + float2(0, 1), u, a, b) - dp);
        g /= max(length(g), .001);
        Rim r = rim(dp, g, clamp(26 * k, 9., 26.), 46 * clamp(k, .4, 1.), L);
        off += r.bend; light += r.light; shade += r.shade * .8;
        shade += step(0, dp) * .55 * exp(-max(dp, 0.) / 9.) ;          // 落在旁边的影子
        if (dp < 0) { float lo = 1e4; for (int j = 0; j < n; j++) if (w[j] < lo) { lo = w[j]; dark = m[mi[j] * ST + 6].w; } }
    }
    // 圈起来的字：那一块再鼓高一层，把下面那片水的边盖过去
    int sel = int(u[SEL].x); float sd = 1e4;
    for (int j = 0; j < sel; j++) sd = smin(sd, box(i.p, u[SEL + 1 + j], 15), 16);
    float held = sel > 0 ? 1 - smoothstep(-.6, .6, sd) : 0;
    // 3. 字底下那片水
    const float T = .5; float2 px = 1.5 / size, uv = i.p / size;
    float4 F = drops.sample(z, uv);
    float show = smoothstep(.34, .58, k), film = 0;
    float2 fo = 0; float fd = 60;
    if (show > 0) {
        float2 g = float2(drops.sample(z, uv + float2(px.x, 0)).r - drops.sample(z, uv - float2(px.x, 0)).r,
                          drops.sample(z, uv + float2(0, px.y)).r - drops.sample(z, uv - float2(0, px.y)).r) / 3;
        float gl = length(g);
        fd = (T - F.r) / max(gl, .010 / max(k, .3)); fo = -g / max(gl, 1e-4);
        film = (1 - smoothstep(-.55, .55, fd)) * show;
        Rim r = rim(fd, fo, 16 * min(k, 1.2), 44, L);
        float rest = show * (1 - held);
        off = off * (1 - .3 * film) + r.bend * rest;
        light += r.light * rest; shade += r.shade * rest * .8;
        float under = drops.sample(z, uv - float2(L.x, L.y) * -5. / size).r;  // 影子往背光那边落
        shade += (1 - film) * show * .34 * smoothstep(.02, T, under);
    }
    // 4. 圈起来那一块的边
    if (sel > 0 && sd < 40) {
        float e = 1e4, f = 1e4;
        for (int j = 0; j < sel; j++) { e = smin(e, box(i.p + float2(1, 0), u[SEL + 1 + j], 15), 16); f = smin(f, box(i.p + float2(0, 1), u[SEL + 1 + j], 15), 16); }
        float2 g = float2(e, f) - sd; g /= max(length(g), .001);
        Rim r = rim(sd, g, 12, 26, L);
        off += r.bend; light += r.light * 1.2; shade += r.shade + step(0, sd) * .3 * exp(-max(sd, 0.) / 6.);
    }
    // 5. 取光。边上三种颜色弯得不一样多，就有了一丝彩
    float bend = length(off), blur = film * 2.6;
    float2 at = (i.p + off) / size;
    float3 col = deep.sample(s, at, level(blur)).rgb;
    if (bend > 1.) {
        float2 ca = off * .16 / size;
        col.r = deep.sample(s, at + ca, level(blur * .6)).r; col.b = deep.sample(s, at - ca, level(blur * .6)).b;
    }
    // 6. 玻璃自己的颜色：浅的托亮，深的压暗，字才看得清
    float body = film * saturate(u[OPT].w + .16 * dark);
    float3 milk = mix(float3(1), col * .42 + .015, dark);
    col = mix(col, milk, body);
    float2 who = F.gb / max(F.r, .001);
    col = mix(col, m[2].rgb, film * .07 * who.x * (1 - dark)); col = mix(col, m[3].rgb, film * .07 * who.y * (1 - dark));
    col = mix(col, mix(float3(.62, .86, .96), float3(.42, .62, .78), dark), held * .42);
    // 7. 光
    float sheen = film * .05 * (.5 + .5 * dot(normalize(i.p - size * .5 + .01), L)) * saturate(length(i.p - size * .5) / size.y * 1.6);
    col += (light * mix(.85, .62, dark) + slope + sheen);
    col *= 1 - min(.5, shade * mix(.20, .42, dark));
    return float4(saturate(col), 1);
}

// ---- 手指底下鼓起的一滴：压在字上面，把字和水一起放大、折弯 ----
static float blob(float2 p, constant float4 *u) {
    return smin(length(p - u[TOUCH].xy) - u[TOUCH].z, length(p - u[TOUCH + 1].xy) - u[TOUCH + 1].z, 34);
}
fragment float4 lensF(B i [[stage_in]], constant float4 *u [[buffer(1)]], texture2d<float> scene [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 size = u[0].xy, L = u[OPT].xy; float R = max(u[TOUCH].z, 1.), d = blob(i.p, u);
    float3 col = scene.sample(s, i.p / size).rgb;
    if (d > 34) return float4(col, 1);
    float lum = dot(col, float3(.3, .6, .1));
    if (d > .6) {                                                      // 外面只有影子，和透过来聚成的一小片光
        float ds = blob(i.p - float2(0, 7), u);
        col *= 1 - .20 * exp(-max(ds, 0.) / 9.);
        col += .10 * exp(-max(d, 0.) / 7.) * pow(max(dot(normalize(i.p - u[TOUCH].xy), -L), 0.), 3.);
        return float4(saturate(col), 1);
    }
    float2 g = float2(blob(i.p + float2(1, 0), u), blob(i.p + float2(0, 1), u)) - d; g /= max(length(g), .001);
    float w = min(26., R * .55);
    Rim r = rim(d, g, w, w * 1.7, L);
    float2 off = r.bend - (i.p - u[TOUCH].xy) * .17 * smoothstep(0., .7, -d / R);
    float2 ca = r.bend * .11;
    float3 in = float3(scene.sample(s, (i.p + off + ca) / size).r, scene.sample(s, (i.p + off) / size).g, scene.sample(s, (i.p + off - ca) / size).b);
    in = mix(in, float3(1), .05);
    in += r.light * mix(.75, 1., lum);
    in += .10 * exp(d / (w * .7)) * smoothstep(-.2, 1., dot(g, L));    // 迎光那半边亮一些
    in *= 1 - min(.4, r.shade * .30 + .07 * exp(d / (w * .9)));
    return float4(saturate(mix(col, in, 1 - smoothstep(-.6, .6, d))), 1);
}
