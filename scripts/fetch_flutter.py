import os
import shutil
import sys
import urllib.request

URL = ('https://storage.flutter-io.cn/flutter_infra_release/releases/stable/'
       'windows/flutter_windows_3.50.1-stable.zip')
DST = sys.argv[1]

if not os.path.exists(DST) or os.path.getsize(DST) < 1_800_000_000:
    with urllib.request.urlopen(URL, timeout=120) as resp, open(DST, 'wb') as out:
        total = int(resp.headers.get('Content-Length') or 0)
        done = 0
        while True:
            chunk = resp.read(4 * 1024 * 1024)
            if not chunk:
                break
            out.write(chunk)
            done += len(chunk)
            if total:
                print(f'{done * 100 // total}% {done // 1048576}MB', flush=True)

print('size', os.path.getsize(DST))
