// 大字的材质。写法和道理都在 材质库 的样图里试过：底是实物照片，字按那门手艺的真实样子落上去，
// 光从同一间屋子里来，字和底看各自的脾气互相影响。这里只管静下来的样子。
// 坐标 p 用照片的像素（一点 = 2.975 个）；颜色在线性光里算，最后 gam 出去。

constant float3 AU = float3(1., .755, .32);                             // 金：按实测的光学常数算
static float h1(float2 p) { p = fract(p * float2(.1031, .1030)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x * 13.7); }
static float2 h2(float2 p) { return float2(h1(p), h1(p + 71.7)); }
static float vn(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h1(i), h1(i + float2(1, 0)), f.x), mix(h1(i + float2(0, 1)), h1(i + 1.), f.x), f.y); }
static float fb(float2 p) { return vn(p) * .5 + vn(p * 2.1 + 7.) * .3 + vn(p * 4.3 + 3.) * .2; }
static float lum(float3 c) { return dot(c, float3(.3, .6, .1)); }
static float3 lin(float3 c) { return c * c * (c * .305306011 + .682171111) + c * .012522878; }
static float3 gam(float3 c) { c = max(c, 0.); c = c * (1. + c * .12) / (1. + c * .32); return pow(c * 1.12, float3(1. / 2.2)); }
static float3 ungam(float3 y) { float3 c = pow(max(y, 0.), float3(2.2)) / 1.12, b = 1. - .32 * c; return (sqrt(b * b + .48 * c) - b) / .24; }
static float pane(float2 q, float2 h, float s) { float2 d = smoothstep(h + s, h - s, abs(q)); return d.x * d.y; }

