r"""Сборка пояснительной записки в формате ГОСТ.

Запуск:  .\.docx-tools\Scripts\python.exe .\tools\build_docx.py
Результат: analysis.docx (перезаписывается; резервная копия создаётся заранее).
"""

from pathlib import Path

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.section import WD_ORIENT, WD_SECTION
from docx.enum.text import (
    WD_ALIGN_PARAGRAPH,
    WD_BREAK,
    WD_TAB_ALIGNMENT,
    WD_TAB_LEADER,
)
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

OUT = Path(__file__).resolve().parent.parent / 'analysis.docx'

FONT = 'Times New Roman'
FONT_SIZE = Pt(14)
CODE_FONT = 'Courier New'
CODE_SIZE = Pt(9)
TABLE_SIZE = Pt(12)


# --------------------------------------------------------------------------
# Низкоуровневые помощники
# --------------------------------------------------------------------------

def set_run_font(run, name=FONT, size=FONT_SIZE, bold=False, italic=False):
    run.font.name = name
    run.font.size = size
    run.font.bold = bold
    run.font.italic = italic
    rpr = run._element.get_or_add_rPr()
    rfonts = rpr.find(qn('w:rFonts'))
    if rfonts is None:
        rfonts = OxmlElement('w:rFonts')
        rpr.append(rfonts)
    for attr in ('w:ascii', 'w:hAnsi', 'w:cs', 'w:eastAsia'):
        rfonts.set(qn(attr), name)
    return run


def style_font(style, name=FONT, size=FONT_SIZE, bold=False, color=RGBColor(0, 0, 0)):
    style.font.name = name
    style.font.size = size
    style.font.bold = bold
    style.font.color.rgb = color
    rpr = style.element.get_or_add_rPr()
    rfonts = rpr.find(qn('w:rFonts'))
    if rfonts is None:
        rfonts = OxmlElement('w:rFonts')
        rpr.append(rfonts)
    for attr in ('w:ascii', 'w:hAnsi', 'w:cs', 'w:eastAsia'):
        rfonts.set(qn(attr), name)


def _next_numbering_ids(numbering_el):
    abs_ids = [
        int(el.get(qn('w:abstractNumId')))
        for el in numbering_el.findall(qn('w:abstractNum'))
    ]
    num_ids = [
        int(el.get(qn('w:numId')))
        for el in numbering_el.findall(qn('w:num'))
    ]
    return (max(abs_ids) + 1 if abs_ids else 1, max(num_ids) + 1 if num_ids else 1)


def _add_numbering_definition(doc, num_format, level_text):
    """Создаёт отдельное определение нумерации, чтобы каждый список начинался с 1."""
    numbering = doc.part.numbering_part.element
    abstract_id, num_id = _next_numbering_ids(numbering)

    abstract = OxmlElement('w:abstractNum')
    abstract.set(qn('w:abstractNumId'), str(abstract_id))
    multi = OxmlElement('w:multiLevelType')
    multi.set(qn('w:val'), 'singleLevel')
    abstract.append(multi)

    lvl = OxmlElement('w:lvl')
    lvl.set(qn('w:ilvl'), '0')
    for tag, value in (
        ('w:start', '1'),
        ('w:numFmt', num_format),
        ('w:lvlText', level_text),
        ('w:lvlJc', 'left'),
    ):
        el = OxmlElement(tag)
        el.set(qn('w:val'), value)
        lvl.append(el)
    abstract.append(lvl)

    first_num = numbering.find(qn('w:num'))
    if first_num is not None:
        first_num.addprevious(abstract)
    else:
        numbering.append(abstract)

    num = OxmlElement('w:num')
    num.set(qn('w:numId'), str(num_id))
    ref = OxmlElement('w:abstractNumId')
    ref.set(qn('w:val'), str(abstract_id))
    num.append(ref)
    numbering.append(num)
    return num_id


def _apply_numbering(paragraph, num_id):
    ppr = paragraph._p.get_or_add_pPr()
    num_pr = OxmlElement('w:numPr')
    ilvl = OxmlElement('w:ilvl')
    ilvl.set(qn('w:val'), '0')
    num_pr.append(ilvl)
    num_id_el = OxmlElement('w:numId')
    num_id_el.set(qn('w:val'), str(num_id))
    num_pr.append(num_id_el)
    ppr.append(num_pr)


