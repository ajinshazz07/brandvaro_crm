#!/usr/bin/env python3
"""Turn one of our Markdown docs into a PDF with headless Chrome.

Usage: python3 -I tool/md_to_pdf.py docs/updates/<file>.md [out.pdf]
Handles what our docs use: headings, paragraphs, lists, tables, code blocks,
**bold**, `code` and horizontal rules. No third-party packages.
"""
import html
import os
import re
import subprocess
import sys
import tempfile

CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'


def inline(t: str) -> str:
    t = html.escape(t)
    t = re.sub(r'`([^`]+)`', r'<code>\1</code>', t)
    t = re.sub(r'\*\*([^*]+)\*\*', r'<strong>\1</strong>', t)
    return t


def convert(md: str) -> str:
    out, lines, i = [], md.splitlines(), 0
    while i < len(lines):
        line = lines[i]
        if line.startswith('```'):
            j = i + 1
            while j < len(lines) and not lines[j].startswith('```'):
                j += 1
            out.append('<pre>' + html.escape('\n'.join(lines[i + 1:j])) + '</pre>')
            i = j + 1
            continue
        m = re.match(r'(#{1,4}) (.*)', line)
        if m:
            n = len(m.group(1))
            out.append(f'<h{n}>{inline(m.group(2))}</h{n}>')
        elif line.strip() == '---':
            out.append('<hr>')
        elif line.startswith('|'):
            rows = []
            while i < len(lines) and lines[i].startswith('|'):
                cells = [c.strip() for c in lines[i].strip().strip('|').split('|')]
                if not all(re.fullmatch(r':?-+:?', c) for c in cells):
                    rows.append(cells)
                i += 1
            head, body = rows[0], rows[1:]
            out.append('<table><tr>' + ''.join(f'<th>{inline(c)}</th>' for c in head) + '</tr>'
                       + ''.join('<tr>' + ''.join(f'<td>{inline(c)}</td>' for c in r) + '</tr>' for r in body)
                       + '</table>')
            continue
        elif re.match(r'\s*([-*]|\d+\.) ', line):
            ordered = bool(re.match(r'\s*\d+\.', line))
            tag = 'ol' if ordered else 'ul'
            items = []
            while i < len(lines) and (re.match(r'\s*([-*]|\d+\.) ', lines[i]) or (lines[i].startswith('   ') and items)):
                m2 = re.match(r'\s*(?:[-*]|\d+\.) (.*)', lines[i])
                if m2 and not lines[i].startswith('   '):
                    items.append(m2.group(1))
                elif m2:
                    items.append('&nbsp;&nbsp;• ' + m2.group(1))
                else:
                    items[-1] += ' ' + lines[i].strip()
                i += 1
            out.append(f'<{tag}>' + ''.join(f'<li>{inline(x) if not x.startswith("&nbsp;") else x[:13] + inline(x[13:])}</li>' for x in items) + f'</{tag}>')
            continue
        elif line.strip():
            para = [line]
            while i + 1 < len(lines) and lines[i + 1].strip() and not re.match(r'(#|\||```|\s*([-*]|\d+\.) |---)', lines[i + 1]):
                i += 1
                para.append(lines[i])
            out.append('<p>' + inline(' '.join(para)) + '</p>')
        i += 1
    return '\n'.join(out)


STYLE = """
body{font:11pt -apple-system,Helvetica,Arial,sans-serif;color:#1d1d1f;margin:0;line-height:1.45}
h1{font-size:19pt;margin:0 0 8pt;color:#0b3d91}h2{font-size:14pt;margin:16pt 0 6pt;color:#0b3d91;border-bottom:1px solid #d0d7e2;padding-bottom:3pt}
h3{font-size:12pt;margin:12pt 0 4pt}table{border-collapse:collapse;width:100%;margin:6pt 0;font-size:9.5pt}
th,td{border:1px solid #c9d1dc;padding:4pt 6pt;text-align:left;vertical-align:top}th{background:#eef2f8}
code{font:9pt Menlo,monospace;background:#f2f4f7;padding:0 2pt;border-radius:2pt}
pre{font:8.5pt Menlo,monospace;background:#f6f8fa;border:1px solid #e1e4e8;padding:8pt;white-space:pre-wrap}
li{margin:2pt 0}hr{border:0;border-top:1px solid #d0d7e2;margin:12pt 0}
@page{size:A4;margin:16mm 15mm}
"""


def main() -> None:
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else os.path.splitext(src)[0] + '.pdf'
    with open(src, encoding='utf-8') as f:
        body = convert(f.read())
    page = f'<!doctype html><meta charset="utf-8"><style>{STYLE}</style><body>{body}</body>'
    with tempfile.NamedTemporaryFile('w', suffix='.html', delete=False, encoding='utf-8') as tmp:
        tmp.write(page)
    try:
        subprocess.run([CHROME, '--headless', '--disable-gpu', '--no-pdf-header-footer',
                        f'--print-to-pdf={os.path.abspath(dst)}', 'file://' + tmp.name],
                       check=True, capture_output=True, timeout=120)
    finally:
        os.unlink(tmp.name)
    print(dst)


if __name__ == '__main__':
    main()
