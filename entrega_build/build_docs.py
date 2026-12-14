#!/usr/bin/env python3
"""Convierte las memorias Markdown a DOCX y PDF, con los diagramas Mermaid como imágenes.

Uso: python3 build_docs.py            (salida en entrega_build/out/)
"""
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent
DOCS = ROOT.parent / "servicedesk" / "docs"
OUT = ROOT / "out"
IMG = OUT / "img"
MMDC = pathlib.Path("/tmp/claude-0/s/437831547341/scratchpad/mmd/node_modules/.bin/mmdc")
CHROME = "/opt/pw-browsers/chromium-1243/chrome-linux64/chrome"
FILES = ["memoria_parte1.md", "memoria_parte2.md", "ficha_operacion.md"]

OUT.mkdir(exist_ok=True)
IMG.mkdir(exist_ok=True)
pcfg = OUT / "puppeteer.json"
pcfg.write_text('{"executablePath": "%s", "args": ["--no-sandbox"]}' % CHROME)
mcfg = OUT / "mermaid.json"
mcfg.write_text('{"theme": "neutral", "themeVariables": {"fontFamily": "Arial"}}')


def render_mermaid(src: str, name: str) -> pathlib.Path:
    mmd = IMG / f"{name}.mmd"
    png = IMG / f"{name}.png"
    mmd.write_text(src)
    subprocess.run([str(MMDC), "-i", str(mmd), "-o", str(png), "-p", str(pcfg),
                    "-c", str(mcfg), "-b", "white", "-s", "2", "-q"], check=True)
    return png


for fname in FILES:
    md = (DOCS / fname).read_text()
    stem = fname[:-3]
    n = 0

    def repl(m):
        global n
        n += 1
        png = render_mermaid(m.group(1), f"{stem}_{n}")
        return f"![]({png})"

    md = re.sub(r"```mermaid\n(.*?)```", repl, md, flags=re.S)
    tmp = OUT / f"{stem}.md"
    tmp.write_text(md)
    subprocess.run(["pandoc", str(tmp), "-o", str(OUT / f"{stem}.docx")], check=True)
    html = OUT / f"{stem}.html"
    subprocess.run(["pandoc", str(tmp), "-s", "--metadata", f"title={stem}", "-c",
                    str(ROOT / "print.css"), "--embed-resources", "-o", str(html)], check=True)
    subprocess.run([CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--no-pdf-header-footer",
                    f"--print-to-pdf={OUT / (stem + '.pdf')}", html.as_uri()],
                   check=True, capture_output=True)
    print(f"{fname}: {n} diagramas -> {stem}.docx / {stem}.pdf")
