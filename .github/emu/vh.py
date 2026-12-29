#!/usr/bin/env python3
"""Read the "View Hierarchy" of `adb shell dumpsys activity top` and report the
places where two visible parts of the map screen cover each other.

usage: vh.py DUMP [--list] [--all]
"""
import re, sys

LINE = re.compile(r'^(\s*)([\w.$]+)\{([0-9a-f]+) ([A-Z.]{9}) ([A-Z.]{8}) (-?\d+),(-?\d+)-(-?\d+),(-?\d+)(?: #[0-9a-f]+ ([\w.:/]+))?')

def parse(path):
    """return the list of trees (one per window), each node a dict"""
    trees, stack = [], []
    on = False
    for raw in open(path, errors='replace'):
        if 'View Hierarchy:' in raw:
            on = True; stack = []; trees.append([]); continue
        if not on:
            continue
        m = LINE.match(raw.rstrip('\n'))
        if not m:
            if raw.strip() and not raw.startswith(' ' * 6):
                on = False
            continue
        ind = len(m.group(1))
        l, t, r, b = (int(m.group(i)) for i in (6, 7, 8, 9))
        n = dict(ind=ind, cls=m.group(2), flags=m.group(4), vis=m.group(4)[0], l=l, t=t, r=r, b=b,
                 id=(m.group(10) or '').split('/')[-1], kids=[], parent=None)
        while stack and stack[-1]['ind'] >= ind:
            stack.pop()
        if stack:
            p = stack[-1]
            n['parent'] = p
            p['kids'].append(n)
            n['x'] = p['x'] + l - p.get('sx', 0)
            n['y'] = p['y'] + t - p.get('sy', 0)
            n['shown'] = p['shown'] and n['vis'] == 'V'
        else:
            n['x'], n['y'] = l, t
            n['shown'] = n['vis'] == 'V'
            trees[-1].append(n)
        n['w'], n['h'] = r - l, b - t
        stack.append(n)
    return trees

def walk(n):
    yield n
    for k in n['kids']:
        yield from walk(k)

def find(trees, ident):
    return [n for t in trees for root in t for n in walk(root) if n['id'] == ident]

def rect(n):
    """the part of the view that can be seen: cut by every parent"""
    x0, y0, x1, y1 = n['x'], n['y'], n['x'] + n['w'], n['y'] + n['h']
    p = n['parent']
    while p is not None:
        if p['cls'].endswith(('HorizontalScrollView', 'ScrollView', 'RecyclerViewImpl', 'ViewPager2')) or True:
            x0, y0 = max(x0, p['x']), max(y0, p['y'])
            x1, y1 = min(x1, p['x'] + p['w']), min(y1, p['y'] + p['h'])
        p = p['parent']
    return x0, y0, x1, y1

def inter(a, b):
    x0, y0, x1, y1 = max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3])
    return (x1 - x0, y1 - y0) if x1 > x0 and y1 > y0 else None

# the separate things a driver sees on the map screen
PARTS = [
    # name, id, (optional) take this child instead of the view itself
    ('next turn card', None, None),          # filled in from the top panel rows
    ('camera count', 'flockfree_camera_widget', None),
    ('search button', 'flockfree_search_bar', None),
    ('layers button', 'flockfree_layers_button', None),
    ('traffic legend', 'flockfree_traffic_legend', None),
    ('speedometer', 'speedometer_container', None),
    ('alarm sign', 'map_alarm_warning', None),
    ('trip bar', 'flockfree_nav_bar', None),
    ('stops row', 'flockfree_navigation_actions', None),
    ('faster-route prompt', 'flockfree_faster_route_prompt', None),
    ('ruler', 'map_ruler_layout', None),
    ('lanes', 'lanes_widget_special_position', None),
    ('left widgets', 'map_left_widgets_panel', None),
    ('right widgets', 'map_right_widgets_panel', None),
    ('bottom widgets', 'map_bottom_widgets_panel', None),
    ('top bar', 'widget_top_bar', None),
    ('marker bar', 'map_marker_row', None),
]
BUTTON = re.compile(r'(MapButton|Map3DButton|ZoomInButton|ZoomOutButton|MyLocationButton|DrawerMenuButton|NavigationMenuButton|CompassButton|QuickActionButton|ConfigureMapButton|QuickSearchButton)$')

