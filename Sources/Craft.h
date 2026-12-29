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

// ---- 动的时候 ----
// 热的东西自己发的光：照普朗克公式算，K 是开尔文温度，1337 是金的熔点
static float3 glow(float K) { float3 l = float3(610., 550., 465.); float3 e = exp(-1.4388e7 / (l * max(K, 300.)) + 1.4388e7 / (610. * 1420.)) * float3(1., 1.68, 3.88) * 1.15; return e / (1. + .24 * e.x); }
static float3 heat(float h) { return float3(2.6, .75, .12) * h + float3(2., 1.6, .7) * h * h * h; }
// 熔金的温度：倒下去一千六百度上下，边上先凝，心里后凝，凝住以后慢慢凉
static float cool(float age, float u) { float tf = .55 + 1.5 * u; return age < tf ? mix(1640., 1337., smoothstep(0., 1., age / tf)) : 300. + 1037. * exp(-(age - tf) / 1.35); }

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
    texture2d_array<float> burn;                                        // 火什么时候烧到这里、离烧掉的边多远
    float age, time, press, unit, wide, body;                           // 落笔多久了（静下来是 1000）、钟、按得多实、字有多大（样图那么大是 1）、这一格多宽、字号
    float cvr, over;                                                          // 画完以后：这一点有几分是字
    constant float4 *rub;                                           // 手指擦过的几处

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
    // 出了这一格，离得越远越往外
    float SD(float2 p) { float2 c = (p - org) * scale + at, q = clamp(c, lo2, hi2); return A(p).x - length(c - q) / scale.x; }
    float2 F(float2 p) { constexpr sampler s(filter::linear, address::clamp_to_edge); float2 c = (p - org) * scale + at, q = clamp(c, lo2, hi2); float2 v = burn.sample(s, q, page, level(0.)).xy; v.y -= length(c - q) / scale.x; return v; }
    // 一个字里也有先后：从右上写到左下
    float ord(float2 p) { float2 r = clamp((p - org0) / wide, 0., 1.); return .75 * (r.y * .65 + (1. - r.x) * .35); }
    // 四周还烫着的笔画，一共照过来多少热
    float around(float2 p) { float s = 0.; for (int i = 0; i < 14; i++) { float a = float(i) * 2.39996, q = (6. + float(i) * 4.6) * unit; float2 t = p + float2(cos(a), sin(a)) * q; if (SD(t) > 0.) { float ag = age - ord(t); s += step(0., ag) * exp(-max(ag - .8, 0.) / 1.3) * (1. - float(i) / 17.); } } return s / 4.9; }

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

    /// 熔金。怕火的纸和丝先黄、再焦，一圈火线往外走一小段自己灭，烧过的地方就那样留着；竹木只焦一道；铜石瓷烧不着，留一圈热过的颜色
    float3 molten(float2 p, float3 col, float3 bg, float sd, float hw, float2 dn, float2 g, float2 lo, float now, float vis, float cov) {
        float4 tp = gd.temper; bool burns = tp.y > .5 && tp.z < .5 && abs(tp.w) < .04; bool alive = age < 100.; float3 k = key();
        float3 hot = tp.w < -.04 ? float3(0.) : tp.w > .04 ? float3(0., 0., 1.) : tp.z > .5 ? float3(.75, 1., 0.) : max(tp.x, tp.y) > .1 ? float3(1., 0., 0.) : float3(.5, 0., 0.);
        float u = clamp(sd / max(hw, 2.), 0., 1.), K = cool(max(now, 0.), u), dd = max(-sd, 0.) / unit; float2 pu = p / unit;
        if (burns) {
            float2 E = F(p); float a1 = alive ? age - E.x : 1e3, e1 = E.y / unit + (fb(pu * .06) - .5) * 9. + (fb(pu * .22) - .5) * 5. + (vn(pu * float2(.9, .25)) - .5) * 2.2;       // 大于零是烧掉的地方
            float inB = smoothstep(-.8, .8, e1), pre = max(-a1, 0.), hin = e1 > 0. ? smoothstep(1.5, .12, pre) : smoothstep(1.3, 0., max(-a1 - .2, 0.)), halo = (e1 > 0. ? hin : hin * smoothstep(-34., -1., e1)) * (alive ? smoothstep(-.12, .10, age - ord(p)) : 1.), tn = halo * (.75 + .5 * fb(pu * .05));
            float3 pap = bg * mix(float3(1.), float3(.88, .66, .36), smoothstep(0., .55, tn)); pap = mix(pap, float3(.17, .075, .028) * (.7 + .6 * vn(pu * .3)) * min(1., lum(bg) * 2.2 + .25), smoothstep(.50, .92, tn) * (e1 > 0. ? 1. : smoothstep(-13., -2., e1))); pap = mix(pap, float3(.012, .010, .009), e1 > 0. ? smoothstep(.16, .03, pre) : smoothstep(-5.5, -1.2, e1) * step(0., a1));
            float3 desk = float3(.085, .058, .038) * (.55 + .9 * fb(float2(pu.x * .12, pu.y * .012))) * (.35 + .65 * smoothstep(2., 16., e1));       // 纸下面的桌面
            float2 cq = pu * .05 + float2(fb(pu * .02), fb(pu * .02 + 7.)) * 1.6, fw = pu + float2(fb(pu * .018), fb(pu * .018 + 5.)) * 46.; float cr = abs(fb(cq) - .5), kept = smoothstep(.47, .53, fb(pu * .026 + 13.) + .05 * (vn(pu * .35) - .5) + .26 * smoothstep(16., 0., e1) - .06 * smoothstep(1., 4., a1) + .10 * smoothstep(12., 3., dd));
            float fib = smoothstep(.10, 0., abs(fb(float2(fw.x * .03 + fw.y * .05, fw.y * .10 - fw.x * .06) * float2(.5, 2.4)) - .5)) * .75 + smoothstep(.09, 0., abs(fb(float2(fw.x * .11 + fw.y * .07, fw.y * .02 - fw.x * .03) * float2(2., .5) + 9.) - .5)) * .55; float3 nA = normalize(float3((float2(fb(cq * 1.7 + 3.), fb(cq * 1.7 + 9.)) - .5) * 2.4, 1.));
            float3 ash = float3(.020, .019, .019) * (.35 + 1.5 * max(dot(nA, k), 0.)) + float3(.075, .072, .070) * smoothstep(.55, .85, fb(pu * .09 + 21.)) * smoothstep(.3, 2.5, a1); ash *= (1. - .6 * smoothstep(.05, 0., cr)) * (.55 + 1.7 * fib); ash += float3(.105, .10, .095) * smoothstep(.46, .66, fb(pu * .055 + 41.)) * smoothstep(12., 1., e1) * smoothstep(.4, 2., a1);
            float gone = smoothstep(0., .5, a1); float3 burnt = mix(ash, desk, (1. - kept) * gone) + float3(.10, .082, .065) * smoothstep(.06, 0., abs(kept - .45)) * gone * .55;
            if (alive) burnt += glow(mix(1180., 820., clamp(a1 / 2.6, 0., 1.))) * smoothstep(.030, 0., cr) * smoothstep(.52, .70, fb(pu * .013 + time * .05 + 2.)) * exp(-max(a1, 0.) / 1.5) * 1.3 * step(0., a1);       // 灰里零星几处余烬
            float done = inB * step(0., a1); col = mix(pap, burnt, done);
            float rim = smoothstep(4.2, .8, abs(e1 + 3.2)) * step(-.05, a1) * step(e1, 1.); float2 ge = float2(F(p + float2(4, 0)).y - F(p - float2(4, 0)).y, F(p + float2(0, 4)).y - F(p - float2(0, 4)).y); ge /= max(length(ge), .5); float fc = dot(ge, normalize(lo + 1e-4)); col += rim * max(fc, 0.) * float3(.34, .25, .165) * smoothstep(-6., -2., e1) * min(1., lum(bg) * 2. + .15); col *= 1. - done * .55 * smoothstep(12., 0., e1) * max(-fc, 0.);       // 卷起来的纸边
            if (alive && age < 12.) {
                float fl = a1 + (vn(pu * .10 + time * float2(.6, -1.)) - .5) * .16, band = smoothstep(-.10, 0., fl) * smoothstep(.34, .03, fl) * smoothstep(-6., 1., e1), pat = smoothstep(.22, .62, fb(pu * .045 + time * float2(.25, -.7)) + .12), al = smoothstep(-6., 4., e1);       // 火线：贴着没烧的那边发蓝，往里橙红
                col = mix(col, float3(0.), band * .6); col += glow(1080. + 430. * pat) * band * (.55 + 1.5 * pat) * al; col += float3(.05, .10, .34) * smoothstep(-.20, -.06, fl) * smoothstep(.02, -.05, fl) * pat * al * .9;
                col += base * glow(1330.) * (e1 < 8. ? exp(-abs(a1) / .45) * smoothstep(-70., 0., e1) : 0.) * .22;
                float fm = 0., fh = 0., jt = (h1(floor(p)) - .5) * .05;                       // 几朵小火苗，往上舔
                for (int i = 1; i <= 11; i++) { float v = (float(i) - .5) / 11. + jt; float2 q = p + float2((vn(float2(pu.x * .02 + v * 1.1, time * 2.6 + pu.y * .012)) - .5) * 34. * v, v * 66.) * unit, z = F(q); float b1 = age - z.x, w = smoothstep(-.05, .05, b1) * smoothstep(.42, .12, b1) * step(0., z.y) * smoothstep(.60, .74, fb(float2(q.x / unit * .017, time * .55) + q.y / unit * .004) + .06) * (1. - v) * (1. - v * .4); if (w > fm) { fm = w; fh = v; } }
                float tong = smoothstep(.08, .55, fm * (.75 + .6 * vn(pu * float2(.09, .05) + float2(0., time * 5.)))); col = mix(col, col * .18, tong * .8); col += mix(float3(2.6, 1.45, .34), float3(1.6, .36, .035), fh * 1.15) * tong * .85;
                float lit = around(p); col += (base * .8 * (1. - done) + .02) * glow(1430.) * lit * (1. - cov);
            }
        } else {
            float rg = 1. - exp(-max(now, 0.) / 1.1), ns = (fb(hot.y > .5 ? float2(pu.x * .16, pu.y * .012) : pu * .045) - .42) * 2. + (vn(pu * (hot.y > .5 ? float2(.5, .04) : float2(.35))) - .5) * .5, d2 = dd * (1. - ns * .55) / max(rg, .03), zone = vis * step(sd, 0.);
            if (hot.x > 0.) {
                zone *= smoothstep(62., 44., dd); float yel = smoothstep(46., 14., d2) * zone, brn = smoothstep(24., 9., d2) * zone, chr = smoothstep(12.5, 6., d2) * zone;
                col = mix(col, mix(col * float3(.86, .62, .34), mix(float3(lum(col)), col, .4) * float3(.36, .19, .09), 0.), yel * .80); col = mix(col, mix(float3(lum(bg)), bg, .4) * float3(.36, .19, .09), brn * .92 * hot.x); col = mix(col, float3(.012, .0095, .008) * (1. + 1.5 * vn(pu * .4)), chr * mix(.8, 1., hot.x));
                float cu = smoothstep(3., .6, abs(d2 - 12.5)) * zone * (1. - hot.y); col += cu * max(dot(-g, normalize(lo + 1e-4)), 0.) * float3(.20, .15, .10) * min(1., lum(bg) * 2. + .1); if (hot.y > .5) col *= 1. - .7 * chr * smoothstep(.62, .7, vn(pu * float2(.32, .03) + 9.));
                if (alive) col += glow(1130. + 190. * vn(pu * .12 + time * .7)) * smoothstep(3.4, .2, abs(d2 - 12. + 1.6 * (vn(pu * .2 + time) - .5))) * zone * exp(-max(now - .4, 0.) / .9) * smoothstep(0., .2, now) * 2.2 * smoothstep(.35, .65, vn(pu * .06 + 3.));       // 正在烧的那条线，暗红，一会儿就灭
            } else {
                float x = clamp(1. - dd / 44. * (1. - ns * .30), 0., 1.) * zone * rg; float3 tint = hot.z < .5 ? mix(float3(1.), mix(float3(1.10, .86, .50), mix(float3(.86, .46, .42), float3(.42, .40, .66), smoothstep(.70, .92, x)), smoothstep(.40, .72, x)), smoothstep(.08, .40, x)) : mix(float3(1.), float3(1.16, .70, .56), smoothstep(.1, .8, x));
                col *= mix(float3(1.), tint, .85); col *= 1. - .35 * smoothstep(.8, 1., x);
            }
            if (alive || press > .02) { float lit = alive ? around(p) : press * exp(-dd / 20.); col += (base * 1.05 + .03) * glow(1450.) * lit * (1. - cov); }
        }
        // 金本身：先红热，凝住的一瞬皮上起一层细霜，再亮起来
        float2 fl2 = alive || press > .02 ? float2(fb(pu * .03 + float2(time * .35, 0.)), fb(pu * .03 + float2(4., time * .31))) - .5 : float2(0.); float liq = smoothstep(1320., 1345., K); float3 n = normalize(float3(-dn * mix(1.05, .55, liq) + fl2 * 1.1 * liq + (float2(fb(p * .011), fb(p * .011 + 9.)) - .5) * .30 + pn * float2(.35, .5), 1.));
        float3 c = shine(hd.c1, room(float3(2. * n.z * n.xy, 2. * n.z * n.z - 1.), .03 + .06 * smoothstep(12., 4., hw)) * 1.18, 1.); c *= 1. - .35 * smoothstep(1336., 1300., K) * smoothstep(700., 1200., K) * vn(p * .5); c = c * (1. - .45 * liq) + glow(K + 60. * fl2.x) * 1.5;
        col *= 1. - .5 * smoothstep(-24., 4., SD(p + lo * 10.)) * (1. - cov) * vis * smoothstep(1., 2.6, now); return mix(col, c, cov);
    }

    /// 贴金箔
    float3 foil(float2 p, float3 col, float3 bg, float sd, float2 lo, float cov) {
        bool alive = age < 100.; float P = 150. * max(unit, .55), s = P / 150., hit = 0., sh = 0.; float3 cc = float3(0.); float2 ce = floor(p / P);
        for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
            float2 cI = ce + float2(i, j), rr = h2(cI + 3.); if (alive && SD((cI + .5) * P) < -118. * s) continue; float a1 = alive ? age - (.1 + ord((cI + .5) * P) * 1.6 + rr.x * .7) : 1e3; if (a1 < 0.) continue; float f = exp(-a1 * 2.6), bo = alive ? max(0., age - 3.4 - rr.y * .7) : 9.;
            float2 ct = (cI + .5) * P + (rr - .5) * 16. * s + float2(sin(a1 * 3. + rr.x * 6.) * 46., -150.) * f * s, dr = float2(bo * bo * 300., -bo * bo * 90. - bo * 20.) * s; float an = (rr.y - .5) * .12 + f * .9 * (rr.x - .5), edge = 88. * s * (1. + .18 * f) + (vn(p * .06 + rr * 50.) - .5) * 9. * s;
            float2 q0 = turn(float2(cos(an), sin(an)), p - ct), q1 = turn(float2(cos(an), sin(an)), p - ct - dr); float in0 = smoothstep(1.5, -1.5, max(abs(q0.x), abs(q0.y)) - edge), in1 = smoothstep(1.5, -1.5, max(abs(q1.x), abs(q1.y)) - edge) * (1. - smoothstep(.5, 1.3, bo)), ish = smoothstep(26. * s, -10. * s, max(abs(q0.x - lo.x * 30. * f * s), abs(q0.y - lo.y * 30. * f * s)) - edge) * f;
            float on = mix(in1, in0, smoothstep(-.6, .6, sd)); float2 nn = (rr - .5) * .16 + (float2(fb(q0 * .014 / s + rr * 9.), fb(q0 * .014 / s + rr * 9. + 5.)) - .5) * (.22 + 1.6 * f); float3 g1 = metal(AU, normalize(float3(nn + pn * float2(.5, .7), 1.)), .30) * 1.05; g1 /= max(1., max(g1.x, max(g1.y, g1.z))); sh = max(sh, ish * .5); cc = mix(cc, g1, on); hit = max(hit, on);
        }
        col *= 1. - sh * (1. - hit); cc = mix(cc, bg * 1.1, smoothstep(.045, 0., abs(fb(p * .022 + 40.) - .5)) * smoothstep(.5, .7, fb(p * .01)) * .55 * smoothstep(-.6, .6, sd)); col = mix(col, cc, hit); over = hit;
        if (press > .02) col += AU * press * smoothstep(-.6, .6, sd) * .5 * smoothstep(.55, .8, vn(p * .05 + time * 3.));
        return alive && age < 1.4 ? mix(col, col * .80 + float3(.03, .02, 0.), smoothstep(-.6, .6, sd) * .5 * (1. - hit)) : col;       // 先刷的一层胶
    }

    /// 底上落了字的样子。cov 是字形的浓淡；bg 带出没有字时的底
    float3 shade(float2 p, thread float3 &bg0) {
        bool alive = age < 100.; float hazy = 0.;
        if (alive && hd.kind == 24 && age < 9.) {                       // 热气只在字的四周轻轻扭一扭
            float dd = -SD(p); hazy = exp(-max(dd, 0.) / (18. * unit)) * step(0., dd) * smoothstep(0., .3, age) * exp(-max(age - 1.5, 0.) / 1.6);
            float2 q = p * .022 + float2(0., time * 1.9); if (hazy > .01) p += (float2(vn(q), vn(q + 17.)) - .5) * 5. * hazy * unit;
        }
        float3 bg = ground(p); bg0 = bg; cvr = 0.; over = 0.;
        bool chalk = gd.kind == -2 && lum(bg) < .02 && (hd.kind == 3 || hd.kind == 20); if (chalk) base = bg = float3(1.);       // 纯黑上写墨看不见：换成白粉，照白纸上的墨翻过来
        float4 a = A(p), b = B(p); float sd = alive || hd.kind >= 19 ? SD(p) : a.x, hw = max(a.y, 1.); float2 dn = a.zw; int m = hd.kind;
        float2 g = float2(SD(p + float2(2, 0)) - SD(p - float2(2, 0)), SD(p + float2(0, 2)) - SD(p - float2(0, 2))) / 4.; float gl = length(g); g = gl > .01 ? g / max(gl, .35) : float2(0.);
        float th = .5 * atan2(b.y * 2. - 1., b.x * 2. - 1.), st = (b.z - .5) * 6., al = (b.w - .5) * 6.; float2 tg = float2(cos(th), sin(th)), cross = float2(-tg.y, tg.x);
        float now = alive ? age - ord(p) : 1e3; now = press > .02 ? min(now, (1. - press) * 2.2) : now;       // 按住的地方像刚写下
        float vis = smoothstep(0., .05, now), gone1 = smoothstep(.2, 1.6, now);
        float3 k = key(), hv = normalize(k + float3(0, 0, 1)); float2 lo = k.xy / k.z; float out = max(-sd, 0.), chip = 0.;
        bool heavy = m == 14 || m == 15 || m == 16 || m == 17 || m == 12, bright = heavy || m == 0 || m == 7 || m == 11;
        // 字和底互相影响：只看两边的脾气，不为哪一种搭配单独写
        if (out > 0.) {
            float3 plain = bg;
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
            bg = mix(plain, bg, gone1);
        }
        if (m == 0 || m == 1 || m == 7) {                               // 刻：脆的崩口，顺纹的劈开，韧的翻毛边
            if (gd.temper.w > .05) { float ad = gd.temper.w * (11. * smoothstep(.56, .74, fb(p * .052 + 7.)) + 2.2 * (vn(p * .22) - .5)), s2 = sd + ad; chip = smoothstep(-.6, .6, s2) * (1. - smoothstep(-.6, .6, sd)); sd = mix(sd, min(s2, 3.), chip); }
            if (gd.temper.z > .05) { float ad = gd.temper.z * (3. + 17. * g.y * g.y) * smoothstep(.55, .80, fb(float2(p.x * .42, p.y * .010) + 3.)), s2 = sd + ad; chip = smoothstep(-.6, .6, s2) * (1. - smoothstep(-.6, .6, sd)); sd = mix(sd, min(s2, 2.2), chip); }
            if (gd.temper.w < -.05) { float w = (1.6 + 3.2 * fb(p * .06 + 5.)) * -gd.temper.w, bu = smoothstep(w, w * .4, out) * smoothstep(0., .8, out); float3 nb = normalize(float3(-g * mix(-1.2, 1.4, smoothstep(0., w, out)), 1.)); bg = mix(bg, bg * .5 + metal(float3(.80, .55, .33), nb, .25) * .75, bu * step(sd, 0.)); }
        }
        float3 col = bg; float cov = smoothstep(-.55, .55, sd) * vis; float2 tb = tg.yx * float2(-1, 1);
        float2 soft = float2(fb(p * .011), fb(p * .011 + 9.)) - .5, mid = float2(fb(p * .02), fb(p * .02 + 5.)) - .5;

        if (m == 0 || m == 6) {                                         // 错金、描金：磨平的金属
            float wear = m == 0 ? smoothstep(.60, .78, fb(p * .035) + .35 * (vn(p * .4) - .5) + .25 * smoothstep(3., 0., sd)) : 0., rim = smoothstep(m == 6 ? 5. : 3., 0., sd) * (m == 6 ? .55 : .30);
            float3 n = normalize(float3(-g * rim + wv.xy * 1.3 + (float2(fb(p * .03), fb(p * .03 + 9.)) - .5) * .34 + tb * al * .018 + gn.xy * .22, 1.));
            float3 c = metal(hd.c1, n, m == 6 ? .16 : .26) * 1.15; c *= 1. - .10 * smoothstep(.2, 2.2, abs(al)); c = mix(c, bg * 1.05, wear * .85); float hot = exp(-now * 1.6); c = mix(c, c * .6 + heat(hot), clamp(hot * 1.3, 0., 1.));
            if (m == 6) { float so = smoothstep(-3.5, 1., SD(p + lo * 2.6)) * (1. - cov); col *= 1. - .35 * so; }
            col = mix(col, c, cov); col *= 1. - (m == 0 ? smoothstep(1.7, .2, abs(sd)) * .62 * vis : 0.); col += heat(hot) * .10 * exp(-out / 9.) * vis * (1. - cov);
        } else if (m == 1 || m == 7) {                                  // 刻：填朱、填绿；阴刻填金
            float kd = smoothstep(0., .9, now), dm = min(hw, 17.), d = min(sd, dm), sl = (m == 7 ? .95 : 1.25) * kd, flat = smoothstep(dm - 1., dm + 1.5, sd), ch = st * .10 + (vn(p * .55) - .5) * .35;
            float3 n = normalize(float3(g * sl * (1. - flat) + tg * ch * .7 + gn.xy * .6, 1.)); float di = max(dot(n, k), 0.) / k.z, hs = 0.;
            for (int i = 1; i <= 6; i++) { float t = float(i) * 1.7, hq = -max(min(SD(p + lo * t), dm), 0.) * sl, hr = -max(d, 0.) * sl + t; hs = max(hs, smoothstep(0., 2.2, hq - hr)); }
            float3 bb = m == 7 ? base : mix(base, float3(lum(base)) * float3(1.05, 1., .92) * 1.25, .55 * float(hd.c2.x < .5)), c = bb * (.24 + .80 * di) * (1. - .62 * hs * kd);
            if (chip > 0.) { bool grain = gd.temper.z > .05; float3 nc = normalize(float3((h2(floor(p / (grain ? float2(5., 60.) : float2(15.))) + 1.) - .5) * (grain ? .5 : .9) + (float2(vn(p * .2), vn(p * .2 + 4.)) - .5) * .6, 1.)); c = mix(c, mix(base, float3(lum(base)) * (grain ? float3(1.5, 1.05, .62) : float3(1.12, 1.06, .96)), .65) * 1.45 * max(dot(nc, k), 0.) / k.z, chip * kd); }
            float fl = smoothstep(.15, .6, hd.c1.r + hd.c1.g + hd.c1.b) * (1. - chip);
            if (fl > 0. && m == 1) { float3 pc = hd.c1 * (.8 + .5 * (h1(floor(p)) - .5) + .25 * (vn(p * .3) - .5)); c = mix(c, pc * (.35 + .75 * di) * (1. - .5 * hs), fl * .92 * smoothstep(.6, 1.7, now) * (1. - hd.c2.y * smoothstep(.42, .70, fb(p * .045) + .25 * (vn(p * .5) - .5) + .10 * flat))); }
            if (m == 7) { float3 n2 = normalize(float3(g * sl * .8 * (1. - flat) + wv.xy + (h2(floor(p / 1.5)) - .5) * .30 + tg * al * .04, 1.)); c = mix(c, metal(AU, n2, .34) * 1.15 * (1. - .45 * hs), smoothstep(.5, 1.6, now) * (1. - chip) * (.94 - .35 * smoothstep(.62, .8, fb(p * .06)))); }
            col = mix(col, c, cov); col += smoothstep(2.6, .3, abs(sd + .8)) * max(dot(-g, normalize(lo + 1e-4)), 0.) * bg * .55 * kd * vis;
            if (alive) col = mix(col, base * 1.6, .8 * step(.985, h1(floor(p / 2.) + floor(time * 9.))) * exp(-out / 10.) * smoothstep(1.3, .1, now) * vis);       // 石屑
        } else if (m == 14) {                                           // 足金立体字：浇铸、打磨、抛光
            float so = smoothstep(-26., 4., SD(p + lo * 10.)) * (1. - cov); col *= 1. - .72 * so * vis;
            float3 n = normalize(float3(-dn * 1.05 + soft * .30 + pn * float2(.35, .5) + (float2(vn(p * .05), vn(p * .05 + 8.)) - .5) * .05, 1.)); float e = room(float3(2. * n.z * n.xy, 2. * n.z * n.z - 1.), .03 + .06 * smoothstep(12., 4., hw));
            float hot = exp(-now * 1.1); float3 c = shine(hd.c1, e * 1.18, 1.); c = mix(c, c * .5 + heat(hot), clamp(hot * 1.4, 0., 1.));
            col = mix(col, c, cov); col += (hd.c1 * .035 * exp(-out / 11.) * smoothstep(-32., -16., sd) * vis + heat(hot) * .12 * exp(-out / 14.) * vis) * (1. - cov);
        } else if (m == 25) {                                           // 嵌金：平平地嵌在漆里，不鼓起来。一道光横着盖过整个题目，每个字错开一点点
            float light = smoothstep(.35, .7, lum(ungam(raw))), d = pn.y - .9 * pn.x + .58 + (tilt.x + tilt.y) * .05 + (h1(floor(org0 / 40.)) - .5) * .035, warm = exp(-d * d / .0118), peak = smoothstep(.062, .012, abs(d));
            float3 c = mix(mix(float3(.775, .605, .335), float3(.84, .66, .37), smoothstep(-.55, 0., d) * smoothstep(.75, .1, d)), float3(.953, .792, .515), warm); c = mix(c, float3(1., .955, .815), peak);
            c *= .985 + .03 * vn(p * float2(1.1, .012)) + .02 * (vn(p * float2(.35, .006) + 9.) - .5); c = mix(c, c * float3(.875, .804, .643), light);
            float2 o = -g; float low = max(dot(o, float2(.57, .82)), 0.), high = max(dot(o, float2(-.66, -.75)), 0.), thin = smoothstep(-2.4, -.9, sd) * (1. - cov) * vis;
            col = mix(col, ungam(mix(float3(.173, .102, .024), float3(.42, .26, .063), light)), thin * low * .95); col = mix(col, ungam(float3(1., .941, .784)), thin * high * .62 * (1. - light));
            col = mix(col, ungam(c), cov);
        } else if (m == 15) {                                           // 每一笔是一整块钻石
            col *= 1. - .7 * smoothstep(-26., 4., SD(p + lo * 10.)); float3 cg = float3(0.); float ca = 0.; float2 at2 = cell(p); float gl2 = 0.;
            for (int i = 0; i < 4; i++) {
                float2 jj = (i == 0 ? float2(-.37, -.13) : i == 1 ? float2(.13, -.37) : i == 2 ? float2(.37, .13) : float2(-.13, .37)) * px1; float4 z = ids.read(uint2(cell(p + jj) * fine), leaf); int hiBits = int(z.g * 255. + .5), id = int(z.r * 255. + .5) + (hiBits & 15) * 256; if (id == 0) continue;
                float rim = float(hiBits >> 4) / 15.; const device float4 *t = cut + id * 4; float4 e = t[3]; ca += .25; float2 q = p + jj - org0 - e.xy;
                float3 fc = chipLight(t[0], t[1], t[2], e, q, tilt, gl2); fc = max(fc, float3(.024, .027, .033) * (.35 + 1.1 * fract(e.z * 1.7)) * (1. + .012 * q.y * abs(e.w))); cg += .25 * max(fc, rim * float3(.40, .45, .52) * (.55 + .75 * fract(e.z * 2.3)));
            }
            ca *= smoothstep(0., .35, now); col = mix(col, cg / max(ca, .01) * smoothstep(0., .35, now), ca);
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
            float3 c = shine(hd.c1, e * 1.18, 1.) * (1. - .45 * dark); float hot = exp(-now * 1.1); c = mix(c, c * .5 + heat(hot), clamp(hot * 1.4, 0., 1.)); col = mix(col, c, cov); col = mix(col, gemc, edge * smoothstep(.9, 1.5, now));
        } else if (m == 3) {                                            // 焦墨
            float fib = (fb(p * float2(.22, .5)) - .5) * 2.6 + (vn(p * 1.1) - .5), s = sd - mix(hw * .75, 0., smoothstep(0., .9, now)) + fib * .55, c0 = smoothstep(-.7, .7, s) * vis, dry = smoothstep(1.5, 2.3, al + fb(p * .013) * 2.6 - 1.05) * .8; col *= 1. - smoothstep(-7., 0., s) * .16 * vis;
            if (gd.temper.x < .12) {                                    // 不吸水：墨收成一汪一汪，鼓着，边上发亮
                float s3 = sd - mix(hw * .75, 0., smoothstep(0., .9, now)) - 1.5 - 5.5 * smoothstep(.62, .30, fb(p * .030 + 11.)); s3 -= 9. * smoothstep(11., 4., hw) * smoothstep(.56, .44, vn(p * .075 + 2.)); float c3 = smoothstep(-.7, .7, s3) * vis, dome = smoothstep(13., 0., s3);
                float3 nd = normalize(float3(-g * dome * 1.15 + mid * .25, 1.)), r4 = float3(2. * nd.z * nd.xy, 2. * nd.z * nd.z - 1.), pool = float3(.006, .0058, .0065) + pow(env(r4, .02), 1.6) * float3(.055, .056, .060) + bg * .10 * dome;
                col = bg * (1. - .38 * smoothstep(-6., 1., SD(p + lo * 3.)) * (1. - c3)); col = mix(col, pool, c3 * .985);
            } else {                                                    // 吸水：往外洇一点；碰到金片就断开
                float3 n = normalize(float3(-g * smoothstep(4., 0., sd) * .22 + gn.xy * .8 + wv.xy * 1.1 + tb * al * .02, 1.)), ik = float3(.0065, .006, .0065) + env(float3(2. * n.xy, 1.), .42) * float3(.012, .0117, .0114); if (alive || press > .02) ik += pow(env(float3(2. * n.xy + g * .4, 1.), .04), 2.) * .10 * exp(-now * 1.3);       // 墨还湿着，迎光亮一下
                float fe = gd.temper.x, fz = (fb(p * .05) - .40) * 2. + (fb(float2(p.x * .05, p.y * .22)) - .5) * 1.1, ble = smoothstep(-15. * fe, 0., sd - 9. * fe * (.5 - fz)) * (1. - c0) * gone1; col = mix(col, col * float3(.26, .265, .28), ble * .62 * step(sd, 1.));
                col = mix(col, ik, c0 * (.982 - .05 * fb(p * .05) + .03 * smoothstep(4., 0., s)) * (1. - dry) * (1. - .93 * flake));
            }
        } else if (m == 13) {                                           // 青花：钴料在釉下，边上洇开，积料处发黑
            float s = sd - mix(hw * .8, 0., smoothstep(0., .9, now)) + (fb(p * .18) - .5) * 3., c0 = smoothstep(-2.8, 1.5, s) * vis, wash = fb(p * .035) * .75 + al * .10 - .12 * smoothstep(0., hw, sd) + .22;
            float3 pc = mix(hd.c2, hd.c1, clamp(wash * 1.25 + .18 * smoothstep(6., 1., s), 0., 1.)); pc = mix(pc, float3(.006, .008, .02), smoothstep(.60, .78, fb(p * .09 + 31.)) * .55);
            float3 r = float3(2. * wv.z * wv.xy, 2. * wv.z * wv.z - 1.); col = mix(col, pc * clamp(base / float3(max(lum(base), .05)) * .95, .35, 1.4) * 1.05 + env(normalize(r), .05) * gd.look.x * 1.2, c0 * .95);
        } else if (m == 4) {                                            // 石青、朱砂：磨成粉的矿石
            float s = sd - mix(hw * .7, 0., smoothstep(0., .8, now)) + (vn(p * .8) - .5) * 1.3, c0 = smoothstep(-.6, .6, s) * vis; float2 cl = floor(p / 1.6); float gr = h1(cl), thin = smoothstep(1.2, 2.6, al * .8 + (fb(p * .02) - .4) * 2.6);
            float3 pc = mix(hd.c1, hd.c2, clamp(fb(p * .03) * 1.5 - .35 + (gr - .5) * .55, 0., 1.)) * (.78 + .50 * gr), n = normalize(float3(-g * smoothstep(3.5, 0., sd) * .7 + (h2(cl) - .5) * .55, 1.)); pc *= .38 + .68 * max(dot(n, k), 0.) / k.z;
            float2 c3 = floor(p / 2.4); float3 rn = normalize(float3((h2(c3 + 5.) - .5) * 1.5, 1.)); pc += step(.86, h1(c3 + 31.)) * pow(max(dot(rn, hv), 0.), 90.) * mix(float3(1.), hd.c2 * 4., .4) * .9;
            pc *= 1. - .22 * smoothstep(3., .5, s); pc *= 1. - .45 * exp(-now * 1.1); col *= 1. - .30 * smoothstep(-3., 1.5, SD(p + lo * 2.)) * (1. - c0); col = mix(col, pc, c0 * (.97 - .45 * thin));
        } else if (m == 5) {                                            // 泥金、泥银：细箔调胶写的
            float s = sd - mix(hw * .7, 0., smoothstep(0., .8, now)) + (vn(p * .7) - .5) * 1.1, c0 = smoothstep(-.6, .6, s) * vis; float2 cl = floor(p / 1.4);
            float3 n = normalize(float3((h2(cl) - .5) * .24 + wv.xy * 1.4 + tb * al * .085 - g * smoothstep(3., 0., sd) * .25 + mid * .4, 1.)), c = metal(hd.c1, n, .42) * 1.12 * (.84 + .22 * h1(cl + 3.));
            col = mix(col, c, c0 * (.96 - .62 * smoothstep(1.1, 2.2, al + (fb(p * .016) - .35) * 2.)));
        } else if (m == 8) {                                            // 掐丝珐琅
            float w0 = 3.3, so = smoothstep(-2.5, 1., SD(p + lo * 1.6)) * (1. - cov); col *= 1. - .4 * so; float wi = 1. - smoothstep(w0 - .7, w0 + .3, abs(sd - w0 + .4)), q = clamp((sd - w0 + .4) / w0, -1., 1.);
            float3 n = normalize(float3(g * q + wv.xy * 1.2 + (float2(vn(p * .12), vn(p * .12 + 4.)) - .5) * .25, 1.)), gold = metal(AU, n, .18) * 1.2; float cc = smoothstep(w0 * 2., hw * .95 + w0, sd + (fb(p * .05) - .5) * 9.);
            float3 en = mix(hd.c1, hd.c2, cc * .85) * (.86 + .28 * fb(p * .06 + 3.) + .22 * (vn(p * .9) - .5)), n2 = normalize(float3(g * smoothstep(w0 * 2. + 5., w0 * 2., sd) * .5 + wv.xy, 1.)); en = en * (.55 + .5 * dot(n2, k) / k.z) + env(float3(2. * n2.xy, 1.), .06) * .05;
            float fill = smoothstep(.35, 1.1, now); en = mix(bg * .5, en, fill) + heat((1. - smoothstep(1., 2.4, now)) * fill) * .35;       // 先掐丝，再填釉，烧的时候发红
            col = mix(col, mix(en, gold, wi * smoothstep(0., .35, now)), cov);
        } else if (m == 10) {                                           // 平绣：一针挨一针
            float s = sd + st * .75, c0 = smoothstep(-.6, .6, s), u = clamp(sd / hw, 0., 1.), dome = 1. - u; col *= 1. - .55 * smoothstep(-6., 2., SD(p + lo * 4.5)) * (1. - c0);
            float ta = th + 1.2566; float2 t2 = float2(cos(ta), sin(ta)); float3 t3 = normalize(float3(t2, -dot(-g, t2) * dome * .9 + st * .05)); float sh = dot(t3, hv), sp = pow(max(1. - sh * sh, 0.), 41.), sp2 = pow(max(1. - pow(sh + .18, 2.), 0.), 12.);
            float3 n = normalize(float3(-g * dome * .8 + float2(-t2.y, t2.x) * st * .30, 1.)); float di = max(dot(n, k), 0.) / k.z; float3 sc = mix(hd.c1, hd.c2, clamp(u * .8 + st * .10 + (fb(p * .02) - .5) * .8, 0., 1.));
            float3 c = sc * (.20 + .62 * di) * (.86 + .17 * st) + sc * sp2 * .45 + mix(sc, float3(1.), .45) * sp * .42 * (.75 + .3 * st); c *= .55 + .45 * smoothstep(0., 3.5, s); c += exp(-pow((now - .7) * 3., 2.)) * sc * .9; col = mix(col, c, c0 * vis);
        } else if (m == 11) {                                           // 织金：一格一格织出来
            float P = 4.6; float2 c = floor(p / P), f = fract(p / P) - .5; float on = step(0., SD((c + .5) * P)), s2 = SD((c + float2(.5, 1.5)) * P), tie = step(fmod(abs(c.x + c.y * 2.), 5.), .5);
            float3 n = normalize(float3((h2(c) - .5).x * .10 + wv.x * 1.5, f.y * 1.25 + wv.y * 1.5 + (h1(c.yy) - .5) * .20, 1.)), cc = metal(AU, n, .30) * 1.18 * (.80 + .30 * h1(float2(floor(c.x / 7.), c.y))); cc *= smoothstep(.62, .30, abs(f.y));
            cc = mix(cc, base * 1.5 * (.6 + .8 * smoothstep(.5, .1, length(f))), tie * .85); col *= 1. - .25 * (1. - on) * step(0., s2) * vis;
            if (alive) {                                                // 梭子来回走，字从布里一行一行长出来
                float row = floor((p.y - org0.y) / P), rows = wide / P, at_ = (age - .15) / 3.6 * rows, dir = fmod(abs(row), 2.) < .5 ? (p.x - org0.x) / wide : 1. - (p.x - org0.x) / wide, wove = smoothstep(0., 1.2, at_ - row - dir * 2.);
                on *= wove; cc += AU * exp(-max(at_ - row, 0.) * .35) * .8 * wove;
            } else if (press > .02) cc += AU * press * .5 * (.5 + .5 * sin(c.y * 1.3 - time * 14.));
            col = mix(col, cc, on);
        } else if (m == 12) {                                           // 盘金：金线顺着笔画一圈圈盘进去
            float P = 6.4, f = fract(sd / P), so = smoothstep(-5., 2., SD(p + lo * 4.)) * (1. - cov); col *= 1. - .55 * so; float2 t2 = float2(-g.y, g.x); float al2 = dot(p, tg), tw = sin(al2 * .95 + (f - .5) * 4.6), cr = (f - .5) * 2.;
            float3 n = normalize(float3(g * cr * .95 + t2 * tw * .42 + wv.xy, 1.)), c = metal(hd.c1, n, .24) * 1.25 * (.72 + .34 * tw); c *= smoothstep(1.02, .62, abs(cr)) * .9 + .1;
            float rg = floor(sd / P), cs = smoothstep(.10, .04, abs(fract(al2 / 34. + rg * .5) - .5)); c = mix(c, hd.c2 * (.5 + .7 * (1. - cr * cr)), cs * .85); float ap = alive ? smoothstep(0., .12, now * .8 - (1. - clamp(sd / hw, 0., 1.)) * .9) : 1.; c += ap * exp(-now * 1.6) * hd.c1 * .5; col = mix(col, c, cov * ap);
        } else if (m == 24) {
            col = molten(p, col, bg, sd, hw, dn, g, lo, now, vis, cov);
        } else if (m == 19) {                                           // 铜字自己长锈；手指擦过的地方露出铜的本色，再慢慢长回来
            col *= 1. - .7 * smoothstep(-26., 4., SD(p + lo * 10.)) * (1. - cov) * vis; float wipe = 0.; for (int i = 0; i < 8; i++) { float2 q = (p - rub[i].xy) / (46. * max(unit, .7)); wipe = max(wipe, rub[i].z * exp(-dot(q, q))); } wipe = clamp(wipe * 1.3, 0., 1.);
            float3 n = normalize(float3(-dn * 1.05 + soft * .3 + pn * float2(.35, .5), 1.)); float e = room(float3(2. * n.z * n.xy, 2. * n.z * n.z - 1.), .06); float3 br = float3(.98, .60, .26), c = br * e * mix(float3(1.), br, .6 * smoothstep(.9, .1, e)) * 1.2;
            float u = clamp(sd / max(hw, 2.), 0., 1.), grow = alive ? clamp((age - .6) / 7., 0., 1.) : 1., nz = fb(p * .028) + .35 * (fb(p * .11) - .5) + .12 * (vn(p * .5) - .5), cr = (1. - u) * .42 - .10 * (1. - smoothstep(.2, 1.6, length(dn)));     // 从边上、凹处先长
            float t1 = -.24 + grow * .82, ru = smoothstep(t1 + .07, t1 - .04, 1. - (nz + cr)) * (1. - .96 * wipe), brown = smoothstep(t1 + .24, t1, 1. - (nz + cr)) * (1. - .95 * wipe); c *= mix(float3(1.), float3(.46, .33, .24), brown * .85);
            float d2 = .45 + .75 * max(dot(normalize(n + float3((float2(vn(p * .25), vn(p * .25 + 5.)) - .5) * .5 * ru, 0.)), k), 0.) / k.z, v2 = fb(p * .05 + 31.); float3 rc = mix(float3(.10, .30, .23), mix(float3(.24, .52, .42), float3(.12, .30, .44), smoothstep(.55, .72, v2)), smoothstep(.25, .65, v2 + .25 * (vn(p * .3) - .5)));
            c = mix(c, rc * d2, ru * .94); col = mix(col, c, cov);
        } else if (m == 20) {                                           // 墨遇水：洇出去，再干，留一道水印
            float t0 = max(now, 0.), w = 1. - exp(-max(t0 - .5, 0.) / 1.5), R = 27. * unit * w * mix(.35, 1., smoothstep(.1, .8, gd.temper.x)), ns = (fb(p * .030 / unit) - .45) * 2. + (fb(p * .085 / unit) - .5) * .55, e0 = -sd / max(R, .4) - ns * .62, in1 = smoothstep(1.06, .70, e0) * vis * smoothstep(-52. * unit, -44. * unit, sd);
            float dry = smoothstep(3., 6.5, t0), body = smoothstep(-1.5, 1.2, sd + (fb(p * .3) - .5) * 3.) * vis, dens = mix(.62, .17, smoothstep(0., 1., clamp(e0, 0., 1.))) * (.72 + .45 * fb(p * .018 + 3.)), ring = smoothstep(.22, .0, abs(e0 - .86)) * (.05 + .13 * dry);
            float a1 = mix(clamp((dens + ring) * in1, 0., .95), .975 - .05 * dry * fb(p * .03), body * (1. - .03 * w)); col = mix(col, mix(float3(.045, .05, .06), float3(.0032), smoothstep(.3, .9, a1)), a1);
            float wet = (1. - dry) * in1; col *= 1. - .10 * wet * (1. - body); col += wet * env(float3((float2(fb(p * .03), fb(p * .03 + 5.)) - .5) * .5, 1.), .05) * .035; cov = body;
        } else if (m == 21) {                                           // 贴金：一张张落下，压平，多余的吹走
            col = foil(p, col, bg, sd, lo, cov);
        } else if (m == 22) {                                           // 拓碑：湿纸蒙在字上，墨包一拍一拍
            float2 q = p - org0 - wide * .5; float hb = body * .54, eg = hb - max(abs(q.x), abs(q.y)) + (fb(p * .05) - .5) * 7. + (vn(p * .6) - .5) * 1.6, on = smoothstep(-.7, .7, eg) * vis; float2 qs = p + lo * 3.5 - org0 - wide * .5; float sh = smoothstep(-7., 3., hb - max(abs(qs.x), abs(qs.y))) * (1. - on);
            float ink = alive ? 0. : 1., P = 92. * max(unit, .6); if (alive) { float2 ce = floor(p / P); for (int l = 0; l < 3; l++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 cI = ce + float2(x, y), rr = h2(cI + float(l) * 31. + 7.); float a1 = age - .7 - float(l) * 1.5 - ord((cI + .5) * P) * 1.5 - rr.x * .5; if (a1 < 0.) continue; float d = length(p - (cI + .5) * P - (rr - .5) * P * .65) + (fb(p * .03 + rr * 20.) - .5) * P * .3; ink = 1. - (1. - ink) * (1. - .66 * smoothstep(P * .88, P * .24, d) * smoothstep(0., .12, a1)); } ink = mix(ink, 1., smoothstep(5.6, 7., age)); }
            if (press > .02) ink *= 1. - .35 * press * (.5 + .5 * sin(time * 9.));
            float ro = .5 * fb(p * .13 + 3.) + .5 * vn(p * .42), pit = smoothstep(.40, .26, ro) * .5, rec = smoothstep(-1.2, 1., sd + (vn(p * .5) - .5) * 1.6 + .4); ink *= .96 * (1. - .75 * pit) * mix(1., .05 + .10 * vn(p * .2), rec);
            float3 pap = float3(.80, .77, .70) * (.93 + .10 * fb(p * .05)) * (1. - .05 * (vn(p * float2(.9, .12)) - .5)) * (.90 + .10 * k.z), c = mix(pap, float3(.0045, .0043, .0045) * (1. + 1.6 * ro), ink * smoothstep(0., 7., eg)); c *= alive ? 1. - .22 * exp(-now * .7) : 1.;
            col *= 1. - .42 * sh * vis; col = mix(col, c, on); cov = rec * on; over = on;
        }
        if (gd.kind == -2 && !chalk) {                                  // 纯黑纯白没有纹理帮着托字：暗的颜料在黑上提亮，薄的金银朱绿在白上压深
            bool night = lum(bg) < .02; float3 c = col;
            if (night && (m == 1 || m == 4 || m == 8 || m == 13)) c = col * (1. + .11 / (lum(col) + .03));
            if (!night && (m == 0 || m == 1 || m == 5 || m == 7 || m == 11 || m == 21)) c = pow(max(col, 0.), float3(1.45)) * .72;
            col = mix(col, c, cov);
        }
        cvr = cov; return chalk ? pow(max(1. - col, 0.), float3(1.5)) * float3(.80, .79, .76) : col;
    }
};
