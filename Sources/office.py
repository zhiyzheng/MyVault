"""Private stdio bridge. Passwords and document bytes never go into argv."""
import io, os, sys, zipfile
sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import csvbook
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'Vendor'))
from msoffcrypto.format.ooxml import OOXMLFile

def check(raw, ext):
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names = set(z.namelist())
        main = {'xlsx':'xl/workbook.xml','docx':'word/document.xml','xlsm':'xl/workbook.xml','pptx':'ppt/presentation.xml'}[ext]
        if main not in names or '[Content_Types].xml' not in names or (ext!='xlsm' and any(n.lower().endswith('vbaproject.bin') for n in names)):
            raise ValueError()
        if len(names) != len(z.infolist()) or sum(i.file_size for i in z.infolist()) > 256*1024**2 or z.testzip():
            raise ValueError()

def decrypt(raw, pw, ext, compatible=False):
    f = OOXMLFile(io.BytesIO(raw))
    if f.type == 'standard' and compatible:
        # ECMA Standard provides password verification, but no Agile payload MAC.
        if f.info['header']['keySize'] not in (128, 192, 256):
            raise ValueError()
    elif f.type != 'agile' or not 1 <= f.info['spinValue'] <= 2000000:
        raise ValueError()
    f.load_key(password=pw, verify_password=True)
    buf = io.BytesIO()
    f.decrypt(buf, verify_integrity=True)
    result = buf.getvalue()
    check(result, ext)
    return result

def macros(raw):
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        if b'macroEnabled.main+xml' not in z.read('[Content_Types].xml'):
            raise ValueError()
        return {n:z.read(n) for n in z.namelist() if 'vba' in n.lower()}

def legacy(data,ext):
    import olefile
    if not olefile.isOleFile(io.BytesIO(data)):
        raise ValueError()
    with olefile.OleFileIO(io.BytesIO(data)) as f:
        streams={'doc':['WordDocument'],'xls':['Workbook','Book'],'ppt':['PowerPoint Document']}
        if not any(f.exists(n) and f.get_size(n)>0 for n in streams[ext]):
            raise ValueError()
    return b'OK'

def main():
    op, ext = sys.argv[1:]
    pw = sys.stdin.buffer.readline(100).rstrip(b'\n').decode('utf-8')
    data = sys.stdin.buffer.read()
    if op=='legacy':
        sys.stdout.buffer.write(legacy(data,ext))
        return
    original=None
    if op=='sync':
        size=int.from_bytes(data[:8],'big')
        if not 0<size<len(data)-8: raise ValueError()
        original,data=data[8:8+size],data[8+size:]
        op='wps'
    iscsv=ext=='csv'
    if iscsv:
        ext='xlsx'
        if op=='seal': data=csvbook.make(data)
    if op == 'seal':
        check(data, ext)
        if ext=='xlsm': macros(data)
        out = io.BytesIO()
        OOXMLFile(io.BytesIO(data)).encrypt(pw, out)
        result = out.getvalue()
        if decrypt(result, pw, ext) != data:
            raise ValueError()
    elif op in ('open', 'wps'):
        result = decrypt(data, pw, ext, compatible=(op == 'wps'))
    else:
        raise ValueError()
    if original is not None:
        if iscsv: result=csvbook.restore(result,original)
        if ext=='xlsm' and macros(original)!=macros(result): raise ValueError()
    sys.stdout.buffer.write(result)

if __name__ == '__main__':
    try:
        main()
    except Exception:
        sys.exit(2)
