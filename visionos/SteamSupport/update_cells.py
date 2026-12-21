"""Regenerate cells.json from a Steam client VDF or the last online mirror."""
import json
from pathlib import Path
import re
import sys
from urllib.request import urlopen

URL = ("https://raw.githubusercontent.com/SteamTracking/SteamTracking/"
       "6d23ebb0070998ae851278cfae5f38832f4ac28d/ClientExtracted/steam/cached/CellMap.vdf")


def parse(text):
    tokens = iter(re.findall(r'"[^"]*"|[{}]|[^\s{}"]+', re.sub(r'//.*', '', text)))

    def obj():
        fields = {}
        for key in tokens:
            if key == '}':
                return fields
            value = next(tokens)
            fields[key.strip('"').lower()] = obj() if value == '{' else value.strip('"')
        return fields

    cells = obj()['cellmap']['cells']
    rows = []
    for key, cell in cells.items():
        if any(cell.get(flag, '0') != '0' for flag in ('transit', 'deprecated')):
            continue
        rows.append(dict(id=int(key), name=cell['name'], region=cell['region'],
                         countrycode=cell.get('countrycode',''),
                         lat=float(cell['latitude']) if 'latitude' in cell else None,
                         lon=float(cell['longitude']) if 'longitude' in cell else None))
    print(len(cells), 'raw;', len(rows), 'selectable')
    return sorted(rows, key=lambda row: row['name'])


if __name__ == '__main__':
    data = Path(sys.argv[1]).read_bytes() if len(sys.argv) > 1 else urlopen(URL, timeout=30).read()
    rows = parse(data.decode('utf-8-sig'))
    if not rows or len({r['id'] for r in rows}) != len(rows):
        raise ValueError('Invalid cell list')
    dest = Path(__file__).parent / 'Sources/SteamLauncherKit/cells.json'
    dest.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + '\n')
