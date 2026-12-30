#!/usr/bin/env node
// 把 design/glyphs.json 里的小图标导出成 Packages/FastPeekKit/Sources/Kit/GlyphPaths.swift
//   node design/tools/export-glyphs.mjs [存到哪儿]
// 加了图标就跑一遍。每个图标画在 24 格里，写成 SVG 的 path、circle、rect。
// 圆和方框换成路径；每一笔的起点都写成绝对位置，接在前一笔后面才不会跑偏。
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..'), G = JSON.parse(readFileSync(join(root, 'design/glyphs.json'), 'utf8'));
const num = (v) => String(+(+v).toFixed(3)), attr = (s, k, d = 0) => +(s.match(new RegExp(`\\s${k}="([^"]+)"`))?.[1] ?? d);
const circle = (e) => { const x = attr(e, 'cx'), y = attr(e, 'cy'), r = attr(e, 'r'); return `M${num(x - r)} ${num(y)}a${num(r)} ${num(r)} 0 1 0 ${num(2 * r)} 0a${num(r)} ${num(r)} 0 1 0 ${num(-2 * r)} 0z`; };
const rect = (e) => { const x = attr(e, 'x'), y = attr(e, 'y'), w = attr(e, 'width'), h = attr(e, 'height'), r = attr(e, 'rx'), a = (dx, dy) => `a${num(r)} ${num(r)} 0 0 1 ${num(dx)} ${num(dy)}`; return `M${num(x + r)} ${num(y)}h${num(w - 2 * r)}${a(r, r)}v${num(h - 2 * r)}${a(-r, r)}h${num(2 * r - w)}${a(-r, -r)}v${num(2 * r - h)}${a(r, -r)}z`; };
/** “m9 5 7 7”单独一笔时 9 5 是绝对位置，后面才是相对的 */
const path = (e) => e.match(/\sd="([^"]+)"/)[1].trim().replace(/^m\s*(-?[\d.]+)[\s,]*(-?[\d.]+)\s*/, (_, x, y) => `M${x} ${y}~`).replace(/~(?=[-\d.])/, 'l').replace('~', '');
const one = (html) => [...html.matchAll(/<(path|circle|rect)\b[^>]*>/g)].map(([e, tag]) => ({ path, circle, rect })[tag](e)).join('');
const names = Object.keys(G);
writeFileSync(process.argv[2] ?? join(root, 'Packages/FastPeekKit/Sources/Kit/GlyphPaths.swift'), `// 由 design/glyphs.json 生成，别手改：node design/tools/export-glyphs.mjs
extension Glyph {
    public enum Name: String, CaseIterable { case ${names.join(', ')} }
    static let paths: [Name: String] = [
${names.map((n) => `        .${n}: "${one(G[n])}",`).join('\n')}
    ]
}
`);
console.log(`${names.length} 个图标`);