# --------------------------------------------------------------------------
# Блочные элементы документа
# --------------------------------------------------------------------------

class Doc:
    def __init__(self):
        self.document = Document()
        self._setup_page()
        self._setup_styles()
        self._add_page_numbers()
        self._enable_field_update()
        self._table_index = 0
        self._figure_index = 0
        self.headings = []

    # --- оформление -------------------------------------------------------
    def _setup_page(self):
        section = self.document.sections[0]
        section.page_width = Cm(21)
        section.page_height = Cm(29.7)
        section.top_margin = Cm(2)
        section.bottom_margin = Cm(2)
        section.left_margin = Cm(3)
        section.right_margin = Cm(1.5)
        section.header_distance = Cm(1.25)
        section.footer_distance = Cm(1.25)

    def _setup_styles(self):
        styles = self.document.styles

        normal = styles['Normal']
        style_font(normal, size=FONT_SIZE)
        pf = normal.paragraph_format
        pf.line_spacing = 1.5
        pf.space_before = Pt(0)
        pf.space_after = Pt(0)
        pf.first_line_indent = Cm(1.25)
        pf.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY

        h1 = styles['Heading 1']
        style_font(h1, size=FONT_SIZE, bold=True)
        h1.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.CENTER
        h1.paragraph_format.first_line_indent = Cm(0)
        h1.paragraph_format.space_before = Pt(0)
        h1.paragraph_format.space_after = Pt(18)
        h1.paragraph_format.line_spacing = 1.5
        h1.paragraph_format.keep_with_next = True

        h2 = styles['Heading 2']
        style_font(h2, size=FONT_SIZE, bold=True)
        h2.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.LEFT
        h2.paragraph_format.first_line_indent = Cm(1.25)
        h2.paragraph_format.space_before = Pt(18)
        h2.paragraph_format.space_after = Pt(12)
        h2.paragraph_format.line_spacing = 1.5
        h2.paragraph_format.keep_with_next = True

        h3 = styles['Heading 3']
        style_font(h3, size=FONT_SIZE, bold=True)
        h3.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.LEFT
        h3.paragraph_format.first_line_indent = Cm(1.25)
        h3.paragraph_format.space_before = Pt(12)
        h3.paragraph_format.space_after = Pt(6)
        h3.paragraph_format.line_spacing = 1.5
        h3.paragraph_format.keep_with_next = True

    def _add_page_numbers(self):
        """Номер страницы в нижнем колонтитуле по центру."""
        section = self.document.sections[0]
        footer = section.footer
        paragraph = footer.paragraphs[0]
        paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
        paragraph.paragraph_format.first_line_indent = Cm(0)

        run = paragraph.add_run()
        set_run_font(run, size=Pt(12))

        begin = OxmlElement('w:fldChar')
        begin.set(qn('w:fldCharType'), 'begin')
        instr = OxmlElement('w:instrText')
        instr.set(qn('xml:space'), 'preserve')
        instr.text = ' PAGE '
        separate = OxmlElement('w:fldChar')
        separate.set(qn('w:fldCharType'), 'separate')
        text = OxmlElement('w:t')
        text.text = '1'
        end = OxmlElement('w:fldChar')
        end.set(qn('w:fldCharType'), 'end')

        for element in (begin, instr, separate, text, end):
            run._element.append(element)

    def _enable_field_update(self):
        """Word пересчитает оглавление и номера страниц при открытии."""
        settings = self.document.settings.element
        update = OxmlElement('w:updateFields')
        update.set(qn('w:val'), 'true')
        settings.append(update)

    # --- содержимое -------------------------------------------------------
    def h1(self, text, page_break=True):
        paragraph = self.document.add_paragraph(style='Heading 1')
        if page_break:
            paragraph.paragraph_format.page_break_before = True
        run = paragraph.add_run(text.upper())
        set_run_font(run, bold=True)
        if text.strip().lower() != 'содержание':
            self.headings.append((1, text.upper()))
        return paragraph

    def h2(self, text):
        paragraph = self.document.add_paragraph(style='Heading 2')
        run = paragraph.add_run(text)
        set_run_font(run, bold=True)
        self.headings.append((2, text))
        return paragraph

    def h3(self, text):
        paragraph = self.document.add_paragraph(style='Heading 3')
        run = paragraph.add_run(text)
        set_run_font(run, bold=True)
        return paragraph

    def p(self, text, bold=False, italic=False):
        paragraph = self.document.add_paragraph(style='Normal')
        run = paragraph.add_run(text)
        set_run_font(run, bold=bold, italic=italic)
        return paragraph

    def lead(self, lead_text, text):
        """Абзац, начинающийся с выделенного полужирным зачина."""
        paragraph = self.document.add_paragraph(style='Normal')
        run = paragraph.add_run(lead_text)
        set_run_font(run, bold=True)
        run2 = paragraph.add_run(' ' + text)
        set_run_font(run2)
        return paragraph

    def center(self, text, bold=False, size=FONT_SIZE):
        paragraph = self.document.add_paragraph()
        paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
        paragraph.paragraph_format.first_line_indent = Cm(0)
        run = paragraph.add_run(text)
        set_run_font(run, size=size, bold=bold)
        return paragraph

    def num_list(self, items, justify=True):
        num_id = _add_numbering_definition(self.document, 'decimal', '%1.')
        for item in items:
            paragraph = self.document.add_paragraph(style='Normal')
            _apply_numbering(paragraph, num_id)
            pf = paragraph.paragraph_format
            # Номер начинается на уровне абзацного отступа, текст — правее,
            # чтобы двухзначные номера не прилипали к первой строке.
            pf.left_indent = Cm(2.5)
            pf.first_line_indent = Cm(-1.25)
            # Длинные URL не разрываются, поэтому выравнивание по ширине
            # в библиографии даёт неоправданно большие пробелы между словами.
            pf.alignment = (
                WD_ALIGN_PARAGRAPH.JUSTIFY if justify else WD_ALIGN_PARAGRAPH.LEFT
            )
            run = paragraph.add_run(item)
            set_run_font(run)

    def bullets(self, items):
        num_id = _add_numbering_definition(self.document, 'bullet', '\u2013')
        for item in items:
            paragraph = self.document.add_paragraph(style='Normal')
            _apply_numbering(paragraph, num_id)
            pf = paragraph.paragraph_format
            pf.left_indent = Cm(1.9)
            pf.first_line_indent = Cm(-0.65)
            pf.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
            run = paragraph.add_run(item)
            set_run_font(run)

    def code(self, text):
        lines = text.strip('\n').split('\n')
        for index, line in enumerate(lines):
            paragraph = self.document.add_paragraph()
            pf = paragraph.paragraph_format
            pf.first_line_indent = Cm(0)
            pf.left_indent = Cm(1.25)
            pf.line_spacing = 1.0
            pf.space_before = Pt(0)
            # Листинг не должен слипаться с последующим абзацем текста.
            pf.space_after = Pt(10) if index == len(lines) - 1 else Pt(0)
            pf.alignment = WD_ALIGN_PARAGRAPH.LEFT
            run = paragraph.add_run(line if line else ' ')
            set_run_font(run, name=CODE_FONT, size=CODE_SIZE)

    def picture(self, path, caption, width_cm=16.0):
        """Вставляет рисунок по центру с подписью под ним (по ГОСТ)."""
        paragraph = self.document.add_paragraph()
        paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
        paragraph.paragraph_format.first_line_indent = Cm(0)
        paragraph.paragraph_format.space_before = Pt(6)
        paragraph.paragraph_format.space_after = Pt(4)
        paragraph.add_run().add_picture(str(path), width=Cm(width_cm))

        caption_paragraph = self.document.add_paragraph()
        caption_paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
        caption_paragraph.paragraph_format.first_line_indent = Cm(0)
        caption_paragraph.paragraph_format.space_after = Pt(12)
        run = caption_paragraph.add_run(caption)
        set_run_font(run, size=Pt(12))

    def caption(self, text):
        paragraph = self.document.add_paragraph()
        pf = paragraph.paragraph_format
        pf.first_line_indent = Cm(0)
        pf.space_before = Pt(12)
        pf.space_after = Pt(6)
        pf.line_spacing = 1.0
        pf.alignment = WD_ALIGN_PARAGRAPH.LEFT
        pf.keep_with_next = True
        run = paragraph.add_run(text)
        set_run_font(run, size=TABLE_SIZE)

    def table(self, headers, rows, widths=None):
        table = self.document.add_table(rows=1, cols=len(headers))
        table.style = 'Table Grid'
        table.alignment = WD_TABLE_ALIGNMENT.CENTER
        # Фиксированная раскладка: иначе просмотрщик пересчитывает ширины
        # по содержимому и колонки с длинным текстом «съедают» остальные.
        table.autofit = False
        layout = OxmlElement('w:tblLayout')
        layout.set(qn('w:type'), 'fixed')
        table._tbl.tblPr.append(layout)

        if widths:
            for index, width in enumerate(widths):
                table.columns[index].width = Cm(width)

        header_cells = table.rows[0].cells
        for index, header in enumerate(headers):
            cell = header_cells[index]
            cell.text = ''
            paragraph = cell.paragraphs[0]
            paragraph.paragraph_format.first_line_indent = Cm(0)
            paragraph.paragraph_format.line_spacing = 1.0
            paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
            run = paragraph.add_run(header)
            set_run_font(run, size=TABLE_SIZE, bold=True)

        for row in rows:
            cells = table.add_row().cells
            for index, value in enumerate(row):
                cell = cells[index]
                cell.text = ''
                paragraph = cell.paragraphs[0]
                paragraph.paragraph_format.first_line_indent = Cm(0)
                paragraph.paragraph_format.line_spacing = 1.0
                paragraph.alignment = WD_ALIGN_PARAGRAPH.LEFT
                run = paragraph.add_run(str(value))
                set_run_font(run, size=TABLE_SIZE)

        if widths:
            for row in table.rows:
                for index, width in enumerate(widths):
                    row.cells[index].width = Cm(width)

        spacer = self.document.add_paragraph()
        spacer.paragraph_format.first_line_indent = Cm(0)
        spacer.paragraph_format.space_after = Pt(6)
        spacer.paragraph_format.line_spacing = 1.0
        return table

    def landscape(self):
        """Начинает альбомную страницу для широких диаграмм."""
        section = self.document.add_section(WD_SECTION.NEW_PAGE)
        section.orientation = WD_ORIENT.LANDSCAPE
        section.page_width = Cm(29.7)
        section.page_height = Cm(21)
        section.left_margin = Cm(2)
        section.right_margin = Cm(1.5)
        section.top_margin = Cm(2)
        section.bottom_margin = Cm(2)
        section.footer.is_linked_to_previous = True
        return section

    def portrait(self):
        """Возвращает книжную ориентацию."""
        section = self.document.add_section(WD_SECTION.NEW_PAGE)
        section.orientation = WD_ORIENT.PORTRAIT
        section.page_width = Cm(21)
        section.page_height = Cm(29.7)
        section.left_margin = Cm(3)
        section.right_margin = Cm(1.5)
        section.top_margin = Cm(2)
        section.bottom_margin = Cm(2)
        section.footer.is_linked_to_previous = True
        return section

    def page_break(self):
        paragraph = self.document.add_paragraph()
        paragraph.paragraph_format.first_line_indent = Cm(0)
        paragraph.add_run().add_break(WD_BREAK.PAGE)

    def toc_static(self, entries):
        """Оглавление с отточием и номерами страниц.

        Поле TOC не используется намеренно: сторонние просмотрщики
        (LibreOffice, конвертеры в PDF) не пересчитывают поля и показывают
        пустую строку вместо оглавления.
        """
        for level, text, page in entries:
            paragraph = self.document.add_paragraph()
            pf = paragraph.paragraph_format
            pf.first_line_indent = Cm(0)
            pf.left_indent = Cm(0 if level == 1 else 0.75)
            pf.line_spacing = 1.5
            pf.space_before = Pt(0)
            pf.space_after = Pt(0)
            pf.alignment = WD_ALIGN_PARAGRAPH.LEFT
            pf.tab_stops.add_tab_stop(
                Cm(16.0), WD_TAB_ALIGNMENT.RIGHT, WD_TAB_LEADER.DOTS
            )
            run = paragraph.add_run(text)
            set_run_font(run, bold=(level == 1))
            number = paragraph.add_run('\t' + str(page))
            set_run_font(number, bold=(level == 1))

    def save(self, path):
        self.document.save(path)
