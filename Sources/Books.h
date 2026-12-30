// 四种后添的书的样子：简册、经折装、册页、羊皮抄本。结构和尺寸都照实物量过，见「书的样子」那份说明。
// 只管两件事：屏幕上这一点落在纸的哪里（纸是弯的、折的、掀着的），和纸上除了底子以外画些什么。
// 坐标用点。Bend.swift 里有一份一样的弯法，改一处要两处一起改。
//
// 每一卷多带两格：r[5] 怎么弯：哪一种（0 平的 1 卷 2 横着卷 3 折 4 上下折 5 掀）、三个数；r[6] 几枚（几折、几叶）、一叶多高、字号几倍、上面不带绳
// 卷：开头那边卷不卷、末尾那边卷不卷、弯的半径；折：屏幕正中（横排是折痕停的地方）是第几折、立起来多少、一折多宽；掀：掀了几分、从第几开掀起

constant float EYE = 1500., SEAM = 420.;

static float2 rim(float v, bool across, float wide) { return across ? float2(62., 778.) : float2(0., wide); }
static float shrink(float t, float r) { return EYE / (EYE + 1.5 * r * (1. - cos(t))); }

struct Spot { float2 p; float dim, there; int leaf; };                  // 纸上哪里、压暗几分、画不画、册页是第几个半开

// 册页：掀着的半开。d 离折缝多远，f 掀了几分
static float flipBack(float v, float f) { float a = M_PI_F * f; return EYE * v / (EYE * cos(a) + v * sin(a)); }
static float flipWide(float d, float f) { return EYE / (EYE - d * sin(M_PI_F * f)); }

// 屏幕上这一点在纸的哪里
static Spot under(float2 s, constant float4 *r, float wide) {
    constant float4 &b = r[5]; int k = int(b.x + .5); Spot o; o.p = s; o.dim = 0.; o.there = 1.; o.leaf = 0;
    if (k == 1 || k == 2) {
        bool across = k == 2; float R = b.w, v = across ? s.y : s.x, w = across ? s.x : s.y, mid = across ? 201. : SEAM; float2 e = rim(v, across, wide);
        bool low = v - e.x < e.y - v, on = (low == across ? b.y : b.z) > .5; float d = low ? v - e.x : e.y - v;
        if (across && d < 0.) { o.there = 0.; return o; }
        if (!on || d >= R || R < .5) return o;
        float t = asin(clamp((R - d) / R, 0., 1.)); if (t > 1.45) { o.there = 0.; return o; }
        float c = R - R * t, w1 = mid + (w - mid) / shrink(t, R), v1 = low ? e.x + c : e.y - c; o.p = across ? float2(w1, v1) : float2(v1, w1); o.dim = .42 * t; return o;
    }
    if (k == 3 || k == 4) {
        bool across = k == 4; float t = b.z, S = b.w, sn = sin(t), cs = cos(t), c = across ? 88. + S * .5 : wide * .5; float2 p = s;
        if (across) p.y = c + (s.y - c) / cs; else p.x = c + (s.x - c) / cs;
        float u = across ? b.y + (p.y - 88.) / S : b.y + (c - p.x) / S, n = floor(u), q = u - n; bool odd = abs(fmod(n, 2.)) > .5;
        float z = EYE / (EYE + S * sn * (odd ? 1. - q : q));
        if (across) p.x = 201. + (s.x - 201.) / z; else p.y = 437. + (s.y - 437.) / z;
        o.p = p; o.dim = (odd ? .95 : .25) * (t > .022 ? sn : 0.); return o;
    }
    if (k == 5) {
        float f = b.y, v = s.y - SEAM, x = s.x - 201.; int i = int(b.z + .5) * 2;
        if (f > .001 && f < .999) {
            if ((f < .5) == (v > 0.) && abs(f - .5) > .002) {
                float d = flipBack(v, f), z = flipWide(d, f), x1 = x / z;
                if (d >= 0. && d <= (f < .5 ? 454. : SEAM) && abs(x1) <= wide * .5) { o.leaf = f < .5 ? i + 1 : i + 2; o.p = float2(201. + x1, f < .5 ? SEAM + d : SEAM - d); o.dim = .7 * min(f, 1. - f); return o; }
            }
            if (v > 0.) { o.leaf = i + 3; o.dim = max(0., .45 - .5 * f); } else { o.leaf = i; o.dim = max(0., (f - .5) * .5); }
        } else o.leaf = (f > .5 ? i + 2 : i) + (v > 0. ? 1 : 0);
    }
    return o;
}

