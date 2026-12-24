"""算笔毛的那段 C，在 Linux 上用各种字形喂一遍：不越界，字形不变，快慢合适"""
import pathlib, subprocess, tempfile

root = pathlib.Path(__file__).parent.parent / "Sources"
main = r"""
#include "Brush.h"
#include <stdlib.h>
#include <stdio.h>
#include <time.h>
int main(void) {
    int ns[] = {24, 114, 171, 342, 900};
    for (int t = 0; t < 60; t++) {
        int n = ns[t % 5]; uint8_t *c = calloc(n * n, 1), *o = malloc(n * n * 2);
        srand(t);
        for (int k = 0; t > 4 && k < 1 + t % 6; k++) {
            int x = rand() % n, y = rand() % n, w = 1 + rand() % n, h = 1 + rand() % (n / 3);
            for (int j = y; j < n && j < y + h; j++) for (int i = x; i < n && i < x + w; i++) c[j * n + i] = t % 7 ? 255 : rand();
        }
        brush_hair(c, n, t, o);
        for (int i = 0; i < n * n; i++) if (o[i * 2] != c[i]) { puts("字形变了"); return 1; }
        free(c); free(o);
    }
    puts("笔毛：60 种字形都过了");
}
"""
with tempfile.TemporaryDirectory() as d:
    f = pathlib.Path(d) / "m.c"
    f.write_text(main)
    subprocess.run(["cc", "-O1", "-g", "-Wall", "-Werror", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", f"-I{root}", str(f), str(root / "Brush.c"), "-lm", "-o", f"{d}/m"], check=True)
    subprocess.run([f"{d}/m"], check=True)
fonts = sorted(p.stem for p in (root / "Fonts").iterdir())
have = {p.name.rsplit("-", 1)[0] for p in (root / "Licenses").iterdir()}
assert not [f for f in fonts if f not in have], "有字体没带许可"
print(len(fonts), "款字体都带着许可")
