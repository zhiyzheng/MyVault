import sys, pathlib
sys.path.insert(0,sys.argv[2])
import docx, openpyxl
d=pathlib.Path(sys.argv[1])
for i in range(3):
    text='MyVault 仅供测试 '+str(i)
    a=docx.Document();a.add_paragraph(text);a.save(d/('v%d.docx'%i))
    b=openpyxl.Workbook();b.active['A1']=text;b.save(d/('v%d.xlsx'%i))