// ---- 钻石的灯光 ----
// 暗处开着几盏小灯和几格窗，手机一歪就换一盏亮。定稿在材质库「钻石再闪」那张样图
static float pin(float2 q, float x, float y, float r, float a) { return a * smoothstep(r, r * .86, length(q - float2(x, y))); }
static float cells(float2 d, float k, float2 tilt) {
    float2 q = d - tilt * .85 - float2(.22, .13); float x = q.x * .93 + q.y * .36, y = q.y * .93 - q.x * .36;
    float s = sin(x * 5.6 + 1.1 * sin(y * 2.7 + .6) + .5) * sin(y * 4.7 + .9 * sin(x * 2.3) + 1.1); float b = .010 + k * (.9 + 3.4 * (.5 + .5 * sin(x * 3.1 + y * 2.2))) * smoothstep(-.03, .05, s - .02); b *= smoothstep(1.02, .93, length(d));
    return b + pin(q, -.40, -.40, .085, 26.) + pin(q, .42, -.28, .08, 24.) + pin(q, .06, .50, .075, 22.) + pin(q, -.60, .22, .075, 22.) + pin(q, .02, -.06, .06, 20.) + pin(q, .44, .62, .07, 20.) + pin(q, -.18, .78, .07, 20.) + pin(q, .74, .12, .07, 20.) + pin(q, -.74, -.12, .07, 20.) + pin(q, .16, -.72, .07, 22.);
}
// 收亮：最亮处顶到白，彩光留住颜色。glint：亮到要起星芒的几分
static float3 fire(float3 c, thread float &glint) {
    float m = max(c.r, max(c.g, c.b)), g = m * .55 + dot(c, float3(.15)), d = (m - min(c.r, min(c.g, c.b))) / max(m, 1e-3); c = max(c + (g - c) * (.26 - .10 * d), 0.);
    glint = max(glint, smoothstep(6., 14., dot(c, float3(.3333)))); return c / (1. + .16 * max(c.r, max(c.g, c.b)));
}
static float2 turn(float2 r, float2 v) { return float2(r.x * v.x - r.y * v.y, r.y * v.x + r.x * v.y); }
static float4 plane(float az, float inc, float r, float z) { float3 n = float3(cos(az) * sin(inc), sin(az) * sin(inc), cos(inc)); return float4(n, dot(n, float3(cos(az) * r, sin(az) * r, z))); }
/// 长方钻二十五面，圆钻五十七面。L 是长宽比，圆的给负数
static float4 facet(int i, float L) {
    const float T = 6.28318;
    if (L < 0.) {
        if (i == 0) return float4(0, 0, 1, .325);
        if (i < 9) return plane(float(i - 1) * T / 8., .602, 1., .02);
        if (i < 17) return plane((float(i - 9) + .5) * T / 8., .385, .53, .325);
        if (i < 33) return plane((float(i - 17) + .5) * T / 16., .735, 1.01, .02);
        if (i < 41) return plane(float(i - 33) * T / 8., 3.14159 - .711, 1., -.02);
        return plane((float(i - 41) + .5) * T / 16., 3.14159 - .735, 1., -.02);
    }
    if (i == 0) return float4(0, 0, 1, .36);
    int k = (i - 1) / 4, j = (i - 1) % 4; float2 a = j == 0 ? float2(0, 1) : j == 1 ? float2(0, -1) : j == 2 ? float2(1, 0) : float2(-1, 0); float e = j < 2 ? 1. : L, inc, r, z;
    if (k == 0) { inc = .86; r = e; z = .06; } else if (k == 1) { inc = .58; r = e - .17; z = .257; } else if (k == 2) { inc = 1.5708; r = e; z = 0.; }
    else if (k == 3) { inc = 3.1416 - 1.02; r = e; z = -.06; } else if (k == 4) { inc = 3.1416 - .80; r = e - .30; z = -.55; } else { inc = 3.1416 - .66; r = e - .64; z = -.90; }
    float3 n = float3(a * sin(inc), cos(inc)); return float4(n, dot(n, float3(a * r, z)));
}
/// 一颗石头里的光，照真的折射反射走六回。q 是石头自己的坐标；rot 是石头转了多少；wob 是每颗略歪一点
static float3 stoneLight(float2 q, float L, float2 rot, float2 wob, float2 tilt) {
    int N = L < 0. ? 57 : 25, hi = 0; float3 rd = normalize(float3(wob, -1.)), o = float3(q - wob * 9., 9.); float tn = -1e9; float4 F_[57];
    for (int i = 0; i < N; i++) { float4 P = facet(i, L); F_[i] = P; float dn = dot(P.xyz, rd); if (dn < -1e-4) { float t = (P.w - dot(P.xyz, o)) / dn; if (t > tn) { tn = t; hi = i; } } }
    float3 e = o + rd * tn, n0 = F_[hi].xyz, rf = reflect(rd, n0); float f0 = .17 + .83 * pow(1. - max(-dot(rd, n0), 0.), 5.); float3 col = float3(cells(turn(rot, rf.xy), .10, tilt) * f0);
    for (int c = 0; c < 3; c++) {
        float ior = 2.408 + float(c) * .050, w = 1. - f0, sum = 0.; float3 d = refract(rd, n0, 1. / ior), x = e;
        for (int b = 0; b < 6; b++) {
            float t = 1e9; int h = 0; for (int i = 0; i < N; i++) { float dn = dot(F_[i].xyz, d); if (dn > 1e-4) { float u = (F_[i].w - dot(F_[i].xyz, x)) / dn; if (u < t) { t = u; h = i; } } }
            x += d * max(t, 0.); float3 n = F_[h].xyz, ou = refract(d, -n, ior);
            if (dot(ou, ou) > .01) { float F = .17 + .83 * pow(1. - max(dot(ou, n), 0.), 5.); sum += w * (1. - F) * cells(turn(rot, ou.xy), ou.z < 0. ? .55 : 1., tilt); w *= F; }
            d = reflect(d, n); x -= n * 1e-4; if (w < .03) break;
        }
        col[c] += sum + w * .03;
    }
    return col;
}
/// 整块钻石的一片：该亮成什么样。q 是离这一片中心多远
static float3 chipLight(float4 a, float4 b, float4 c, float4 e, float2 q, float2 tilt, thread float &glint) {
    float cs = cos(e.z), sn = sin(e.z), wide = abs(e.w); float2 of = float2(q.x * cs - q.y * sn, (q.x * sn + q.y * cs) * (e.w < 0. ? -1. : 1.)) * .0042 * wide;   // 同一片上，各处看见的是屋子里稍稍错开的一点，所以一片里有渐变
    float nz = sqrt(max(1. - dot(a.xy, a.xy), 0.)); float3 rr = float3(cells(2. * nz * a.xy + of * .6, .10, tilt) * (.17 + .83 * pow(1. - nz, 5.)));
    for (int k = 0; k < 3; k++) rr[k] += b.x * cells(a.zw + of + c.zw * float(k - 1) * 3.2, 1., tilt) + c.x * cells(b.yz + of, 1., tilt);
    return fire(rr, glint);
}
/// 最亮的几点起一颗星：横竖两道长芒，斜着两道短的，外面一圈柔光。S：位置和多亮；k：一个单位等于几个像素
static float star(float2 p, float3 S, float k, float least) {
    if (S.z <= 0.) return 0.; float z = S.z; float2 q = (p - S.xy) / k, a = abs(q); float L = 58. * z, w = max(1.25 * z + .35, least / k * (.45 + .55 * z)), d = length(q), m = abs(q.x + q.y), n = abs(q.x - q.y);
    return exp(-(a.x / L * 1.6 + q.y * q.y / w / w)) + exp(-(a.y / L * 1.6 + q.x * q.x / w / w)) + .35 * exp(-(m / L * 3.4 + n * n / 2.25)) + .35 * exp(-(n / L * 3.4 + m * m / 2.25)) + 1.1 * exp(-d / (6. * z)) + .20 * exp(-d / (30. * z));
}

