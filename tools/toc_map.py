"""Определение страниц заголовков по PDF и запись карты в JSON.

Использование:
    python tools/toc_map.py main_doc.pdf toc.json
"""

import json
import re
import sys
from pathlib import Path

from pypdf import PdfReader


def normalize(text: str) -> str:
    text = text.replace('\u00ad', '')
    text = re.sub(r'\s+', ' ', text)
    return text.strip()


def main():
    pdf_path, out_path = sys.argv[1], sys.argv[2]
    reader = PdfReader(pdf_path)

    pages = []
    for page in reader.pages:
        pages.append(normalize(page.extract_text() or ''))

    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import content  # noqa: F401
    from docx_kit import Doc  # noqa: F401

    # Заголовки берём из той же сборки, что и документ.
    from build_docx import collect_headings

    headings = collect_headings()

    mapping = {}
    for level, text in headings:
        needle = normalize(text)
        found = [index + 1 for index, page in enumerate(pages) if needle in page]
        if not found:
            print(f'NOT FOUND: {text}', file=sys.stderr)
            mapping[text] = 0
            continue
        # Заголовок встречается в оглавлении и в тексте; берём последнее
        # вхождение — это страница самого раздела.
        mapping[text] = found[-1]

    Path(out_path).write_text(
        json.dumps(mapping, ensure_ascii=False, indent=2), encoding='utf-8'
    )
    print(f'mapped {len(mapping)} headings -> {out_path}')
    for text, page in mapping.items():
        print(f'  {page:>3}  {text}')


if __name__ == '__main__':
    main()
