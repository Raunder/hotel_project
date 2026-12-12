"""Аудит фронтенда: эмодзи и «слоп»-оформление."""

import re
import pathlib

SRC = pathlib.Path('src')
EMOJI = re.compile(
    '[\u2190-\u21FF\u2300-\u27BF\u2B00-\u2BFF\uFE0F'
    '\U0001F300-\U0001FAFF\u2600-\u26FF]'
)
SLOP = [
    (re.compile(r'linear-gradient|radial-gradient'), 'градиент'),
    (re.compile(r'box-shadow'), 'тень'),
    (re.compile(r'transform:\s*translateY'), 'сдвиг при наведении'),
    (re.compile(r'backdrop-filter'), 'размытие фона'),
    (re.compile(r'border-radius:\s*(1[0-9]|[2-9][0-9])px'), 'крупное скругление'),
]

emoji_total = 0
slop_total = 0

print('=== ЭМОДЗИ ===')
for path in sorted(SRC.rglob('*')):
    if path.suffix not in {'.vue', '.js', '.ts', '.css'}:
        continue
    for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        hits = EMOJI.findall(line)
        if hits:
            emoji_total += len(hits)
            joined = ''.join(hits)
            print(f'{path.as_posix()}:{number}: {joined} | {line.strip()[:88]}')

print(f'итого символов: {emoji_total}')

print()
print('=== СЛОП-ОФОРМЛЕНИЕ ===')
for path in sorted(SRC.rglob('*')):
    if path.suffix not in {'.vue', '.css'}:
        continue
    for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        for pattern, label in SLOP:
            if pattern.search(line):
                slop_total += 1
                print(f'{path.as_posix()}:{number}: {label} | {line.strip()[:88]}')
                break

print(f'итого приёмов: {slop_total}')