// 纸上这一点到屏幕哪里。x、y 是屏幕上的点；z 是压暗几分，w 是看不看得见。leaf 只有册页用得着
static float4 above(float2 p, int leaf, constant float4 *r, float wide) {
    constant float4 &b = r[5]; int k = int(b.x + .5);
    if (k == 1 || k == 2) {
        bool across = k == 2; float R = b.w, v = across ? p.y : p.x, w = across ? p.x : p.y, mid = across ? 201. : SEAM; float2 e = rim(v, across, wide);
        bool low = v - e.x < e.y - v, on = (low == across ? b.y : b.z) > .5; float c = low ? v - e.x : e.y - v;
        if (!on || R < .5) return float4(p, 0., across && c < 0. ? 0. : 1.);
        if (c >= R) return float4(p, 0., 1.);
        float t = (R - c) / R, seen = t > 1.45 ? 0. : 1.; t = min(t, 1.45); float s = R * (1. - sin(t)), v1 = low ? e.x + s : e.y - s, w1 = mid + (w - mid) * shrink(t, R);
        return float4(across ? float2(w1, v1) : float2(v1, w1), .42 * t, seen);
    }
    if (k == 3 || k == 4) {
        bool across = k == 4; float t = b.z, S = b.w, sn = sin(t), cs = cos(t), c = across ? 88. + S * .5 : wide * .5, u = across ? b.y + (p.y - 88.) / S : b.y + (c - p.x) / S, n = floor(u), q = u - n; bool odd = abs(fmod(n, 2.)) > .5;
        float z = EYE / (EYE + S * sn * (odd ? 1. - q : q)), dim = (odd ? .95 : .25) * (t > .022 ? sn : 0.);
        return across ? float4(201. + (p.x - 201.) * z, c + (p.y - c) * cs, dim, 1.) : float4(c + (p.x - c) * cs, 437. + (p.y - 437.) * z, dim, 1.);
    }
    if (k == 5) {
        float f = b.y; int i = int(b.z + .5) * 2;
        if (f <= .001 || f >= .999) return float4(p, 0., leaf / 2 == (f > .5 ? i / 2 + 1 : i / 2) ? 1. : 0.);
        if (leaf == i) return float4(p, max(0., (f - .5) * .5), 1.);
        if (leaf == i + 3) return float4(p, max(0., .45 - .5 * f), 1.);
        if ((leaf == i + 1 && f < .498) || (leaf == i + 2 && f > .502)) { float d = abs(p.y - SEAM), z = flipWide(d, f); return float4(201. + (p.x - 201.) * z, SEAM + d * cos(M_PI_F * f) * z, .7 * min(f, 1. - f), 1.); }
        return float4(p, 0., 0.);
    }
    return float4(p, 0., 1.);
}

static float box(float2 p, float4 r, float rad);
static float bnd(float d, float s) { return saturate(d * s + .5); }     // 里面一侧为正，边上化开一个像素
static float rn(float i, float k) { return hash2(float2(fmod(i, 4093.) * 1.37 + 5., k * 7.13 + 3.)); }
static float3 over(float3 v, float3 c, float a) { return mix(v, c / 255., a); }
static float ramp(float x, float a, float b) { return saturate((x - a) / (b - a)); }

