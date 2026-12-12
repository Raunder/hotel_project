r"""Сборка analysis.docx по ГОСТ.

Двухпроходная схема: оглавление содержит реальные номера страниц,
поэтому сначала документ собирается с нулевыми номерами, конвертируется
в PDF, затем номера переносятся в оглавление и документ собирается заново.

Запуск (из корня проекта):
    .\.docx-tools\Scripts\python.exe .\tools\build_docx.py            # нулевые номера
    .\.docx-tools\Scripts\python.exe .\tools\build_docx.py toc.json   # номера из карты
"""

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import content  # noqa: E402
from docx_kit import Doc  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
# Куда сохранять: по умолчанию analysis.docx; DOCX_OUT позволяет собрать
# копию рядом, пока основной файл открыт в Word.
OUT = Path(os.environ['DOCX_OUT']) if os.environ.get('DOCX_OUT') else ROOT / 'analysis.docx'


def collect_headings() -> list:
    """Первый проход: только список заголовков (без оглавления)."""
    probe = Doc()
    content.build(probe, [])
    return probe.headings


def main():
    headings = collect_headings()

    pages = {}
    if len(sys.argv) > 1:
        pages = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))

    entries = [(level, text, pages.get(text, 0)) for level, text in headings]

    doc = Doc()
    content.build(doc, entries)
    doc.save(OUT)

    missing = [text for _, text, page in entries if page == 0]
    print(f'saved: {OUT}')
    print(f'headings: {len(entries)}, without page number: {len(missing)}')
    for text in missing[:5]:
        print('  ?', text)


if __name__ == '__main__':
    main()