/// 一种底的脾气
struct Ground {
    int kind;                                                           // 0 平常，1 洒金，2 孔雀羽，3 绸缎，4 金箔，-1 旧的几种纸绢，照片直接用
    float4 look;                                                        // 高光、凹凸、磨得多平、明暗
    float4 temper;                                                      // 吸水、软、顺纹、脆（负的是韧）
};
/// 一门手艺
struct Hand { int kind; float3 c1, c2; };

struct Craft {
    texture2d_array<float> pic; uint slice;                             // 底的照片，第几张
    texture2d_array<float> ra, rb; uint page;                           // 这个字量出来的两张图，第几页
    float2 off, size; float lod;                                        // 照片从哪里起、多大、缩了几级
    float2 org0; float px1;                                             // 这一格的左上角；屏幕一像素等于几个照片像素
    float2 org, at, scale, lo2, hi2;                                    // p 等于 org 的地方在图里的 at；一像素走多远；这一格的边
    texture2d_array<float> ids; uint leaf; float2 fine; const device float4 *cut;   // 切好的钻石：每点是第几片、第几页、放大多少；每一片的光路
    float2 tilt, pn;                                                    // 手机歪了多少；这一点在屏幕哪里（正中是 0）
    Ground gd; Hand hd;

    float3 key() { return normalize(float3(tilt.x * .95 - .42, tilt.y * .95 - .55, 1.05)); }
    // 影棚：一块大柔光箱、一条侧灯、一点环境
    float env(float3 r, float ro) {
        float3 k = key(); float2 q = r.xy / (.55 + abs(r.z)) - k.xy * .72; float s = .05 + ro * .75;
        float a = pane(q, float2(.34, .26), s) * 1.9 + pane(q - float2(1.0, .35), float2(.07, .8), s) * 1.05 + pane(q + float2(-.25, -1.0), float2(.7, .06), s) * .6;
        return .10 + .22 * smoothstep(1.1, -.9, r.y) + a * mix(1., .62, ro);
    }
    // 在金面之间每多弹一次就乘一遍金的颜色，越暗的地方越浓
    float3 shine(float3 f, float e, float deep) { float k = 1. + (.70 + deep) * smoothstep(1.45, .15, e), E = e * 1.10 + .13 * smoothstep(.70, 0., e); return pow(max(f, 1e-3), float3(k)) * E; }
    float3 metal(float3 f0, float3 n, float ro) {
        float3 r = float3(2. * n.z * n.xy, 2. * n.z * n.z - 1.); float e = env(r, ro); e = e * .88 + .17 + .10 * r.x * r.y - .12 * r.y; float fr = pow(1. - n.z, 5.);
        return shine(mix(f0, float3(1.), fr * .8), e, .35);
    }
    // 抛光的足金照见的屋子
    float room(float3 r, float ro) {
        float3 k = key(); float y = r.y - .18 * k.y, a = .16 + .55 * smoothstep(-.05, -.75, y) + .20 * smoothstep(.10, .75, y); a *= 1. - .72 * exp(-pow((y - .03) / .13, 2.));
        float2 q = r.xy - k.xy * .95; return a + pane(q, float2(.24, .15), .05 + ro) * 2.3 + pane(q - float2(.72, .22), float2(.05, .55), .05 + ro) * 1.2;
    }
    float3 photo(float2 p) { constexpr sampler s(filter::linear, mip_filter::linear, address::repeat); return pic.sample(s, (p + off) / size, slice, level(lod)).rgb; }
    float3 stone(float2 p) { float3 c = photo(p); return gd.kind < 0 ? ungam(c) : lin(c); }
    float2 cell(float2 p) { return clamp((p - org) * scale + at, lo2, hi2); }
    float4 A(float2 p) { constexpr sampler s(filter::linear, address::clamp_to_edge); return ra.sample(s, cell(p), page, level(0.)); }
    float4 B(float2 p) { constexpr sampler s(filter::linear, address::clamp_to_edge); return rb.sample(s, cell(p), page, level(0.)); }
    float SD(float2 p) { return A(p).x; }

    float3 gn, wv, base, raw; float flake;                              // 底的起伏、大面的弯、底色、照片、是不是金片