// 纸的哪里：取图的位置（点）、取哪一枚木条、露不露桌面。在取底子的颜色之前问一次
struct Bed { float2 at, strip; float in, id, across, along; };            // strip 是整张图上的几分；id 第几枚、几折、几叶；across、along 是在这一枚里横的几分、竖的多少点
static Bed bed(float2 p, int leaf, constant float4 *r, bool pure, float s, constant float4 *u) {
    int look = int(r[3].w + .5) - 1; bool lying = r[1].z == 1.; float P = r[3].y, first = r[3].x, N = r[6].x, tall = r[6].y; Bed o; o.at = p; o.strip = float2(-1.); o.in = 1.; o.id = 0.; o.across = 0.; o.along = 0.;
    if (look == 4) {                                                    // 简册。p.x 竖排是离卷首多远，横排是离左边多远
        float w = P - 2.4, g = lying ? (p.y - first) / P : (p.x - 13.) / P, i = floor(g), f = (g - i) * P, yy = (rn(i, 70.) - .5) * 7., t = lying ? p.x : p.y;
        // 横排是把一枚往左放倒：缝在上面，木纹朝右
        float x = lying ? 1. - (f - 2.4) / w : 1. - f / w, a = (rn(i, 1.) - .5) * 3., b = (rn(i, 40.) - .5) * 3.4, top = (lying ? 10. : 62.) + yy + mix(a, -a, x), bot = (lying ? 392. : 778.) + yy + mix(-b, b, x);
        o.id = i; o.across = x; o.along = t - top; o.in = bnd(min(x, 1. - x) * w, s) * bnd(t - top, s) * bnd(bot - t, s) * (i > -.5 && i < N ? 1. : 0.);
        float k = floor(rn(i, 3.) * 8.), v = (t - top) / 716.; if (rn(i, 9.) > .5) x = 1. - x; if (rn(i, 13.) > .5) v = 1. - v;
        o.strip = float2((k + mix(.012, .988, saturate(x))) / 8., v * .985 + .005); o.at = float2(x * w + rn(i, 7.) * 500., t + rn(i, 8.) * 600.);
    } else if (look == 5) {
        float g = lying ? (p.y - 88.) / tall : p.x / tall, i = floor(g), f = (g - i) * tall; o.id = i; o.across = g - i;
        o.in = (i > -.5 && i < N ? 1. : 0.) * (lying ? 1. : bnd(p.y, s) * bnd(874. - p.y, s));
        float2 q = lying ? float2(p.x, f) : float2(tall - f, p.y); if (rn(i, 2.) > .5) q.x = (lying ? 402. : tall) - q.x; o.at = q + float2(rn(i, 4.) * 330., rn(i, 5.) * 400.);
    } else if (look == 6) {
        bool low = leaf % 2 == 1; float y0 = low ? 429. : 62., y1 = low ? 778. : 411., d = min(min(p.x - 20., 382. - p.x), min(p.y - y0, y1 - p.y));
        o.id = float(leaf); o.along = d; o.across = bnd(d, s); o.at = p + (o.across > .5 ? float2(rn(o.id, 1.) * 300., rn(o.id, 2.) * 400.) : float2(rn(o.id, 3.) * 300. + 170., rn(o.id, 4.) * 400. + 90.));
    } else if (look == 7) {
        float i = floor((p.y - 4.) / tall), y = p.y - 4. - i * tall, h = tall - 7., x0 = -r[2].w, x1 = 402. + r[2].w; o.id = i; o.along = y;
        float a = 0., b = h, c = x1 - 1.;
        if (!pure) {                                                    // 皮的边不齐：上下十二段、右边十六段，一段一段连成的折线
            float g = clamp((p.x - x0) / (x1 - x0), 0., 1.) * 12., j = floor(g), f = g - j, v = clamp(y / h, 0., 1.) * 16., m = floor(v), n = v - m;
            a = 1.5 + 1.6 * mix(rn(i * 13. + j, 6.), rn(i * 13. + j + 1., 6.), f); c = x1 - 1. - 1.3 * mix(rn(i * 7. + m, 5.), rn(i * 7. + m + 1., 5.), n);
            b = h - 2.5 - mix(rn(i * 5. + j, 4.) * 2.6 + sin(j * .5 + fmod(i, 12.)) * 1.8, rn(i * 5. + j + 1., 4.) * 2.6 + sin((j + 1.) * .5 + fmod(i, 12.)) * 1.8, f);
        } else { a = 0.; c = 1e4; }
        o.in = bnd(y - a, s) * bnd(b - y, s) * bnd(c - p.x, s) * (i > -.5 && i < N ? 1. : 0.); o.at = p - float2(0., i * tall) + float2(rn(i, 8.) * 300., rn(i, 9.) * 500.);
        if (abs(fmod(i, 2.)) > .5) o.at.x = 402. - o.at.x + 700.;
    }
    return o;
}

