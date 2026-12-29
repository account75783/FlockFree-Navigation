#!/usr/bin/env python3
"""Helpers around `uiautomator dump` for the emulator screenshot run.

ui.py texts FILE.xml            list what is on screen (text, description, id, bounds)
ui.py find FILE.xml TEXT...     centre "x y" of the first node matching one of the texts
ui.py overlaps FILE.xml         pairs of visible elements whose rectangles overlap
"""
import re
import sys
import xml.etree.ElementTree as ET


def nodes(path):
    out = []
    try:
        root = ET.parse(path).getroot()
    except Exception as e:           # no dump (screen was animating, secure window, ...)
        sys.stderr.write('cannot read %s: %s\n' % (path, e))
        return out

    def walk(n, chain):
        b = re.findall(r'-?\d+', n.get('bounds', ''))
        me = None
        if len(b) == 4:
            x0, y0, x1, y1 = map(int, b)
            me = {
                'text': n.get('text', ''), 'desc': n.get('content-desc', ''),
                'id': n.get('resource-id', '').split('/')[-1], 'cls': n.get('class', '').split('.')[-1],
                'pkg': n.get('package', ''), 'click': n.get('clickable') == 'true',
                'x0': x0, 'y0': y0, 'x1': x1, 'y1': y1, 'chain': chain, 'kids': 0,
            }
            out.append(me)
        kids = list(n)
        if me is not None:
            me['kids'] = len(kids)
        for k in kids:
            walk(k, chain + ([len(out) - 1] if me is not None else []))

    walk(root, [])
    return out


def label(n):
    t = n['text'] or n['desc'] or ''
    return '%-22s %-34s "%s" [%d,%d][%d,%d]%s' % (
        n['cls'][:22], n['id'][:34], t[:60].replace('\n', ' '), n['x0'], n['y0'], n['x1'], n['y1'],
        ' click' if n['click'] else '')


def main():
    cmd, path = sys.argv[1], sys.argv[2]
    ns = nodes(path)
    if cmd == 'texts':
        for n in ns:
            if (n['text'] or n['desc'] or n['click']) and n['x1'] > n['x0'] and n['y1'] > n['y0']:
                print('  ' + label(n))
    elif cmd == 'find':
        wanted = [w.lower() for w in sys.argv[3:]]
        for exact in (True, False):
            for w in wanted:
                for n in ns:
                    for v in (n['text'], n['desc'], n['id']):
                        v = v.lower()
                        if v and (v == w if exact else w in v) and n['x1'] > n['x0'] and n['y1'] > n['y0']:
                            print((n['x0'] + n['x1']) // 2, (n['y0'] + n['y1']) // 2)
                            return 0
        return 1
    elif cmd == 'overlaps':
        # leaves that show something or can be pressed
        vis = [(i, n) for i, n in enumerate(ns)
               if n['x1'] - n['x0'] > 4 and n['y1'] - n['y0'] > 4 and (n['text'] or n['desc'] or n['click'])
               and n['kids'] == 0]
        for a in range(len(vis)):
            for b in range(a + 1, len(vis)):
                (ia, na), (ib, nb) = vis[a], vis[b]
                if ia in nb['chain'] or ib in na['chain']:
                    continue
                w = min(na['x1'], nb['x1']) - max(na['x0'], nb['x0'])
                h = min(na['y1'], nb['y1']) - max(na['y0'], nb['y0'])
                if w > 3 and h > 3:
                    print('  OVERLAP %dx%d\n     %s\n     %s' % (w, h, label(na), label(nb)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
