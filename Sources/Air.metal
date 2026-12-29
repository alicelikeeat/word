#include <metal_stdlib>
using namespace metal;

// 空灵模式的字。每个字一张小图：形状、离笔画边多远、两层糊开。样子只由「出来几秒、走了几秒」算出来，停住以后就不用再画
constant float AN = 256., AE = 140., AP = AN / AE;                      // 图边长、字身、整张比字身大几倍

struct AirGlyph { float2 at; float size, born, gone, seed, trace, slice; };
struct AirV { float4 pos [[position]]; float2 v; float born [[flat]]; float gone [[flat]]; float seed [[flat]]; float trace [[flat]]; float slice [[flat]]; float px [[flat]]; float2 at [[flat]]; };

vertex AirV airV(uint vid [[vertex_id]], uint iid [[instance_id]], const device AirGlyph *g [[buffer(0)]], constant float4 &view [[buffer(1)]]) {
    AirGlyph a = g[iid]; float2 c = float2(vid & 1, vid >> 1), p = a.at + (c - .5) * a.size * AP; AirV o;
    o.pos = float4(p.x / view.x * 2. - 1., 1. - p.y / view.y * 2., 0, 1); o.v = c; o.born = a.born; o.gone = a.gone; o.seed = a.seed; o.trace = a.trace; o.slice = a.slice; o.px = 1. / (a.size * view.z); o.at = a.at; return o;
}

static float ah(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float an(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6. - 15.) + 10.); return mix(mix(ah(i), ah(i + float2(1, 0)), f.x), mix(ah(i + float2(0, 1)), ah(i + float2(1, 1)), f.x), f.y); }
static float af(float2 p) { return an(p) * .62 + an(p * 2.13 + 7.7) * .28 + an(p * 4.3 + 3.1) * .1; }
static float2 curl(float2 p) { float e = .06, a = af(p + float2(0, e)), b = af(p - float2(0, e)), c = af(p + float2(e, 0)), d = af(p - float2(e, 0)); return float2(a - b, d - c) / (2. * e); }

// 足金的光，和 Craft.h 里那一套同一个算法
constant float3 AAU = float3(1., .755, .32);
static float3 agam(float3 c) { c = max(c, 0.); c = c * (1. + c * .12) / (1. + c * .32); return pow(c * 1.12, float3(1. / 2.2)); }
static float apane(float2 q, float2 h, float s) { float2 d = smoothstep(h + s, h - s, abs(q)); return d.x * d.y; }
static float aroom(float3 r, float ro, float away) {
    float3 k = normalize(float3(-.42, -.55, 1.05)); k.xy += float2(.35, 1.25) * away; float y = r.y - .18 * k.y, a = .16 + .55 * smoothstep(-.05, -.75, y) + .20 * smoothstep(.10, .75, y); a *= 1. - .72 * exp(-pow((y - .03) / .13, 2.)); a *= 1. - .97 * away;
    float2 q = r.xy - k.xy * .95; float lamp = 1. - smoothstep(.55, 1., away); return a + (apane(q, float2(.24, .15), .05 + ro) * 2.3 + apane(q - float2(.72, .22), float2(.05, .55), .05 + ro) * 1.2) * lamp;
}
static float3 ashine(float e) { float k = 1. + 1.70 * smoothstep(1.45, .15, e), E = e * 1.10 + .13 * smoothstep(.70, 0., e) * smoothstep(0., .12, e); return pow(AAU, float3(k)) * E; }
static float3 aglow(float K) { float3 l = float3(610., 550., 465.); float3 e = exp(-1.4388e7 / (l * max(K, 300.)) + 1.4388e7 / (610. * 1420.)) * float3(1., 1.68, 3.88) * 1.15; return e / (1. + .24 * e.x); }
static float acool(float age, float u) { float tf = .55 + 1.5 * u; return age < tf ? mix(1640., 1337., smoothstep(0., 1., age / tf)) : 300. + 1037. * exp(-(age - tf) / 1.35); }