    /// 底自己的样子
    float3 ground(float2 p) {
        flake = 0.; raw = photo(p); base = gd.kind < 0 ? ungam(raw) : lin(raw); float3 k = key();
        wv = normalize(float3((float2(fb(p * .004 + 3.), fb(p * .004 + 19.)) - .5) * mix(.35, .07, smoothstep(.8, .9, gd.look.z)) + pn * float2(.55, .8), 1.));
        float lx = lum(photo(p + float2(1, 0))) - lum(photo(p - float2(1, 0))), ly = lum(photo(p + float2(0, 1))) - lum(photo(p - float2(0, 1)));
        gn = normalize(float3(-float2(lx, ly) * (gd.kind < 0 ? 1.5 : gd.look.y), 1.));
        if (gd.kind < 0) return base;
        float3 hv = normalize(k + float3(0, 0, 1)); float df = dot(gn, k) / k.z; base *= gd.look.w > 0. ? gd.look.w : 1.;
        float3 bg = base * (.35 + .65 * df) * mix(1., .82 + .42 * smoothstep(1.3, 0., length((pn - k.xy * .45) * float2(1., 1.25))), .8);
        if (gd.kind == 1) {                                             // 洒金：片片金箔各朝各的方向
            float m = smoothstep(.02, .16, raw.r - raw.b - .38) * smoothstep(.70, .84, raw.g); float3 n = normalize(float3((h2(floor(p / 9.)) - .5) * .75 + gn.xy * .3, 1.));
            bg = mix(bg, metal(AU, n, .32) * 1.25, m * .8); flake = m;
        } else if (gd.kind == 4) {                                      // 金箔：一张张方箔，朝向略有不同
            float2 lf = floor((p + float2(0, 60)) / float2(618., 600.)); float3 n = normalize(float3((h2(lf + 2.) - .5) * .30 + gn.xy * .55 + pn * float2(.5, .75), 1.)); float ph = lum(raw) / .72;
            bg = mix(base * .92, metal(AU, n, .55) * 1.25 * ph * ph, .62); bg += pow(h1(floor(p / 2.)), 60.) * AU * .25;
        } else if (gd.kind == 2) {                                      // 孔雀羽线：转一点就换色
            float q = dot(normalize(float3(gn.xy * 2. + pn * 1.3, 1.)), k) * 2.2 + tilt.x * 1.6 + tilt.y; q = .5 + .5 * sin(q * 2.6);
            float3 ir = mix(mix(float3(.10, .95, .42), float3(.05, .55, 1.15), smoothstep(.15, .6, q)), float3(.62, .62, .16), smoothstep(.75, 1., q)) * 1.25;
            bg = base * 1.55 * mix(float3(.8, 1., .55), ir * float3(.6, 1.2, 1.5), .62) + pow(max(dot(gn, hv), 0.), 24.) * ir * .10;
        } else if (gd.kind == 3) {                                      // 绸缎：顺着经线一道宽光
            float sh = pow(max(0., 1. - abs(dot(normalize(float3(1, .12 * sin(p.y * .006 + p.x * .002), 0)), hv) + pn.x * .35)), 14.); bg *= .72 + .75 * sh;
        }
        float3 r = float3(2. * wv.z * wv.xy, 2. * wv.z * wv.z - 1.);
        return bg + env(normalize(r + float3(gn.xy * (1. - gd.look.z) * 1.2, 0.)), 1. - gd.look.z) * gd.look.x;
    }

