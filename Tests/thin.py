# 削细一个字的 C 部分，在 Linux 上测：六个字和量好的对得上；段数一样，算两次一样，地方不够会说，空的不出错
import ctypes as C, json, math, os, subprocess, tempfile
here = os.path.dirname(os.path.abspath(__file__)); so = os.path.join(tempfile.mkdtemp(), 'thin.so')
subprocess.run(['cc', '-O2', '-shared', '-fPIC', '-Wall', '-o', so, os.path.join(here, '../Sources/Thin.c'), '-lm'], check=True)
class S(C.Structure): _fields_ = [(k, C.c_float) for k in ('x0', 'y0', 'cx', 'cy', 'x1', 'y1')] + [('quad', C.c_int)]
L = C.CDLL(so); L.thin_glyph.argtypes = [C.c_void_p, C.c_void_p, C.c_int] + [C.c_float] * 3 + [C.c_void_p] * 3 + [C.c_int, C.c_void_p]
def run(o, cap=None):
    s = (S * max(1, len(o['segs'])))(*[S(*v[:6], v[6]) for v in o['segs']]); n = (C.c_int * max(1, len(o['counts'])))(*o['counts']); cap = cap or len(o['segs']) * 3 + 4000
    f, t, c, h = (S * cap)(), (S * cap)(), (C.c_int * cap)(), C.c_float()
    k = L.thin_glyph(s, n, len(o['counts']), o['a'], o['b'], o['rough'], f, t, c, cap, C.byref(h)); return k, f, t, c, h.value
def area(q, c):
    t = i = 0
    for n in c:
        for r in q[i:i + n]:
            p = [(r.x0, r.y0)] + ([(.25 * r.x0 + .5 * r.cx + .25 * r.x1, .25 * r.y0 + .5 * r.cy + .25 * r.y1)] if r.quad else []) + [(r.x1, r.y1)]
            t += sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:])) / 2
        i += n
    return t
for o in json.load(open(os.path.join(here, 'Fonts/削细-验算.json'))):
    k, f, t, c, h = run(o); w = o['want']; cs = [n for n in c if n > 0]; assert k > 0 and sum(cs) == k, (o['ch'], k)
    assert len(cs) == w['contours'] and abs(h - w['half']) < .4, (o['ch'], len(cs), h)
    for q, a in ((f, w['full_area']), (t, w['thin_area'])): assert abs(area(q, cs) - a) < abs(a) * .02 + 60, (o['ch'], area(q, cs), a)
    xs = [v[0] for v in o['segs']] + [v[4] for v in o['segs']]; ys = [v[1] for v in o['segs']] + [v[5] for v in o['segs']]
    for q in (f, t):
        for r in q[:k]: assert all(map(math.isfinite, (r.x0, r.y0, r.cx, r.cy, r.x1, r.y1))) and min(xs) - 8 < r.x1 < max(xs) + 8 and min(ys) - 8 < r.y1 < max(ys) + 8, (o['ch'], r.x1, r.y1)
    assert all(a.quad == b.quad for a, b in zip(f[:k], t[:k])), '两份的段对不上'
    again = run(o); assert again[0] == k and bytes(again[2])[:k * 28] == bytes(t)[:k * 28], '两回算的不一样'
    assert run(o, 5)[0] == -1, '地方不够没说'; print(o['font'], o['ch'], k, round(h, 1), round(area(t, cs) / area(f, cs), 2))
assert run(dict(segs=[], counts=[], a=2.4, b=.1, rough=0))[0] == 0
print('都对')
