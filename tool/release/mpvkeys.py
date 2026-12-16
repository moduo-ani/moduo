"""Regenerate lib/moduo/player/mo_mpv_default_keys.dart from the input.conf built into libmpv-2.dll.

usage: python mpvkeys.py <libmpv-2.dll> [<app checkout>]   (checkout defaults to this repository)
The dll carries mpv's default input.conf as text (the commented list); each '#KEY command' line becomes an entry.
Run it again when libmpv is upgraded.
"""
import os
import re
import sys

if len(sys.argv) < 2:
    sys.exit(__doc__)
dll = sys.argv[1]
app = sys.argv[2] if len(sys.argv) > 2 else os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
with open(dll, 'rb') as f:
    data = f.read()
anchor = data.find(b'MBTN_LEFT_DBL cycle fullscreen')
if anchor < 0:
    sys.exit('input.conf not found in the dll')
start = end = anchor
while start > 0 and (32 <= data[start - 1] < 127 or data[start - 1] in (9, 10, 13)):
    start -= 1
while end < len(data) and (32 <= data[end] < 127 or data[end] in (9, 10, 13)):
    end += 1
text = data[start:end].decode('ascii')

entries = {}
for line in text.splitlines():
    if not line.startswith('#') or line.startswith('##') or line.startswith('# '):
        continue
    m = re.match(r'^(\S+)\s+(.*)$', line[1:])
    if not m:
        continue
    key, rest = m.group(1), m.group(2)
    if rest.startswith('{'):            # input sections (encode, discnav): not ours
        continue
    cmd = rest.split(' #')[0].strip()
    if cmd and key not in entries:
        entries[key] = cmd


def dq(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"


lines = ['// 由 libmpv 内置的默认按键表生成（tool/release/mpvkeys.py，换 libmpv 时重新生成）。不要手改。',
         '// mpv 接管播放时，摩多快捷键不再占用的键还原成这里的 mpv 默认命令。',
         '',
         'const Map<String, String> moMpvDefaultKeys = <String, String>{']
lines += [f'  {dq(k)}: {dq(v)},' for k, v in entries.items()]
lines.append('};')
out = os.path.join(app, 'lib', 'moduo', 'player', 'mo_mpv_default_keys.dart')
with open(out, 'w', encoding='utf-8', newline='\n') as f:
    f.write('\n'.join(lines) + '\n')
print(len(entries), 'keys ->', out)
