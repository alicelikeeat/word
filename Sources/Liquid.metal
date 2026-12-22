#include <metal_stdlib>
using namespace metal;

// 整张纸是一面液体，每个字是浮在上面的一片。
// 位移全在顶点着色器里算，CPU 不管单个字；水静下来就停止绘制。

struct Inst {
    float2 from, to, uv;
    float page, ink, t0, dur, a0, a1, mat, pad;
};
// ink：0 书，1 你写的，2 题目，3 AI 新写的，4 退回的改动，5 还没上屏的拼音

// u[0] 视图宽高、镜头；u[1] 缩放、时间、按压、柔软度；u[2] 手指、速度
// u[3] 字格尺寸、字格 uv、笔尖偏移；u[4] 涟漪数、色池数、像素比、光
// u[29] 圈选块数；u[30..32] 圈选的矩形，屏幕坐标
// u[5..12] 涟漪 (x, y, 开始时间, 力度)，纸面坐标；u[13...] 色池：两格一个
constant int RIP = 5, POOL = 13, SEL = 29;

struct V { float4 pos [[position]]; float2 uv; float2 wp; float page; float ink; float alpha; float lift; int mat [[flat]]; };

static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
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

vertex V glyphV(uint vid [[vertex_id]], uint iid [[instance_id]],
                const device Inst *inst [[buffer(0)]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    Inst g = inst[iid];
    float k = u[1].x, now = u[1].y;
    float t = g.dur <= 0 ? 1 : clamp((now - g.t0) / g.dur, 0., 1.);
    float e = 1 - pow(1 - t, 3.);
    float back = t - 1;
    float over = 1 + 1.7 * back * back * back + .7 * back * back;      // 稍微冲过头再回来
    float2 pos = mix(g.from, g.to, over);
    float a = mix(g.a0, g.a1, e);
    float2 c01 = float2(vid & 1, vid >> 1);
    float cell = u[3].x;
    float2 org = u[3].zw;
    float2 mid = float2(org.x + 10, org.y - 8);                        // 字的中心
    float2 c = (pos + mid - org) * k + u[0].zw;
    float soft = m[int(g.mat) * 8 + 6].x;
    float3 f = flow(c, u);
    float s = 1 + .30 * f.z * soft;
    float rise = 0;
    if (g.a0 < g.a1) { s *= mix(.35, 1., over); rise = (1 - e) * 16; }  // 从水下浮上来
    if (g.a1 < g.a0) { s *= mix(1., .45, e); rise = e * 14; }           // 沉下去
    float2 q = (c01 * cell - mid) * k * s;
    float ang = f.x * soft * .006; float2 sc = float2(sin(ang), cos(ang));
    q = float2(q.x * sc.y - q.y * sc.x, q.x * sc.x + q.y * sc.y);
    float2 p = c + f.xy * soft + q + float2(0, rise * k);
    V o;
    o.pos = float4(p / u[0].xy * float2(2, -2) + float2(-1, 1), 0, 1);
    o.uv = g.uv + c01 * u[3].y;
    o.wp = (p - u[0].zw) / k;
    o.page = g.page; o.ink = g.ink; o.alpha = a; o.lift = f.z; o.mat = int(g.mat);
    return o;
}

fragment float4 glyphF(V i [[stage_in]], texture2d_array<float> tex [[texture(0)]],
                       constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constant float4 *q = m + i.mat * 8;
    uint pg = uint(i.page + .5);
    float metal = q[0].w, facet = q[1].w, bleed = q[2].w, sparkle = q[3].w, glow = q[4].w, rainbow = q[5].w;
    float a = tex.sample(s, i.uv, pg).r;
    int ink = int(i.ink + .5);
    float3 col = ink == 1 || ink == 5 ? q[2].rgb : ink == 3 ? q[3].rgb : ink == 4 ? mix(q[2].rgb, float3(.85, .6, .1), .7)
               : ink == 2 ? mix(q[0].rgb, q[4].rgb, .45) : q[0].rgb;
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
    alpha *= i.alpha * mix(.20, 1., smoothstep(.36, .60, u[1].x));      // 远看时正文淡下去，让题目站出来
    return float4(saturate(col) * alpha, alpha);
}

struct B { float4 pos [[position]]; float2 p; };
vertex B paperV(uint vid [[vertex_id]], constant float4 *u [[buffer(1)]]) {
    float2 c = float2((vid << 1) & 2, vid & 2);
    B o; o.pos = float4(c * float2(2, -2) + float2(-1, 1), 0, 1); o.p = c * u[0].xy; return o;
}

fragment float4 paperF(B i [[stage_in]], constant float4 *u [[buffer(1)]], constant float4 *m [[buffer(2)]]) {
    float k = u[1].x;
    float2 p = i.p + flow(i.p, u).xy * .6;                             // 底色也跟着水走
    float2 wp = (p - u[0].zw) / k;
    float3 col = m[4].rgb, deep = m[5].rgb;
    float stars = 0, grain = 0;
    int n = int(u[4].y);
    for (int j = 0; j < n; j++) {
        float4 r = u[POOL + j * 2]; int mi = int(u[POOL + j * 2 + 1].x);
        float2 h = r.zw * .5, q = abs(p - r.xy - h) - h + 30 * k;
        float d = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - 30 * k;
        d += (fbm(wp * .011 + float(mi) * 7) - .5) * 110 * k;          // 边是活的，不是框
        float w = 1 - smoothstep(-10 * k, 60 * k, d);
        // 走近了，这个宇宙就从字底下漫开，铺满整张纸
        float full = u[POOL + j * 2 + 1].y;
        if (full > 0) w = max(w, 1 - smoothstep(0., 140., d - full * (length(u[0].xy) + 140)));
        if (w <= 0) continue;
        col = mix(col, m[mi * 8 + 4].rgb, w); deep = mix(deep, m[mi * 8 + 5].rgb, w);
        stars = mix(stars, m[mi * 8 + 6].y, w); grain = mix(grain, m[mi * 8 + 6].z, w);
    }
    if (grain > .01) col = mix(col, deep, grain * .5 * smoothstep(.45, .9, fbm(wp * float2(.02, .05))));
    if (stars > .01) {
        float2 g = wp / 22., id = floor(g), c = fract(g) - .5; float r = hash(id);
        float2 off = (float2(hash(id + 1.3), hash(id + 2.7)) - .5) * .7;
        col += stars * step(.62, r) * exp(-dot(c - off, c - off) * (260 + 500 * r)) * r;
        col = mix(col, deep, stars * .55 * smoothstep(.4, .9, fbm(wp * .006)));
    }
    // 圈起来的字底下鼓起一块水
    int sel = int(u[SEL].x);
    if (sel > 0) {
        float d = 1e4;
        for (int j = 0; j < sel; j++) {
            float4 r = u[SEL + 1 + j]; float2 h = r.zw * .5, q = abs(p - r.xy - h) - h + 12;
            float e = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - 12;
            float g = max(14. - abs(d - e), 0.) / 14.; d = min(d, e) - g * g * 3.5;   // 几块水融在一起
        }
        float b0 = dot(col, float3(.3, .6, .1));
        float3 tint = b0 > .5 ? float3(.80, .91, .95) : float3(.20, .34, .42);
        col = mix(col, tint, .75 * (1 - smoothstep(-1.5, 1.5, d)));
        col += (b0 > .5 ? .10 : .28) * exp(-(d + 3) * (d + 3) / 5.);
        col -= .10 * exp(-(d - 3) * (d - 3) / 30.) * step(0, d) * b0;
    }
    // 液面的明暗：看相邻两点高度差
    float z = flow(i.p, u).z;
    float zx = flow(i.p + float2(3, 0), u).z - z, zy = flow(i.p + float2(0, 3), u).z - z;
    float lit = clamp((zx * .6 + zy) * 5.5, -1., 1.);
    float bright = dot(col, float3(.3, .6, .1));
    col = lit > 0 ? mix(col, deep, lit * .9) : col + (-lit) * mix(.30, .04, bright);
    float2 d = i.p - u[2].xy; float r = length(d);
    col += u[1].z * exp(-(r - 58) * (r - 58) / 25.) * mix(.12, -.05, bright);
    return float4(saturate(col), 1);
}
