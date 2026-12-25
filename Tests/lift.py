# 拍照取字的 C 部分，在 Linux 上测：一张碑帖切成 15 个字，描成轮廓，写成的字体文件结构对得上
import ctypes, gzip, os, struct, subprocess, tempfile
here = os.path.dirname(os.path.abspath(__file__)); so = os.path.join(tempfile.mkdtemp(), 'lift.so')
subprocess.run(['cc', '-O2', '-shared', '-fPIC', '-Wall', '-Wno-parentheses', '-Wno-misleading-indentation', '-Wno-maybe-uninitialized', '-o', so, os.path.join(here, '../Sources/Lift.c'), '-lm'], check=True)
L = ctypes.CDLL(so); I = ctypes.c_int
class P(ctypes.Structure): _fields_ = [('x', ctypes.c_int16), ('y', ctypes.c_int16), ('on', ctypes.c_uint8)]
class G(ctypes.Structure): _fields_ = [('code', ctypes.c_uint32)] + [(k, ctypes.c_int32) for k in ('fp', 'np', 'fe', 'ne')]
d = gzip.open(os.path.join(here, 'Fonts/碑帖.pgm.gz')).read(); head, pix = d.split(b'\n', 1); w, h = map(int, head.split()[1:3])
gray = (ctypes.c_uint8 * (w * h)).from_buffer_copy(pix); ink = (ctypes.c_uint8 * (w * h))(); label = (ctypes.c_uint16 * (w * h))(); light = I(-1); found = I()
L.lift_ink(gray, w, h, ink, ctypes.byref(light)); assert light.value == 1, '黑底白字没认出来'
box = (ctypes.c_int32 * 1600)(); cell = (ctypes.c_int32 * 1600)(); n = L.lift_cells(ink, w, h, 0, label, box, cell, 400, ctypes.byref(found))
print('切出', n, '方向', found.value); assert n == 15 and found.value == 1
assert box[1] + box[3] < 278 and box[9] + box[11] < 738, '石花的碎点没去掉'
xs = [cell[i * 4] for i in range(n)]; assert xs[0] > xs[5] > xs[10], '竖排该从右往左'
L.lift_trace.argtypes = [ctypes.c_void_p] * 2 + [I, I, ctypes.c_void_p, I, ctypes.c_float, ctypes.c_void_p, I, ctypes.c_void_p, I, ctypes.c_void_p]
pts = (P * 60000)(); ends = (ctypes.c_uint16 * 3000)(); gs = []; a = b = 0
for k in range(n):
    c = I(); r = L.lift_trace(ink, label, w, h, ctypes.byref(cell, k * 16), k + 1, 240., ctypes.byref(pts, a * 6), 60000 - a, ctypes.byref(ends, b * 2), 3000 - b, ctypes.byref(c))
    assert r > 0 and 8 < c.value < 3000, (k, r, c.value); gs.append((0x4E00 + k, a, c.value, b, r)); a += c.value; b += r
assert all(-300 < pts[i].x < 1300 and -500 < pts[i].y < 1200 for i in range(a))
out = ctypes.POINTER(ctypes.c_uint8)(); m = L.lift_font('Test'.encode(), (G * n)(*[G(*g) for g in gs]), n, pts, ends, ctypes.byref(out)); f = bytes(out[:m])
tabs = {f[12 + i * 16:16 + i * 16]: struct.unpack('>III', f[16 + i * 16:28 + i * 16]) for i in range(struct.unpack('>H', f[4:6])[0])}
assert {b'cmap', b'glyf', b'head', b'hhea', b'hmtx', b'loca', b'maxp', b'name', b'post', b'OS/2'} <= set(tabs)
for t, (s, o, l) in tabs.items():
    if t != b'head':
        q = f[o:o + l] + b'\0' * (-l % 4); assert sum(struct.unpack('>%dI' % (len(q) // 4), q)) & 0xFFFFFFFF == s, t
assert struct.unpack('>H', f[tabs[b'maxp'][1] + 4:][:2])[0] >= n + 1
# 切开再并回去，墨一点不少
s0 = sum(1 for v in label if v); L.lift_split(label, w, h, 10, 1, cell[9 * 4] + cell[9 * 4 + 2] // 2); assert max(label) == 16; L.lift_merge(label, w * h, 10, 11); assert max(label) == 15 and sum(1 for v in label if v) == s0
print('点', a, '圈', b, '字体', m, '字节，都对')
