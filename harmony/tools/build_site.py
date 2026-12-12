#!/usr/bin/env python3
"""Generate the GitHub Pages legal pages (docs/privacy.html, docs/terms.html) from doc/*.md."""
import html
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def inline(text: str) -> str:
    return re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', html.escape(text, quote=False))


def to_html(markdown: str) -> str:
    out, block = [], ''

    def close() -> None:
        nonlocal block
        if block:
            out.append(f'</{block}>' if block != 'table' else '</table></div>')
            block = ''

    def open_block(tag: str) -> None:
        nonlocal block
        if block != tag:
            close()
            out.append(f'<{tag}>' if tag != 'table' else '<div class="scroll"><table>')
            block = tag

    for raw in markdown.splitlines():
        line = raw.strip()
        heading = re.match(r'(#{1,3}) (.*)', line)
        ordered = re.match(r'\d+\. (.*)', line)
        if not line:
            close()
        elif heading:
            close()
            level = len(heading[1])
            out.append(f'<h{level}>{inline(heading[2])}</h{level}>')
        elif re.fullmatch(r'\|[\s\-|]+\|', line):
            continue
        elif line.startswith('|'):
            cell = 'td' if block == 'table' else 'th'
            open_block('table')
            cells = ''.join(f'<{cell}>{inline(c.strip())}</{cell}>' for c in line.strip('|').split('|'))
            out.append(f'<tr>{cells}</tr>')
        elif line.startswith('- '):
            open_block('ul')
            out.append(f'<li>{inline(line[2:])}</li>')
        elif ordered:
            open_block('ol')
            out.append(f'<li>{inline(ordered[1])}</li>')
        else:
            close()
            out.append(f'<p>{inline(line)}</p>')
    close()
    return '\n'.join(out)


PAGE = """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title} · 空间迷踪</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<main class="legal">
<p><a href="./">← 返回首页</a></p>
{body}
</main>
</body>
</html>
"""

for source, target, title in [('隐私政策', 'privacy', '隐私政策'), ('用户协议', 'terms', '用户协议')]:
    body = to_html((ROOT / f'doc/{source}.md').read_text(encoding='utf-8'))
    (ROOT / f'docs/{target}.html').write_text(PAGE.format(title=title, body=body), encoding='utf-8')
    print('wrote', target)
