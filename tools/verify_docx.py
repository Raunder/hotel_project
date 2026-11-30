"""Проверка собранного документа: оформление, структура, содержимое."""

import sys
from pathlib import Path

from docx import Document
from docx.oxml.ns import qn
from docx.shared import Cm, Pt

path = Path(__file__).resolve().parent.parent / 'analysis.docx'
doc = Document(str(path))

print(f'file: {path.name}, {path.stat().st_size} bytes')
print(f'paragraphs: {len(doc.paragraphs)}, tables: {len(doc.tables)}')
print(f'sections: {len(doc.sections)}')

section = doc.sections[0]
print('page WxH (cm): '
      f'{section.page_width.cm:.1f} x {section.page_height.cm:.1f}')
print('margins (L,R,T,B cm): '
      f'{section.left_margin.cm:.2f}, {section.right_margin.cm:.2f}, '
      f'{section.top_margin.cm:.2f}, {section.bottom_margin.cm:.2f}')

normal = doc.styles['Normal']
pf = normal.paragraph_format
print('Normal: font='
      f"{normal.font.name}, size={normal.font.size.pt if normal.font.size else None}, "
      f'line_spacing={pf.line_spacing}, '
      f'first_line_indent={pf.first_line_indent.cm if pf.first_line_indent else None}, '
      f'align={pf.alignment}')

for name in ('Heading 1', 'Heading 2'):
    style = doc.styles[name]
    print(f'{name}: font={style.font.name}, '
          f'size={style.font.size.pt if style.font.size else None}, '
          f'bold={style.font.bold}, align={style.paragraph_format.alignment}')

h1 = [p for p in doc.paragraphs if p.style.name == 'Heading 1']
h2 = [p for p in doc.paragraphs if p.style.name == 'Heading 2']
print(f'\nHeading 1 ({len(h1)}):')
for paragraph in h1:
    print('  -', paragraph.text)
print(f'Heading 2 ({len(h2)}):')
for paragraph in h2:
    print('  -', paragraph.text)

# Поля в колонтитуле и оглавлении
footer_xml = doc.sections[0].footer._element.xml
print('\nfooter has PAGE field:', 'PAGE' in footer_xml)
settings_xml = doc.settings.element.xml
print('settings updateFields:', 'updateFields' in settings_xml)

toc_entries = [
    p for p in doc.paragraphs
    if '\t' in p.text and p.style.name == 'Normal' and p.text.split('\t')[-1].isdigit()
]
print(f'static TOC entries: {len(toc_entries)}')
if toc_entries:
    print('  first:', toc_entries[0].text.replace('\t', ' -> '))
    print('  last :', toc_entries[-1].text.replace('\t', ' -> '))

# Нумерация: количество определений, созданных генератором
numbering = doc.part.numbering_part.element
print('abstractNum definitions:', len(numbering.findall(qn('w:abstractNum'))))
print('num definitions:', len(numbering.findall(qn('w:num'))))

# Текстовые проверки на исправленные дефекты
full_text = '\n'.join(p.text for p in doc.paragraphs)
checks = {
    '19 сущностей (не должно быть)': 'тринадцать' not in full_text.lower(),
    'версия Django 5.x (не должно быть)': 'версии 5.x' not in full_text,
    'CORS как защита от CSRF (не должно быть)':
        'защищает от атак межсайтовой подделки' not in full_text,
    'PostgreSQL 18 упомянут': '18.6' in full_text,
    'триггер prevent_overbooking упомянут': 'prevent_overbooking' in full_text,
    '21 тест упомянут': '21' in full_text,
    'BOLA упомянут': 'Broken Object Level' in full_text,
}
print('\nsemantic checks:')
for name, ok in checks.items():
    print(f'  [{"OK" if ok else "FAIL"}] {name}')

# Все ли источники процитированы в тексте
import re
cited = set(int(m) for m in re.findall(r'\[(\d{1,2})\]', full_text))
print('cited source numbers:', sorted(cited))

# Длина текста
chars = len(full_text)
print(f'text length: {chars} chars')

# Строки листингов не должны вылезать за поля: Courier 9 pt ≈ 1.9 мм/знак,
# доступная ширина 15.25 см ≈ 80 знаков.
long_code = []
for paragraph in doc.paragraphs:
    if not paragraph.text.strip():
        continue
    run = paragraph.runs[0] if paragraph.runs else None
    if run is not None and run.font.name == 'Courier New':
        if len(paragraph.text) > 78:
            long_code.append((len(paragraph.text), paragraph.text))
print(f'code lines longer than 78 chars: {len(long_code)}')
for length, text in long_code[:5]:
    print(f'  {length}: {text[:70]}...')

if len(sys.argv) > 1 and sys.argv[1] == '--dump':
    out = path.with_suffix('.dump.txt')
    with out.open('w', encoding='utf-8') as fh:
        for paragraph in doc.paragraphs:
            fh.write(f'<{paragraph.style.name}> {paragraph.text}\n')
    print('dump written:', out)