// 物件外面是什么颜色
static float3 table(int look) { return (look == 4 ? float3(13., 12., 11.) : look == 7 ? float3(76., 74., 72.) : float3(20., 16., 13.)) / 255.; }

// 底子上面、字下面的那些：木头的边、折痕的明暗、画心的镶边、皮上的压线。art 是册页头一开的画
static float3 dressed(float3 v, float2 p, Bed o, constant float4 *r, constant float4 *ends, bool pure, float dim, float s, float4 art, constant float4 *u) {
    int look = int(r[3].w + .5) - 1; bool lying = r[1].z == 1.; float P = r[3].y, first = r[3].x, tall = r[6].y; constant float4 &w = r[4]; float3 line = hue(w.z), edge = hue(w.w); float bare = 1. - saturate(dim / .609);
    if (look == 4) {
        float sw = P - 2.4, x = o.across, i = o.id, t = rn(i, 21.) - .5, len = lying ? 382. : 716.;
        if (pure) { float d = min(min(x, 1. - x) * sw, min(o.along, len - o.along)) - .4; return mix(v, line, line1(d, .4, s) * .5 * bare * o.in); }
        v = t > 0. ? over(v, float3(255., 240., 215.), t * .22) : over(v, float3(70., 34., 10.), -t * .24);
        v = over(v, float3(255., 238., 212.), .55 * (1. - ramp(x, 0., .05))); v = over(v, float3(60., 28., 8.), .42 * ramp(x, .9, 1.));
        v = over(v, float3(255., 238., 212.), .5 * (1. - ramp(o.along, -3., 5.))); v = over(v, float3(50., 22., 6.), .34 * bnd(o.along - len + 3., s));
        // 篇名那一枚，头上涂一块墨
        float at = lying ? (ends->x - first) / P : (ends->x - 13.) / P, at2 = lying ? (ends->z - first) / P : -1e3;
        if (abs(i - floor(at + .5)) < .5 || abs(i - floor(at2 + .5)) < .5) { float h = o.along - 5., n = vnoise(p * .9) * .5; v = mix(v, v * float3(.10, .08, .07), bnd(min(h, 9. - h) + n, s * .6) * bnd(min(x - .275, .725 - x) * sw + n, s * .6) * .94); }
        return v;
    }
    if (look == 5) {
        bool odd = abs(fmod(o.id, 2.)) > .5; float f = lying ? o.across : 1. - o.across; if (odd) f = 1. - f;       // 一头是谷，落着影子；一头是峰，纸磨亮了
        if (pure) { float d = min(o.across, 1. - o.across) * tall; v = mix(v, line, line1(d, .35, s) * .3); }
        else {
            v = over(v, float3(92., 56., 24.), f < .012 ? mix(.36, .17, f / .012) : .17 * (1. - ramp(f, .012, .08)));
            v = f > .985 ? over(v, float3(255., 249., 235.), mix(.34, .8, ramp(f, .985, 1.))) : over(v, float3(255., 246., 228.), .34 * ramp(f, .93, .985));
        }
        // 两道边框，一折折连着；手画的，粗细有点变化
        float a = lying ? abs(p.x - 30.) < abs(p.x - 372.) ? p.x - 30. : p.x - 372. : abs(p.y - 128.) < abs(p.y - 744.) ? p.y - 128. : p.y - 744., along = lying ? p.y : p.x, n = vnoise(float2(along * .11, a > 0. ? 3. : 9.));
        return mix(v, edge, line1(a + n * .12, .75 * (1. + .2 * n), s) * w.y * (pure ? 1. : saturate(.86 + .2 * n)));
    }
    if (look == 6) {
        bool low = fmod(o.id, 2.) > .5; float d = o.along, seam = abs(p.y - SEAM);
        if (pure) { v = mix(v, line, line1(d - .4, .4, s) * .45); return mix(v, line, line1(seam, .35, s) * .3); }
        if (d < 0.) v *= 1. - .16 * bnd(1.6 + d, s);
        if (d < 0.) v = over(v, float3(70., 40., 18.), .38 * exp(-d * d / 5.8) * .6);
        else { if (o.id > .5 && o.id < 1.5) v = mix(v, art.rgb, art.a); v = over(v, float3(158., 118., 78.), .30 * bnd(2.2 - d, s)); v = over(v, float3(110., 76., 44.), .35 * line1(d - .25, .25, s)); }
        v = over(v, float3(84., 48., 20.), seam < 1.92 ? mix(.42, .18, seam / 1.92) : .18 * (1. - ramp(seam, 1.92, 16.)));
        float side = min(p.x + r[2].w, 402. + r[2].w - p.x); return over(v, float3(181., 88., 58.), bnd(1.6 - side, s) * .96);
    }
    float x0 = -r[2].w, wide = 402. - 2. * x0, i = o.id, y = o.along, x = p.x, m = abs(fmod(i, 4.)); bool hair = m > .5 && m < 2.5;
    if (!pure) {
        if (hair) {                                                     // 毛面黄一点，聚在一边有些毛孔，凑近了才看得出来
            v = over(v, float3(206., 168., 104.), .16); float2 g = p * float2(.62, .27), c = floor(g), q = (g - c - .5) / float2(.62, .27) + (float2(rn(c.x, c.y + i), rn(c.y, c.x + 5.)) - .5) * float2(.8, 1.8);
            float dense = exp(-pow((x - 402. * (.2 + .3 * fmod(i, 3.))) / 74., 2.)); if (rn(c.x + 17. * i, c.y) < .035 * dense) v = over(v, float3(120., 84., 44.), .11 * bnd(min(.3 - abs(q.x), .7 - abs(q.y)), s));
        }
        float t = (x - x0) / wide; v = over(v, float3(74., 52., 28.), t < .03 ? mix(.55, .2, saturate(t / .03)) : .2 * (1. - ramp(t, .03, .11))); v = over(v, float3(74., 52., 28.), .2 * ramp(t, .95, 1.));
    }
    // 先压线再写：每行一道，左右各一道竖的，右边一行一个针孔
    float foot = tall - 7. - 118., j = floor((y - 74.) / P + .5), at = 74. + j * P; bool on = y > 60. && at < foot + 1.;
    if (on && x > 44. && x < 377.) v = mix(v, line, line1(y - at, .25, s) * w.x * 1.35);
    if (y > 74. / 3. && y < tall - 7. - 50.) v = mix(v, edge, max(line1(x - 47., .25, s), line1(x - 373., .25, s)) * w.y * 1.35);
    if (!pure && on) v = over(v, float3(70., 48., 26.), .55 * bnd(.75 - length(float2(x - 396. - rn(j, 3.) * .8, y - at)), s));
    return v;
}