def parts(trees):
    out = []
    hud = find(trees, 'map_hud_layout')
    if not hud:
        return out, None
    hud = hud[-1]
    for n in walk(hud):
        if not n['shown'] or n['w'] <= 0 or n['h'] <= 0:
            continue
        for name, ident, _ in PARTS:
            if ident and n['id'] == ident:
                out.append((name, n))
        if n['parent'] is hud and (BUTTON.search(n['cls']) or n['id'].startswith('map_') and n['id'].endswith('_button')):
            out.append((n['id'] or n['cls'].split('.')[-1], n))
        # each filled row of the top panel is its own card
        if n['id'] == 'widget_bg':
            p = n
            while p is not None and p['id'] != 'top_widgets_panel':
                p = p['parent']
            if p is not None:
                out.append(('top card %d' % (1 + sum(1 for q, _ in out if q.startswith('top card'))), n))
    return out, hud

def main():
    path = sys.argv[1]
    trees = parse(path)
    if '--center' in sys.argv:
        ident = sys.argv[sys.argv.index('--center') + 1]
        for n in reversed(find(trees, ident)):
            if n['shown'] and n['w'] > 0 and n['h'] > 0:
                print(n['x'] + n['w'] // 2, n['y'] + n['h'] // 2)
                return 0
        return 1
    ps, hud = parts(trees)
    if hud is None:
        print('no map screen in', path); return 2
    if '--list' in sys.argv:
        print('map area %d,%d %dx%d' % (hud['x'], hud['y'], hud['w'], hud['h']))
        for name, n in ps:
            r = rect(n)
            cut = '' if (r[2] - r[0], r[3] - r[1]) == (n['w'], n['h']) else '   CUT from %dx%d' % (n['w'], n['h'])
            print('  %-22s %4d,%4d - %4d,%4d  (%dx%d)%s' % (name, r[0], r[1], r[2], r[3], r[2] - r[0], r[3] - r[1], cut))
    bad = 0
    for i in range(len(ps)):
        for j in range(i + 1, len(ps)):
            a, b = ps[i], ps[j]
            # a part inside the other part is not two things on top of each other
            p = b[1]['parent']; inside = False
            while p is not None:
                if p is a[1]: inside = True
                p = p['parent']
            p = a[1]['parent']
            while p is not None:
                if p is b[1]: inside = True
                p = p['parent']
            if inside:
                continue
            o = inter(rect(a[1]), rect(b[1]))
            if o:
                bad += 1
                print('OVERLAP  %s  x  %s : %d x %d px' % (a[0], b[0], o[0], o[1]))
    # OsmAnd's row divider next to a floating card is a line across the open map
    for n in walk(hud):
        if n['id'] == 'bottom_divider' and n['shown'] and n['h'] > 0 and n['parent']:
            p = n['parent']
            while p is not None and p['id'] != 'top_widgets_panel':
                p = p['parent']
            if p is not None and any(k['id'] == 'widget_bg' and k['shown'] and k['w'] > 0 and k['w'] < n['w']
                                     for k in walk(n['parent'])):
                bad += 1
                print('LINE     across the map at y=%d, %d px wide' % (n['y'], n['w']))
    # content cut off by its own box
    for name, n in ps:
        for k in walk(n):
            if k is n or not k['shown'] or k['w'] <= 0 or k['h'] <= 0:
                continue
            p = k['parent']
            if p['cls'].endswith(('ScrollView', 'RecyclerViewImpl', 'ViewPager2')):
                break
            if k['y'] + k['h'] > n['y'] + n['h'] + 1 or k['y'] < n['y'] - 1:
                bad += 1
                print('CUT      %s: its content %s is %d px taller than the box' % (
                    name, k['id'] or k['cls'].split('.')[-1], max(k['y'] + k['h'] - n['y'] - n['h'], n['y'] - k['y'])))
                break
    for name, n in ps:
        r = (n['x'], n['y'], n['x'] + n['w'], n['y'] + n['h'])
        if r[0] < hud['x'] - 1 or r[1] < hud['y'] - 1 or r[2] > hud['x'] + hud['w'] + 1 or r[3] > hud['y'] + hud['h'] + 1:
            bad += 1
            print('OFF      %s reaches outside the map area: %s' % (name, r))
    print('%s: %d finding(s), %d parts' % (path.split('/')[-1], bad, len(ps)))
    return 1 if bad else 0

if __name__ == '__main__':
    sys.exit(main())
