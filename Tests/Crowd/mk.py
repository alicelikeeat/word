# 几本「挤」书：字按常用程度散开，一章三千多字，好把字模表挤满
import random, zipfile, sys
chars=[]
for a in range(0xB0,0xD8):
    for b in range(0xA1,0xFF):
        try: chars.append(bytes([a,b]).decode('gb2312'))
        except UnicodeDecodeError: pass
def book(n, name):
    r=random.Random(n); c=chars[:]; r.shuffle(c)
    w=[1/(i+8)**0.8 for i in range(len(c))]
    chaps=[]
    for k in range(3):
        ps=[]
        for _ in range(34):
            s=''
            for _ in range(r.randint(3,5)):
                L=r.randint(12,24); t=''.join(r.choices(c,w,k=L)); m=L//2; s+=t[:m]+'，'+t[m:]+'。'
            ps.append(s)
        chaps.append(('第%s章'%'一二三'[k],ps))
    p=f'/home/claude/w21/Tests/Crowd/{name}.epub'
    z=zipfile.ZipFile(p,'w')
    def put(f,t,raw=False):
        i=zipfile.ZipInfo(f,(2026,12,30,0,0,0)); z.writestr(i,t,zipfile.ZIP_STORED if raw else zipfile.ZIP_DEFLATED)
    put('mimetype','application/epub+zip',True)
    put('META-INF/container.xml','<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="b.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
    T='挤书'+'甲乙丙丁'[n-1]
    put('b.opf',f'<?xml version="1.0" encoding="utf-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="i"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="i">w-{n}</dc:identifier><dc:title>{T}</dc:title><dc:language>zh</dc:language></metadata><manifest><item id="n" href="n.xhtml" properties="nav" media-type="application/xhtml+xml"/>'+''.join(f'<item id="c{k}" href="c{k}.xhtml" media-type="application/xhtml+xml"/>' for k in range(3))+'</manifest><spine>'+''.join(f'<itemref idref="c{k}"/>' for k in range(3))+'</spine></package>')
    X='<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>x</title></head><body>'
    put('n.xhtml',X+'<nav epub:type="toc"><ol>'+''.join(f'<li><a href="c{k}.xhtml">{t}</a></li>' for k,(t,_) in enumerate(chaps))+'</ol></nav></body></html>')
    for k,(t,ps) in enumerate(chaps): put(f'c{k}.xhtml',X+f'<h1>{t}</h1>'+''.join(f'<p>{p}</p>' for p in ps)+'</body></html>')
    z.close()
    ds=[len(set(''.join(ps))) for _,ps in chaps]
    open(f'/home/claude/w21/Tests/Crowd/{name}.原文','w').write('\n'.join(p for _,ps in chaps for p in ps))
    print(name,[sum(map(len,ps)) for _,ps in chaps],ds)
for n in range(1,5): book(n,f'ab-挤{n}')