    /// 底上落了字的样子。cov 是字形的浓淡；bg 带出没有字时的底
    float3 shade(float2 p, thread float3 &bg0) {
        float3 bg = ground(p); bg0 = bg;
        float4 a = A(p), b = B(p); float sd = a.x, hw = max(a.y, 1.); float2 dn = a.zw; int m = hd.kind;
        float2 g = float2(SD(p + float2(2, 0)) - SD(p - float2(2, 0)), SD(p + float2(0, 2)) - SD(p - float2(0, 2))) / 4.; float gl = length(g); g = gl > .01 ? g / max(gl, .35) : float2(0.);
        float th = .5 * atan2(b.y * 2. - 1., b.x * 2. - 1.), st = (b.z - .5) * 6., al = (b.w - .5) * 6.; float2 tg = float2(cos(th), sin(th)), cross = float2(-tg.y, tg.x);
        float3 k = key(), hv = normalize(k + float3(0, 0, 1)); float2 lo = k.xy / k.z; float out = max(-sd, 0.), chip = 0.;
        bool heavy = m == 14 || m == 15 || m == 16 || m == 17 || m == 12, bright = heavy || m == 0 || m == 7 || m == 11;
        // 字和底互相影响：只看两边的脾气，不为哪一种搭配单独写
        if (out > 0.) {
            if (gd.temper.y > .9 && (m == 10 || m == 11 || m == 12)) {  // 线把布拉紧：四周起一圈细褶
                float2 te = float2(-g.y, g.x); float w = B(p + te * 2.).z - B(p - te * 2.).z, fall = exp(-out / 13.) * smoothstep(23., 12., out);
                float3 nw = normalize(float3(te * -w * fall * 3.2 - g * fall * .42, 1.)); bg *= mix(1., clamp(dot(nw, k) / k.z, .25, 1.9), .95); bg *= 1. - .28 * exp(-out / 5.);
            }
            if (gd.temper.y > .5 && heavy) {                            // 重的字压出浅痕
                float fall = exp(-out / 15.) * gd.temper.y; float3 nd = normalize(float3(g * fall * .62, 1.)); bg *= clamp(dot(nd, k) / k.z, .3, 1.5); bg *= 1. - .30 * exp(-out / 6.) * gd.temper.y;
            }
            if (bright) {                                               // 亮的字把颜色映到旁边
                float3 tc = m == 15 ? float3(.85, .95, 1.1) : pow(hd.c1, float3(1.7)); float side = .30 + .70 * smoothstep(-.4, .9, dot(g, normalize(-lo + 1e-4)));
                float q = exp(-out / (9. + 8. * gd.look.z)) * smoothstep(34., 18., out) * side * (heavy ? 1. : .45); bg += base * tc * q * 1.15 * (1. - gd.look.z * .5) + tc * q * gd.look.z * .05;
            }
        }
        if (m == 0 || m == 1 || m == 7) {                               // 刻：脆的崩口，顺纹的劈开，韧的翻毛边
            if (gd.temper.w > .05) { float ad = gd.temper.w * (11. * smoothstep(.56, .74, fb(p * .052 + 7.)) + 2.2 * (vn(p * .22) - .5)), s2 = sd + ad; chip = smoothstep(-.6, .6, s2) * (1. - smoothstep(-.6, .6, sd)); sd = mix(sd, min(s2, 3.), chip); }
            if (gd.temper.z > .05) { float ad = gd.temper.z * (3. + 17. * g.y * g.y) * smoothstep(.55, .80, fb(float2(p.x * .42, p.y * .010) + 3.)), s2 = sd + ad; chip = smoothstep(-.6, .6, s2) * (1. - smoothstep(-.6, .6, sd)); sd = mix(sd, min(s2, 2.2), chip); }
            if (gd.temper.w < -.05) { float w = (1.6 + 3.2 * fb(p * .06 + 5.)) * -gd.temper.w, bu = smoothstep(w, w * .4, out) * smoothstep(0., .8, out); float3 nb = normalize(float3(-g * mix(-1.2, 1.4, smoothstep(0., w, out)), 1.)); bg = mix(bg, bg * .5 + metal(float3(.80, .55, .33), nb, .25) * .75, bu * step(sd, 0.)); }
        }
        float3 col = bg; float cov = smoothstep(-.55, .55, sd); float2 tb = tg.yx * float2(-1, 1);
        float2 soft = float2(fb(p * .011), fb(p * .011 + 9.)) - .5, mid = float2(fb(p * .02), fb(p * .02 + 5.)) - .5;

        if (m == 0 || m == 6) {                                         // 错金、描金：磨平的金属
            float wear = m == 0 ? smoothstep(.60, .78, fb(p * .035) + .35 * (vn(p * .4) - .5) + .25 * smoothstep(3., 0., sd)) : 0., rim = smoothstep(m == 6 ? 5. : 3., 0., sd) * (m == 6 ? .55 : .30);
            float3 n = normalize(float3(-g * rim + wv.xy * 1.3 + (float2(fb(p * .03), fb(p * .03 + 9.)) - .5) * .34 + tb * al * .018 + gn.xy * .22, 1.));
            float3 c = metal(hd.c1, n, m == 6 ? .16 : .26) * 1.15; c *= 1. - .10 * smoothstep(.2, 2.2, abs(al)); c = mix(c, bg * 1.05, wear * .85);
            if (m == 6) { float so = smoothstep(-3.5, 1., SD(p + lo * 2.6)) * (1. - cov); col *= 1. - .35 * so; }
            col = mix(col, c, cov); col *= 1. - (m == 0 ? smoothstep(1.7, .2, abs(sd)) * .62 : 0.);
        } else if (m == 1 || m == 7) {                                  // 刻：填朱、填绿；阴刻填金
            float dm = min(hw, 17.), d = min(sd, dm), sl = m == 7 ? .95 : 1.25, flat = smoothstep(dm - 1., dm + 1.5, sd), ch = st * .10 + (vn(p * .55) - .5) * .35;
            float3 n = normalize(float3(g * sl * (1. - flat) + tg * ch * .7 + gn.xy * .6, 1.)); float di = max(dot(n, k), 0.) / k.z, hs = 0.;
            for (int i = 1; i <= 6; i++) { float t = float(i) * 1.7, hq = -max(min(SD(p + lo * t), dm), 0.) * sl, hr = -max(d, 0.) * sl + t; hs = max(hs, smoothstep(0., 2.2, hq - hr)); }
            float3 bb = m == 7 ? base : mix(base, float3(lum(base)) * float3(1.05, 1., .92) * 1.25, .55 * float(hd.c2.x < .5)), c = bb * (.24 + .80 * di) * (1. - .62 * hs);
            if (chip > 0.) { bool grain = gd.temper.z > .05; float3 nc = normalize(float3((h2(floor(p / (grain ? float2(5., 60.) : float2(15.))) + 1.) - .5) * (grain ? .5 : .9) + (float2(vn(p * .2), vn(p * .2 + 4.)) - .5) * .6, 1.)); c = mix(c, mix(base, float3(lum(base)) * (grain ? float3(1.5, 1.05, .62) : float3(1.12, 1.06, .96)), .65) * 1.45 * max(dot(nc, k), 0.) / k.z, chip); }
            float fl = smoothstep(.15, .6, hd.c1.r + hd.c1.g + hd.c1.b) * (1. - chip);
            if (fl > 0. && m == 1) { float3 pc = hd.c1 * (.8 + .5 * (h1(floor(p)) - .5) + .25 * (vn(p * .3) - .5)); c = mix(c, pc * (.35 + .75 * di) * (1. - .5 * hs), fl * .92 * (1. - hd.c2.y * smoothstep(.42, .70, fb(p * .045) + .25 * (vn(p * .5) - .5) + .10 * flat))); }
            if (m == 7) { float3 n2 = normalize(float3(g * sl * .8 * (1. - flat) + wv.xy + (h2(floor(p / 1.5)) - .5) * .30 + tg * al * .04, 1.)); c = mix(c, metal(AU, n2, .34) * 1.15 * (1. - .45 * hs), (1. - chip) * (.94 - .35 * smoothstep(.62, .8, fb(p * .06)))); }
            col = mix(col, c, cov); col += smoothstep(2.6, .3, abs(sd + .8)) * max(dot(-g, normalize(lo + 1e-4)), 0.) * bg * .55;
        } else if (m == 14) {                                           // 足金立体字：浇铸、打磨、抛光
            float so = smoothstep(-26., 4., SD(p + lo * 10.)) * (1. - cov); col *= 1. - .72 * so;
            float3 n = normalize(float3(-dn * 1.05 + soft * .30 + pn * float2(.35, .5) + (float2(vn(p * .05), vn(p * .05 + 8.)) - .5) * .05, 1.)); float e = room(float3(2. * n.z * n.xy, 2. * n.z * n.z - 1.), .03 + .06 * smoothstep(12., 4., hw));
            col = mix(col, shine(hd.c1, e * 1.18, 1.), cov); col += hd.c1 * .035 * exp(-out / 11.) * smoothstep(-32., -16., sd) * (1. - cov);
        } else if (m == 15) {                                           // 每一笔是一整块钻石
            col *= 1. - .7 * smoothstep(-26., 4., SD(p + lo * 10.)); float3 cg = float3(0.); float ca = 0.; float2 at2 = cell(p); float gl2 = 0.;
            for (int i = 0; i < 4; i++) {
                float2 jj = (i == 0 ? float2(-.37, -.13) : i == 1 ? float2(.13, -.37) : i == 2 ? float2(.37, .13) : float2(-.13, .37)) * px1; float4 z = ids.read(uint2(cell(p + jj) * fine), leaf); int hiBits = int(z.g * 255. + .5), id = int(z.r * 255. + .5) + (hiBits & 15) * 256; if (id == 0) continue;
                float rim = float(hiBits >> 4) / 15.; const device float4 *t = cut + id * 4; float4 e = t[3]; ca += .25; float2 q = p + jj - org0 - e.xy;
                float3 fc = chipLight(t[0], t[1], t[2], e, q, tilt, gl2); fc = max(fc, float3(.024, .027, .033) * (.35 + 1.1 * fract(e.z * 1.7)) * (1. + .012 * q.y * abs(e.w))); cg += .25 * max(fc, rim * float3(.40, .45, .52) * (.55 + .75 * fract(e.z * 2.3)));
            }
            col = mix(col, cg / max(ca, .01), ca);
        } else if (m == 16 || m == 17) {                                // 足金的字，点一颗大钻，或者镶一列长方钻
            col *= 1. - .72 * smoothstep(-26., 4., SD(p + lo * 10.)) * (1. - cov); float2 slope = dn * (m == 17 ? .55 : 1.); int many = int(cut[0].y + .5); float dark = 0., edge = 0.; float3 gemc = float3(0.);
            for (int i = 0; i < many; i++) {
                float4 a = cut[1 + i * 2], b = cut[2 + i * 2]; float2 q = p - org0 - a.xy; q = float2(dot(q, b.xy), dot(q, float2(-b.y, b.x))) / a.z; bool round = a.w < 0.;
                float out2 = round ? length(q) - 1. : max(abs(q.x) - a.w, abs(q.y) - 1.); out2 *= a.z; if (out2 > 5.) continue;
                dark = max(dark, smoothstep(2.2 * cut[0].z + .6, .6, out2)); float in = smoothstep(.5, -.5, out2); if (in <= 0.) continue;
                float g3 = 0.; float2 wob = (h2(float2(b.z * 917., 3.)) - .5) * (round ? .12 : .34) + tilt * .04; edge = in; gemc = float3(0.);
                for (int j = 0; j < 4; j++) { float2 jj = float2(j == 0 || j == 3 ? -.25 : .25, j < 2 ? -.25 : .25) * px1 * 1.3 / a.z; gemc += .25 * fire(stoneLight(q + jj, a.w, b.xy, wob, tilt) * (round ? 1.3 : 1.15), g3); }
            }
            float3 n = normalize(float3(-slope * 1.05 + soft * .30 + pn * float2(.35, .5), 1.)); float e = room(float3(2. * n.z * n.xy, 2. * n.z * n.z - 1.), .03 + .06 * smoothstep(12., 4., hw));
            float3 c = shine(hd.c1, e * 1.18, 1.) * (1. - .45 * dark); col = mix(col, c, cov); col = mix(col, gemc, edge);
        } else if (m == 3) {                                            // 焦墨
            float fib = (fb(p * float2(.22, .5)) - .5) * 2.6 + (vn(p * 1.1) - .5), s = sd + fib * .55, c0 = smoothstep(-.7, .7, s), dry = smoothstep(1.5, 2.3, al + fb(p * .013) * 2.6 - 1.05) * .8; col *= 1. - smoothstep(-7., 0., s) * .16;
            if (gd.temper.x < .12) {                                    // 不吸水：墨收成一汪一汪，鼓着，边上发亮
                float s3 = sd - 1.5 - 5.5 * smoothstep(.62, .30, fb(p * .030 + 11.)); s3 -= 9. * smoothstep(11., 4., hw) * smoothstep(.56, .44, vn(p * .075 + 2.)); float c3 = smoothstep(-.7, .7, s3), dome = smoothstep(13., 0., s3);
                float3 nd = normalize(float3(-g * dome * 1.15 + mid * .25, 1.)), r4 = float3(2. * nd.z * nd.xy, 2. * nd.z * nd.z - 1.), pool = float3(.006, .0058, .0065) + pow(env(r4, .02), 1.6) * float3(.055, .056, .060) + bg * .10 * dome;
                col = bg * (1. - .38 * smoothstep(-6., 1., SD(p + lo * 3.)) * (1. - c3)); col = mix(col, pool, c3 * .985);
            } else {                                                    // 吸水：往外洇一点；碰到金片就断开
                float3 n = normalize(float3(-g * smoothstep(4., 0., sd) * .22 + gn.xy * .8 + wv.xy * 1.1 + tb * al * .02, 1.)), ik = float3(.0065, .006, .0065) + env(float3(2. * n.xy, 1.), .42) * float3(.012, .0117, .0114);
                float fe = gd.temper.x, fz = (fb(p * .05) - .40) * 2. + (fb(float2(p.x * .05, p.y * .22)) - .5) * 1.1, ble = smoothstep(-15. * fe, 0., sd - 9. * fe * (.5 - fz)) * (1. - c0); col = mix(col, col * float3(.26, .265, .28), ble * .62 * step(sd, 1.));
                col = mix(col, ik, c0 * (.982 - .05 * fb(p * .05) + .03 * smoothstep(4., 0., s)) * (1. - dry) * (1. - .93 * flake));
            }
        } else if (m == 13) {                                           // 青花：钴料在釉下，边上洇开，积料处发黑
            float s = sd + (fb(p * .18) - .5) * 3., c0 = smoothstep(-2.8, 1.5, s), wash = fb(p * .035) * .75 + al * .10 - .12 * smoothstep(0., hw, sd) + .22;
            float3 pc = mix(hd.c2, hd.c1, clamp(wash * 1.25 + .18 * smoothstep(6., 1., s), 0., 1.)); pc = mix(pc, float3(.006, .008, .02), smoothstep(.60, .78, fb(p * .09 + 31.)) * .55);
            float3 r = float3(2. * wv.z * wv.xy, 2. * wv.z * wv.z - 1.); col = mix(col, pc * clamp(base / float3(max(lum(base), .05)) * .95, .35, 1.4) * 1.05 + env(normalize(r), .05) * gd.look.x * 1.2, c0 * .95);
        } else if (m == 4) {                                            // 石青、朱砂：磨成粉的矿石
            float s = sd + (vn(p * .8) - .5) * 1.3, c0 = smoothstep(-.6, .6, s); float2 cl = floor(p / 1.6); float gr = h1(cl), thin = smoothstep(1.2, 2.6, al * .8 + (fb(p * .02) - .4) * 2.6);
            float3 pc = mix(hd.c1, hd.c2, clamp(fb(p * .03) * 1.5 - .35 + (gr - .5) * .55, 0., 1.)) * (.78 + .50 * gr), n = normalize(float3(-g * smoothstep(3.5, 0., sd) * .7 + (h2(cl) - .5) * .55, 1.)); pc *= .38 + .68 * max(dot(n, k), 0.) / k.z;
            float2 c3 = floor(p / 2.4); float3 rn = normalize(float3((h2(c3 + 5.) - .5) * 1.5, 1.)); pc += step(.86, h1(c3 + 31.)) * pow(max(dot(rn, hv), 0.), 90.) * mix(float3(1.), hd.c2 * 4., .4) * .9;
            pc *= 1. - .22 * smoothstep(3., .5, s); col *= 1. - .30 * smoothstep(-3., 1.5, SD(p + lo * 2.)) * (1. - c0); col = mix(col, pc, c0 * (.97 - .45 * thin));
        } else if (m == 5) {                                            // 泥金、泥银：细箔调胶写的
            float s = sd + (vn(p * .7) - .5) * 1.1, c0 = smoothstep(-.6, .6, s); float2 cl = floor(p / 1.4);
            float3 n = normalize(float3((h2(cl) - .5) * .24 + wv.xy * 1.4 + tb * al * .085 - g * smoothstep(3., 0., sd) * .25 + mid * .4, 1.)), c = metal(hd.c1, n, .42) * 1.12 * (.84 + .22 * h1(cl + 3.));
            col = mix(col, c, c0 * (.96 - .62 * smoothstep(1.1, 2.2, al + (fb(p * .016) - .35) * 2.)));
        } else if (m == 8) {                                            // 掐丝珐琅
            float w0 = 3.3, so = smoothstep(-2.5, 1., SD(p + lo * 1.6)) * (1. - cov); col *= 1. - .4 * so; float wi = 1. - smoothstep(w0 - .7, w0 + .3, abs(sd - w0 + .4)), q = clamp((sd - w0 + .4) / w0, -1., 1.);
            float3 n = normalize(float3(g * q + wv.xy * 1.2 + (float2(vn(p * .12), vn(p * .12 + 4.)) - .5) * .25, 1.)), gold = metal(AU, n, .18) * 1.2; float cc = smoothstep(w0 * 2., hw * .95 + w0, sd + (fb(p * .05) - .5) * 9.);
            float3 en = mix(hd.c1, hd.c2, cc * .85) * (.86 + .28 * fb(p * .06 + 3.) + .22 * (vn(p * .9) - .5)), n2 = normalize(float3(g * smoothstep(w0 * 2. + 5., w0 * 2., sd) * .5 + wv.xy, 1.)); en = en * (.55 + .5 * dot(n2, k) / k.z) + env(float3(2. * n2.xy, 1.), .06) * .05;
            col = mix(col, mix(en, gold, wi), cov);
        } else if (m == 10) {                                           // 平绣：一针挨一针
            float s = sd + st * .75, c0 = smoothstep(-.6, .6, s), u = clamp(sd / hw, 0., 1.), dome = 1. - u; col *= 1. - .55 * smoothstep(-6., 2., SD(p + lo * 4.5)) * (1. - c0);
            float ta = th + 1.2566; float2 t2 = float2(cos(ta), sin(ta)); float3 t3 = normalize(float3(t2, -dot(-g, t2) * dome * .9 + st * .05)); float sh = dot(t3, hv), sp = pow(max(1. - sh * sh, 0.), 41.), sp2 = pow(max(1. - pow(sh + .18, 2.), 0.), 12.);
            float3 n = normalize(float3(-g * dome * .8 + float2(-t2.y, t2.x) * st * .30, 1.)); float di = max(dot(n, k), 0.) / k.z; float3 sc = mix(hd.c1, hd.c2, clamp(u * .8 + st * .10 + (fb(p * .02) - .5) * .8, 0., 1.));
            float3 c = sc * (.20 + .62 * di) * (.86 + .17 * st) + sc * sp2 * .45 + mix(sc, float3(1.), .45) * sp * .42 * (.75 + .3 * st); c *= .55 + .45 * smoothstep(0., 3.5, s); col = mix(col, c, c0);
        } else if (m == 11) {                                           // 织金：一格一格织出来
            float P = 4.6; float2 c = floor(p / P), f = fract(p / P) - .5; float on = step(0., SD((c + .5) * P)), s2 = SD((c + float2(.5, 1.5)) * P), tie = step(fmod(abs(c.x + c.y * 2.), 5.), .5);
            float3 n = normalize(float3((h2(c) - .5).x * .10 + wv.x * 1.5, f.y * 1.25 + wv.y * 1.5 + (h1(c.yy) - .5) * .20, 1.)), cc = metal(AU, n, .30) * 1.18 * (.80 + .30 * h1(float2(floor(c.x / 7.), c.y))); cc *= smoothstep(.62, .30, abs(f.y));
            cc = mix(cc, base * 1.5 * (.6 + .8 * smoothstep(.5, .1, length(f))), tie * .85); col *= 1. - .25 * (1. - on) * step(0., s2); col = mix(col, cc, on);
        } else if (m == 12) {                                           // 盘金：金线顺着笔画一圈圈盘进去
            float P = 6.4, f = fract(sd / P), so = smoothstep(-5., 2., SD(p + lo * 4.)) * (1. - cov); col *= 1. - .55 * so; float2 t2 = float2(-g.y, g.x); float al2 = dot(p, tg), tw = sin(al2 * .95 + (f - .5) * 4.6), cr = (f - .5) * 2.;
            float3 n = normalize(float3(g * cr * .95 + t2 * tw * .42 + wv.xy, 1.)), c = metal(hd.c1, n, .24) * 1.25 * (.72 + .34 * tw); c *= smoothstep(1.02, .62, abs(cr)) * .9 + .1;
            float rg = floor(sd / P), cs = smoothstep(.10, .04, abs(fract(al2 / 34. + rg * .5) - .5)); c = mix(c, hd.c2 * (.5 + .7 * (1. - cr * cr)), cs * .85); col = mix(col, c, cov);
        }
        return col;
    }
};