fragment float4 airF(AirV i [[stage_in]], texture2d_array<float> T [[texture(0)]], texture2d_array<float> R [[texture(1)]], constant float4 &view [[buffer(1)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); uint k = uint(i.slice + .5); int mat = int(view.w + .5); float2 v = i.v;
    float dv = i.px / AP * AN; float lod = max(0., log2(max(dv, 1e-3)));
#define tx(u) T.sample(s, (u), k, level(lod))
#define SD(u) ((T.sample(s, (u), k, level(lod)).g - .50196) * 51. / AE)       // 离笔画边多远，字身为 1，里面为正
    float uIn = i.born, uOut = i.gone; float2 e = (v - .5) * AP + .5, w = e * 2.4 + i.seed; float ord = clamp(.5 + dot(e - .5, float2(.38, .82)), 0., 1.);
    float4 t = tx(v); float sd = SD(v), aa = .9 * i.px, n = af(w * 2.6); float3 c = float3(0), add = float3(0); float A = 0.; bool here = uOut < 0.;
    if (mat == 0 || mat == 3) {                                                     // 墨：洇进来，读过后像在清水里散成丝
        float l = clamp((uIn * 1.05 - ord * .6 - n * .18) / .55, 0., 1.); l = l * l * (3. - 2. * l);
        float fib = an(e * float2(46., 17.) + i.seed) - .5, th = mix(.062, 0., l), cov = smoothstep(-aa, aa, sd - th + fib * .022 * (1. - l)); cov = mix(cov * smoothstep(0., .12, l), t.r, smoothstep(.86, 1., l));
        float wet = exp(-max(0., uIn - .5) * 1.5) * l, pool = .86 + .09 * (1. - smoothstep(0., .03, sd)) + .07 * (n - .5);
        if (here) {
            A = cov * pool; float soak = smoothstep(0., .55, clamp(uIn * 1.3 - ord * .55, 0., 1.)); A = max(A, (t.r * .34 + t.b * .2) * soak * (1. - cov) * (1. - smoothstep(.6, 1.5, uIn)) + t.b * wet * .14 * (1. - cov)); c = mix(float3(.105, .098, .092), float3(.055, .055, .062), wet);
        } else {
            float b = clamp((uOut - ord * .55) / 2.5, 0., 1.), g = b * b * (3. - 2. * b); float2 q = v;
            for (int j = 0; j < 4; j++) { q -= curl(q * 3.1 + i.seed + float(j) * .21 + b * .35) * g * .027; q -= curl(q * 8. + i.seed * 2.) * g * .0052; }
            q.y += g * .035;                                            // 往上飘一点
            float4 z = tx(q); float d = mix(z.r, z.b, smoothstep(.02, .38, b)); d = mix(d, z.a * 1.25, smoothstep(.35, 1., b));
            float r = pow(1. - abs(af(q * 9. + i.seed + float2(0, b)) * 2. - 1.), 2.2); d *= mix(1., .28 + 1.15 * r, smoothstep(.12, .6, b));
            A = clamp(d, 0., 1.) * .9 * pow(1. - b, 1.25); c = mix(float3(.1, .095, .09), float3(.24, .28, .32), smoothstep(.1, .9, b)); A = max(A, t.r * .05 * i.trace * smoothstep(.3, .9, b));
        }
    } else {
        // 足金：和平时那一套同一个颜色、同一间屋子的光。浇下来，从边上往里凝，慢慢凉；读过以后灯挪开，高光滑下笔画，金暗进漆里
        float size = 1. / (i.px * view.z), ph = size * 2.975; float4 r4 = R.sample(s, v, k); float sdf = r4.x / ph, hw = max(r4.y / ph, .004), hwp = r4.y; float2 dn = r4.zw;
        float2 p = e * ph + i.seed * 91.; float uu = clamp(sdf / max(hw, .008), 0., 1.), now = (uIn - ord * .75) * 1.25, K = acool(max(now, 0.), uu), liq = smoothstep(1320., 1345., K), b = here ? 0. : clamp((uOut - ord * .55) / 2.6, 0., 1.);
        float cov = smoothstep(-aa, aa, sdf - mix(hw * .92, 0., smoothstep(0., .42, now))) * step(0., now);
        float2 fl = (float2(af(p * .03 + float2(uIn * .35, 0.)), af(p * .03 + float2(4., uIn * .31))) - .5) * liq, soft = float2(af(p * .011), af(p * .011 + 9.)) - .5, pn = (i.at / view.xy - .5) * .8;
        float3 nm = normalize(float3(-dn * mix(1.05, .55, liq) + fl * 1.1 + soft * .30 + pn * float2(.35, .5) + (float2(an(p * .05), an(p * .05 + 8.)) - .5) * .05, 1.));
        float away = smoothstep(0., .62, b), rm = aroom(float3(2. * nm.z * nm.xy, 2. * nm.z * nm.z - 1.), .03 + .06 * smoothstep(12., 4., hwp), away); rm += .13 * smoothstep(16., 6., hwp) * (1. - away);
        float3 col = ashine(rm * 1.18); col *= 1. - .35 * smoothstep(1336., 1300., K) * smoothstep(700., 1200., K) * an(p * .5); col = col * (1. - .45 * liq) + aglow(K + 60. * fl.x) * 1.5;
        float seen = 1. - smoothstep(.58, 1., b); A = cov * seen; c = agam(col);
        float far = max(-sdf, 0.), hotl = exp(-max(now - .7, 0.) / 1.15) * smoothstep(0., .3, now), hal = (t.b * .45 + t.a * .75) * (1. - cov);
        add = agam(AAU * .035 * exp(-far * ph / 11.) * 2.2 * (1. - away)) * .16 * (1. - cov) * smoothstep(0., .5, now) * smoothstep(.12, .02, far) + float3(1., .42, .10) * hal * hotl * .62;
        float sh = smoothstep(-.09, .012, SD(v + float2(-.022, -.030))) * (1. - cov); A = max(A, sh * .6 * smoothstep(.2, 1.2, now) * seen); c = cov < .01 ? float3(0.) : c * cov * seen / max(A, 1e-3);
        float lit = max(dot(normalize(dn + 1e-4), normalize(float2(-.42, -.62))) * -1., 0.), rim = smoothstep(.026, 0., abs(sdf - .006));
        if (!here) add += float3(.95, .70, .34) * rim * lit * (.42 * smoothstep(.25, .6, b) * (1. - smoothstep(.6, 1., b)) + .075 * i.trace * smoothstep(.6, 1., b));
    }
    if (mat == 3) c = float3(.93, .915, .885) - c * .6;                  // 纯黑上的墨，换成白的
    float2 m = min(v, 1. - v); float ed = smoothstep(0., .05, min(m.x, m.y)); return float4(c * A * ed + add * ed, A * ed);
}