// 盖在选中的底色上面的：两道绳
static float3 corded(float3 v, float2 p, constant float4 *r, bool pure, float dim, float s, texture2d<float> rope, constant float4 *u) {
    int look = int(r[3].w + .5) - 1; if (look != 4) return v;
    bool lying = r[1].z == 1.; float P = r[3].y, t = lying ? p.y - r[3].x : p.x - 13., g = t / P; if (g < -.05 || g > r[6].x + .05) return v;
    float bare = 1. - saturate(dim / .609), one = 5.2; constexpr sampler sm(filter::linear, mip_filter::linear, address::repeat);
    for (int j = 0; j < 2; j++) {
        float at = lying ? (j ? 372. : 30.) : (j ? 538. : 302.), q = (lying ? p.x : p.y) - at - sin(fmod(g, 1256.637) * .55 + float(j) + 1.) * (lying ? 1.6 : 2.2); if (abs(q) > 9.) continue;
        float n = (floor(g + .5) - g) * P - 1.2;                        // 离最近一道缝多远：在那里绞一下
        if (pure) {
            float a = max(line1(q - 1.5, .55, s), line1(q + 1.5, .55, s)) * (abs(n) > 3. ? 1. : 0.);
            if (abs(n) <= 3.) a = max(line1(q - n * .5, .55, s), line1(q + n * .5, .55, s));
            v = mix(v, v.x > .5 ? float3(138., 106., 75.) / 255. : float3(151., 120., 90.) / 255., a * bare); continue;
        }
        float lod = max(0., -log2(u[0].z * u[0].w / 3.)); float2 k = float2((lying ? 1. : -1.) * t / 348.192, clamp((q + 8.) / 16., .02, .98));
        float4 c = rope.sample(sm, float2(fract(k.x), k.y * .5), level(lod)); v = v * (1. - c.a) + c.rgb;
        if (abs(n) < 7.5) { c = rope.sample(sm, float2((8. + n * (lying ? 1. : -1.)) / 348., .5 + k.y * .5), level(lod)); v = v * (1. - c.a) + c.rgb; }
    }
    return v;
}

