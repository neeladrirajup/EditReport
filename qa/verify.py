import csv,openpyxl,pypdfium2 as pdf,os
read=lambda f:list(csv.reader(open(f,encoding='utf-8-sig')))
a=read('all.csv')
print('csv',len(a),len(a[0]),read('share.csv')==a, [r[9] for r in read('filtered.csv')])
x=list(openpyxl.load_workbook('all.xlsx').active.values)
print('xlsx',len(x),len(x[0]),[[v or '' for v in row] for row in x]==a)
for f in ['all.pdf','long.pdf']:
 if os.path.exists(f):
  d=pdf.PdfDocument(f)
  print(f,len(d),sum(1 for page in d if page.render(scale=0.25).width>0))
  if f=='all.pdf':d[0].render(scale=.55).to_pil().save('preview.png')
