#!/usr/bin/python3
"""Read local macOS status without performing network requests."""
import json
import os
import re
import shutil
import subprocess
import sys
import time


def run(*args):
    try:
        return subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              text=True, timeout=3, check=False).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ''


def collect():
    data = {'battery': '--', 'interface': '', 'ip': '', 'memory': '--',
            'disk': '--', 'uptime': '--'}
    battery = re.search(r'\b\d{1,3}%', run('/usr/bin/pmset', '-g', 'batt'))
    if battery:
        data['battery'] = battery.group()
    match = re.search(r'^\s*interface:\s*(\S+)', run('/sbin/route', '-n', 'get', 'default'), re.M)
    if match:
        interface = match.group(1)
        address = run('/usr/sbin/ipconfig', 'getifaddr', interface).strip()
        if re.fullmatch(r'(?:\d{1,3}\.){3}\d{1,3}', address):
            data['interface'] = interface
            data['ip'] = address
    try:
        available = shutil.disk_usage('/').free
        data['disk'] = f'{available / 1_000_000_000:.0f} GB'
    except OSError:
        pass
    vm = run('/usr/bin/vm_stat')
    page = re.search(r'page size of (\d+) bytes', vm)
    if page:
        pages = 0
        for name in ('Pages free', 'Pages inactive', 'Pages speculative'):
            match = re.search(r'^' + re.escape(name) + r':\s*(\d+)', vm, re.M)
            pages += int(match.group(1)) if match else 0
        data['memory'] = f'{pages * int(page.group(1)) / 1_000_000_000:.1f} GB'
    boot = re.search(r'sec\s*=\s*(\d+)', run('/usr/sbin/sysctl', '-n', 'kern.boottime'))
    if boot:
        seconds = max(0, int(time.time()) - int(boot.group(1)))
        days, hours = divmod(seconds // 3600, 24)
        data['uptime'] = f'{days}天 {hours}小时' if days else f'{hours}小时 {seconds // 60 % 60}分'
    return data


if __name__ == '__main__':
    json.dump(collect(), sys.stdout, ensure_ascii=False)