// 花笺：白衬纸上贴一张张小纸，每张印一幅淡画，两幅轮着用。v 小纸的颜色，mat 衬纸的颜色；r[6].w：1 手卷，2 横排，3 别的样子（纸铺满，只印画）
static float3 letter(float3 v, float3 mat, float2 p, float2 lp, Bed o, int leaf, constant float4 *r, float s, texture2d<float> prints, constant float4 *u) {
    int mode = int(r[6].w + .5), look = int(r[3].w + .5) - 1; float i = 0., in = 1.; float2 q = lp, size = float2(360., 716.), at = float2(0.); float w = 0.; bool on = true;
    if (mode == 1) { float d = -lp.x - 14.; i = floor(d / 378.); q = float2(360. - (d - i * 378.), lp.y - 62.); }
    else if (mode == 2) { float d = lp.y - 40.; i = floor(d / 796.); q = float2(lp.x + 388., d - i * 796.); size = float2(374., 780.); }
    bool star = abs(fmod(i, 2.)) < .5;
    if (mode < 3) {
        w = mode == 1 ? (star ? 223. : 200.) : (star ? .66 : .50) * size.x; float h = w * (star ? 1067. / 760. : 1012. / 620.);
        at = mode == 1 ? float2(star ? 36. : 43., size.y - 26. - h) : float2(star ? 46. : 139., (star ? .24 : .30) * size.y);
        on = i > -.5 && i < r[6].x; in = on ? saturate(.5 - box(q, float4(0., 0., size.x, size.y), .6) * s) : 0.;
        // 衬纸，和小纸的影子。离得远的那一张也要算，所以两边都看
        float3 m = min(mat * float3(1.053, 1.068, 1.197), float3(1.)); float2 z = q - float2(0., .5), one = mode == 1 ? float2(378., 0.) : float2(0., -796.); float4 whole = float4(0., 0., size.x, size.y); float sh = 1e3, n = r[6].x;
        for (int j = -1; j < 2; j++) if (i + float(j) > -.5 && i + float(j) < n) sh = min(sh, box(z + one * float(j), whole, .6));
        v = mix(m * (1. - .27 * (1. - smoothstep(-1.2, 2.6, sh))), v, in);
    } else {
        if (look == 5) { bool lying = r[1].z == 1.; float n = o.id; if (abs(fmod(n, 2.)) > .5) return v; i = floor(n * .5); float S = r[6].y; size = lying ? float2(402., S) : float2(S, 616.); q = lying ? float2(p.x, o.across * S) : float2((1. - o.across) * S, p.y - 128.); }
        else if (look == 6) { if (leaf % 2 == 0 || leaf == 1 || o.across < .5) return v; i = float(leaf / 2); size = float2(362., 349.); q = p - float2(20., 429.); }
        else if (look == 7) { i = o.id; size = float2(402., r[6].y - 125.); q = float2(p.x, o.along); }
        else if (r[1].z == 1.) { size = float2(402., 700.); q = float2(p.x + 402., p.y - 70.); }
        else { float d = -p.x; i = floor(d / 402.); size = float2(402., 700.); q = float2(402. - (d - i * 402.), p.y - 80.); }
        star = abs(fmod(i, 2.)) < .5; float a = star ? 1067. / 760. : 1012. / 620.; w = min(.60 * size.x, size.y * .92 / a); at = float2((size.x - w) * .5, (size.y - w * a) * .72);
    }
    float2 t = (q - at) / w; float a = star ? 1067. / 760. : 1012. / 620.; if (in <= 0. || t.x < 0. || t.x > 1. || t.y < 0. || t.y > a) return v;
    constexpr sampler sm(filter::linear, mip_filter::linear, address::clamp_to_edge); float px = star ? 760. : 620.;
    float4 c = prints.sample(sm, float2((star ? 0. : 780.) + t.x * px, t.y * px) / float2(1400., 1080.), level(max(0., -log2(s * w / px)))); return v * (1. - c.a * in) + c.rgb * in;
}
