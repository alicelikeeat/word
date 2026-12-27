#include <metal_stdlib>
using namespace metal;

// 空灵模式的字。每个字一张小图：形状、离笔画边多远、两层糊开。样子只由「出来几秒、走了几秒」算出来，停住以后就不用再画
constant float AN = 256., AE = 140., AP = AN / AE;                      // 图边长、字身、整张比字身大几倍

struct AirGlyph { float2 at; float size, born, gone, seed, trace, slice; };
struct AirV { float4 pos [[position]]; float2 v; float born [[flat]]; float gone [[flat]]; float seed [[flat]]; float trace [[flat]]; float slice [[flat]]; float px [[flat]]; };

vertex AirV airV(uint vid [[vertex_id]], uint iid [[instance_id]], const device AirGlyph *g [[buffer(0)]], constant float4 &view [[buffer(1)]]) {
    AirGlyph a = g[iid]; float2 c = float2(vid & 1, vid >> 1), p = a.at + (c - .5) * a.size * AP; AirV o;
    o.pos = float4(p.x / view.x * 2. - 1., 1. - p.y / view.y * 2., 0, 1); o.v = c; o.born = a.born; o.gone = a.gone; o.seed = a.seed; o.trace = a.trace; o.slice = a.slice; o.px = 1. / (a.size * view.z); return o;
}

static float ah(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float an(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6. - 15.) + 10.); return mix(mix(ah(i), ah(i + float2(1, 0)), f.x), mix(ah(i + float2(0, 1)), ah(i + float2(1, 1)), f.x), f.y); }
static float af(float2 p) { return an(p) * .62 + an(p * 2.13 + 7.7) * .28 + an(p * 4.3 + 3.1) * .1; }
static float2 curl(float2 p) { float e = .06, a = af(p + float2(0, e)), b = af(p - float2(0, e)), c = af(p + float2(e, 0)), d = af(p - float2(e, 0)); return float2(a - b, d - c) / (2. * e); }

fragment float4 airF(AirV i [[stage_in]], texture2d_array<float> T [[texture(0)]], constant float4 &view [[buffer(1)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); uint k = uint(i.slice + .5); int mat = int(view.w + .5); float2 v = i.v;
    float dv = max(length(dfdx(v)), length(dfdy(v))) * AN; float lod = max(0., log2(max(dv, 1e-3)));
#define tx(u) T.sample(s, (u), k, level(lod))
#define SD(u) ((T.sample(s, (u), k, level(lod)).g - .50196) * 51. / AE)       // 离笔画边多远，字身为 1，里面为正
    float uIn = i.born, uOut = i.gone; float2 e = (v - .5) * AP + .5, w = e * 2.4 + i.seed; float ord = clamp(.5 + dot(e - .5, float2(.38, .82)), 0., 1.);
    float4 t = tx(v); float sd = SD(v), aa = .9 * i.px, n = af(w * 2.6); float3 c = float3(0), add = float3(0); float A = 0.; bool here = uOut < 0.;
    if (mat == 0) {                                                     // 墨：洇进来，读过后像在清水里散成丝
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
        float px = 1.6 / AN; float2 gd = float2(SD(v + float2(px, 0)) - SD(v - float2(px, 0)), SD(v + float2(0, px)) - SD(v - float2(0, px))) / (2. * px * AP);
        if (mat == 1) {                                                 // 金：烫着落下，凉成足金，读过后沉进纸里，只剩一道压痕
            float bev = 1. - smoothstep(0., .034, sd); float3 nm = normalize(float3(-gd * bev * 1.15 + (float2(af(e * 13. + i.seed), af(e * 13. + 9. + i.seed)) - .5) * .5, 1.));
            float hd = dot(nm, normalize(float3(-.42, -.62, .66))), sp = pow(max(0., hd), 14.); float3 F = float3(1., .859, .596), gold = pow(F, float3(1.35)) * float3(1., .93, .86) * (.40 + .62 * max(0., hd)) + F * sp * .6;
            float l = clamp((uIn * 1.35 - ord * .95 - n * .08) / .3, 0., 1.), cov = mix(smoothstep(-aa, aa, sd - .05 * (1. - l)), t.r, smoothstep(.8, 1., l)) * smoothstep(0., .2, l), ht = l * exp(-max(0., uIn - ord * .72 - .12) * 1.75);
            float3 hot = mix(float3(.95, .27, .03), float3(1., .86, .55), smoothstep(.15, .85, ht));
            if (here) { A = cov; c = mix(gold, hot * 1.12, smoothstep(.02, .6, ht)); add = float3(1., .36, .08) * (t.b * .55 + t.a * .6) * ht * .62 * (1. - cov * .6); }
            else {
                float b = clamp((uOut - ord * .7) / 2.3, 0., 1.), dim = 1. - smoothstep(0., .42, b), sink = smoothstep(.28, .82, b); c = mix(float3(.34, .185, .075) * (.55 + .6 * max(0., hd)), gold, dim * dim);
                float rim = 1. - smoothstep(.0, .017, abs(sd - .004)), lit = clamp(dot(gd, normalize(float2(.42, .62))) * .5 + .5, 0., 1.), tr = i.trace * smoothstep(.5, 1., b); A = t.r * (1. - sink);
                add = float3(.85, .66, .38) * rim * lit * .34 * smoothstep(.2, .5, b) * (1. - smoothstep(.5, 1., b)) * step(.001, b) + float3(.8, .66, .44) * rim * lit * .085 * tr; A = max(A, t.r * .13 * tr); if (sink > .99) c = float3(.03, .035, .06);
            }
        } else {                                                        // 水：清水写在石板上，读过后从薄处干起
            float l = clamp((uIn * 1.2 - ord * .85 - n * .1) / .4, 0., 1.), pore = af(e * 7. + i.seed) - .5, cov = smoothstep(-.006, .007, sd - .045 * (1. - l) + pore * .012) * smoothstep(0., .25, l);
            float b = here ? 0. : clamp((uOut - ord * .35) / 3.2, 0., 1.), f = clamp(sd / .055, 0., 1.) * .62 + af(e * 3.2 + i.seed * 1.7) * .62, dry = b * 1.32, keep = here ? 1. : smoothstep(dry - .16, dry + .05, f), film = here ? 1. : clamp((f - dry) * 2.2, 0., 1.);
            float damp = cov * (1. - smoothstep(.25, 1., b)), dk = max(cov * keep * .8, damp * .3), men = (1. - smoothstep(.0, .02, sd)) * smoothstep(-.004, .004, sd);
            float3 nm = normalize(float3(-gd * (men * 1.5 + .1) + (float2(pore, af(e * 7. + 4. + i.seed) - .5)) * .35, 1.)); float hd = dot(nm, normalize(float3(-.46, -.66, .6))), sp = pow(max(0., hd), 26.);
            A = dk; c = float3(.1, .088, .07); add = float3(.93, .95, 1.) * cov * keep * film * (sp * .5 + .035 + men * max(0., hd - .45) * .3); if (!here) A = max(A, t.r * .055 * i.trace);
        }
    }
    float2 m = min(v, 1. - v); float ed = smoothstep(0., .05, min(m.x, m.y)); return float4(c * A * ed + add * ed, A * ed);
}
