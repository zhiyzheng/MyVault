import io, sys, zipfile
from pathlib import Path
sys.path.insert(0,'Sources')
import csvbook

def change(raw,part,before,after):
    buf=io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(raw)) as source,zipfile.ZipFile(buf,'w') as out:
        out.comment=source.comment
        for n in source.namelist():
            b=source.read(n)
            if n==part:
                assert before in b
                b=b.replace(before,after,1)
            out.writestr(n,b)
    return buf.getvalue()

def reject(fn):
    try: fn()
    except (ValueError,UnicodeError): return
    raise AssertionError("accepted bad edit")

d=Path(sys.argv[1])
for enc in ['utf-8','utf-8-sig','utf-16','gb18030']:
    for delim in [',',';','\t']:
        s=('编号|文字|标记|长数字|日期|换行|尾列\r\n00019|"前""后"|=1+1|12345678901234567890|2026/12/01|"x\r\ny"|\r\n'+'00123|样本|ABC|034|01/02|"a\nb"|完成').replace('|',delim)
        b=s.encode(enc)
        x=csvbook.make(b)
        sheet='xl/worksheets/sheet1.xml'
        assert csvbook.restore(x,b)==b
        assert b'<f>' not in zipfile.ZipFile(io.BytesIO(x)).read(sheet)
        edit=change(x,sheet,b'ABC',b'New'+delim.encode()+b'Text')
        assert csvbook.restore(edit,b)==s.replace('ABC','"New'+delim+'Text"').encode(enc)
print('PASS CSV UTF-8, BOM, UTF-16, GB18030 x comma, semicolon, TAB. Quotes, embedded CRLF, formula-as-text, empty cells, no final newline.')
for src in (b'x',b'a,b,',b'\r\n',b'1,2\n\n',b'\xef\xbb\xbf123,0\n'):
    assert csvbook.restore(csvbook.make(src),src)==src
for src in (b'a,b\n"open',b'number\n_x0041_',b'\x00abc',b'x'*32768):
    reject(lambda:csvbook.make(src))
for before,after in [(b'ABC',b'=A1'),(b'ABC',b''),(b'<is>',b'<f>1+1</f><is>'),(b'r="A1"',b'r="X1"')]:
    reject(lambda:csvbook.restore(change(x,sheet,before,after),b))
reject(lambda:csvbook.restore(change(x,'xl/workbook.xml',b'name="CSV"',b'name="Other"'),b))
print('PASS rejects unsupported formulas, deletions, sheet rename, cell relocation, malformed CSV.')
raw=b'Code,Data,Text\r\n000001,12345678901234567890,hello\r\n'
(d/'data.csv').write_bytes(raw)
(d/'edited.xlsx').write_bytes(change(csvbook.make(raw),sheet,b'hello',b'Changed'))
(d/'bad.xlsx').write_bytes(change(csvbook.make(raw),sheet,b'<is>',b'<f>1+1</f><is>'))
x=Path('Tests/Fixtures/v0.xlsx').read_bytes()
for i in [0,1]:
    x=Path('Tests/Fixtures/v%d.xlsx'%i).read_bytes()
    x=change(x,'[Content_Types].xml',b'openxmlformats-officedocument.spreadsheetml.sheet.main+xml',b'ms-excel.sheet.macroEnabled.main+xml')
    (d/('v%d.xlsm'%i)).write_bytes(x)
ppt=Path('Tests/Office/demo.pptx').read_bytes()
(d/'edit.pptx').write_bytes(change(ppt,'ppt/slides/slide1.xml',b'MyVault 07 Slide',b'MyVault updated'))

# Synthetic inert payloads only. No VBA instructions are generated or run.
for i in [0,1]:
    file=d/('check%d.xlsm'%i)
    file.write_bytes((d/'v0.xlsm').read_bytes())
    with zipfile.ZipFile(file,'a') as z:
        z.writestr('xl/vbaProject.bin',b'inert-test-'+bytes([i]))
