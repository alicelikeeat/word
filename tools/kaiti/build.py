# 印刷楷体是这样拼出来的：先从 Debian/Ubuntu 的 fonts-arphic-gkai00mp、fonts-arphic-ukai 两个包里取出 gkai00mp.ttf、ukai.ttc，放在一起再运行
from fontTools.ttLib import TTFont,TTCollection
from fontTools import subset
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.recordingPen import DecomposingRecordingPen
A=TTFont('gkai00mp.ttf'); B=TTCollection('ukai.ttc').fonts[0]
ca,cb=A.getBestCmap(),B.getBestCmap()
han=lambda x:0x3400<=x<=0x9fff or 0xf900<=x<=0xfaff or 0x20000<=x<=0x3ffff
# 汉字先用简中楷的（大陆字形），它没有的繁体和生僻字用同一家的 UKai；标点符号都用简中楷的，英文不要（App 另配）
need=[x for x in cb if x not in ca and han(x)]
keep=[x for x in ca if han(x) or 0x3000<=x<=0x303f or 0xff01<=x<=0xffee or 0x2010<=x<=0x2027 or x in (0x20,0xb7,0xd7) or 0x3105<=x<=0x3129 or 0x2460<=x<=0x249b or 0x2500<=x<=0x25ff]
gs={'a':A.getGlyphSet(),'b':B.getGlyphSet()}
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.transformPen import TransformPen
# 原来的点号坐得偏中间、偏高，照大陆横排的规矩挪到左下角（千分之几个字）。竖排里 App 自己把它们搬到右上
nudge={'，':(-50,-160),'。':(-176,-180),'、':(-150,-163),'；':(-78,-10),'：':(-90,0),'？':(0,-80),'！':(-82,-80)}
upm=1024; order=['.notdef']; gl={}; mt={}; cm={}
def put(src,x,gn):
    n='uni%04X'%x if x<0x10000 else 'u%05X'%x
    p=TTGlyphPen(None); r=DecomposingRecordingPen(gs[src]); gs[src][gn].draw(r); dx,dy=nudge.get(chr(x),(0,0)); r.replay(TransformPen(p,(1,0,0,1,round(dx*1.024),round(dy*1.024)))); g=p.glyph(); gl[n]=g; order.append(n); mt[n]=gs[src][gn].width; cm[x]=n
p=TTGlyphPen(None); gl['.notdef']=p.glyph(); mt['.notdef']=1024
for x in sorted(keep): put('a',x,ca[x])
for x in sorted(need): put('b',x,cb[x])
if 0x20 not in cm: gl['space']=TTGlyphPen(None).glyph(); order.append('space'); mt['space']=512; cm[0x20]='space'
fb=FontBuilder(upm,isTTF=True); fb.setupGlyphOrder(order); fb.setupCharacterMap(cm); fb.setupGlyf(gl)
g=fb.font['glyf']; fb.setupHorizontalMetrics({n:(mt[n],getattr(g[n],'xMin',0) or 0) for n in order})
print(A['hhea'].ascent,A['hhea'].descent,A['hhea'].lineGap,B['hhea'].ascent,B['hhea'].descent)
fb.setupHorizontalHeader(ascent=880,descent=-144)
cr='Copyright (C) 1999 Arphic Technology Co., Ltd. All Rights Reserved. Modified 2005-2008 by Arne Goetje (AR PL UKai). Modified 2026-12-31 for Word: hanzi and punctuation of AR PL KaitiM GB, all other hanzi of AR PL UKai CN; commas, stops, colons, question and exclamation marks moved to the lower left; Latin and hinting removed.'
fb.setupNameTable({'copyright':cr,'familyName':{'en':'Word Print Kai','zh-Hans':'印刷楷体'},'styleName':'Regular','uniqueFontIdentifier':'WordPrintKai-Regular 1.000','fullName':{'en':'Word Print Kai','zh-Hans':'印刷楷体'},'psName':'WordPrintKai-Regular','version':'Version 1.000','licenseDescription':'Arphic Public License'})
fb.setupOS2(sTypoAscender=880,sTypoDescender=-144,usWinAscent=1000,usWinDescent=300,achVendID='WORD',fsType=0); fb.setupPost(keepGlyphNames=False); fb.save('WordPrintKai-Regular.ttf')
import os; print(len(order),len(keep),len(need),os.path.getsize('WordPrintKai-Regular.ttf'))
