"""Private stdio bridge. Passwords and document bytes never go into argv."""
import io, os, sys, zipfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'Vendor'))
from msoffcrypto.format.ooxml import OOXMLFile

def check(raw, ext):
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names = set(z.namelist())
        main = {'xlsx':'xl/workbook.xml','docx':'word/document.xml'}[ext]
        if main not in names or '[Content_Types].xml' not in names or any(n.lower().endswith('vbaproject.bin') for n in names):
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

def main():
    op, ext = sys.argv[1:]
    pw = sys.stdin.buffer.readline(100).rstrip(b'\n').decode('utf-8')
    data = sys.stdin.buffer.read()
    if op == 'seal':
        check(data, ext)
        out = io.BytesIO()
        OOXMLFile(io.BytesIO(data)).encrypt(pw, out)
        result = out.getvalue()
        if decrypt(result, pw, ext) != data:
            raise ValueError()
    elif op in ('open', 'wps'):
        result = decrypt(data, pw, ext, compatible=(op == 'wps'))
    else:
        raise ValueError()
    sys.stdout.buffer.write(result)

if __name__ == '__main__':
    try:
        main()
    except Exception:
        sys.exit(2)
