#!/usr/bin/python3
"""Stream local CPU, network and known music-app activity; no audio capture."""
import ctypes
import json
import os
import re
import subprocess
import sys
import time

MUSIC_APPS = ('/汽水音乐.app/', '/NeteaseMusic.app/', '/QQMusic.app/',
              '/酷狗音乐.app/', '/Spotify.app/', '/Music.app/')


def run(*args):
    try:
        return subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              text=True, encoding='utf-8', errors='replace', timeout=2).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ''


def fourcc(text):
    return int.from_bytes(text.encode('ascii'), 'big')


class Address(ctypes.Structure):
    _fields_ = [('selector', ctypes.c_uint32), ('scope', ctypes.c_uint32), ('element', ctypes.c_uint32)]


def audio_property(core, object_id, selector, value):
    address = Address(fourcc(selector), fourcc('glob'), 0)
    size = ctypes.c_uint32(ctypes.sizeof(value))
    status = core.AudioObjectGetPropertyData(object_id, ctypes.byref(address), 0, None,
                                             ctypes.byref(size), ctypes.byref(value))
    return status == 0


def music_output(core):
    if not core:
        return None
    address = Address(fourcc('prs#'), fourcc('glob'), 0)
    size = ctypes.c_uint32()
    if core.AudioObjectGetPropertyDataSize(1, ctypes.byref(address), 0, None, ctypes.byref(size)) != 0:
        return None
    objects = (ctypes.c_uint32 * (size.value // 4))()
    if core.AudioObjectGetPropertyData(1, ctypes.byref(address), 0, None,
                                       ctypes.byref(size), ctypes.byref(objects)) != 0:
        return None
    active_pids = set()
    for obj in objects:
        active, pid = ctypes.c_uint32(), ctypes.c_int32()
        if (audio_property(core, obj, 'piro', active) and active.value and
                audio_property(core, obj, 'ppid', pid)):
            active_pids.add(pid.value)
    if not active_pids:
        return False
    for line in run('/bin/ps', '-axo', 'pid=,comm=').splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and parts[0].isdigit() and int(parts[0]) in active_pids:
            if any(marker in parts[1] for marker in MUSIC_APPS):
                return True
    return False


def cpu_ticks(lib):
    ticks = (ctypes.c_uint32 * 4)()
    count = ctypes.c_uint32(4)
    result = lib.host_statistics(lib.mach_host_self(), 3, ticks, ctypes.byref(count))
    return tuple(ticks) if result == 0 else None


def primary_interface():
    match = re.search(r'^\s*interface:\s*(\S+)', run('/sbin/route', '-n', 'get', 'default'), re.M)
    return match.group(1) if match else ''


def network_bytes(interface):
    if not interface:
        return None
    for line in run('/usr/sbin/netstat', '-ibn', '-I', interface).splitlines()[1:]:
        parts = line.split()
        if len(parts) >= 10 and parts[0] == interface and parts[2].startswith('<Link#'):
            try:
                return int(parts[6]), int(parts[9])
            except ValueError:
                return None
    return None


def rate(value):
    if value is None:
        return '--'
    for unit in ('B/s', 'KB/s', 'MB/s', 'GB/s'):
        if value < 1000 or unit == 'GB/s':
            return f'{value:.0f} {unit}' if unit == 'B/s' else f'{value:.1f} {unit}'
        value /= 1000


def main():
    lib = ctypes.CDLL('/usr/lib/libSystem.B.dylib')
    try:
        core = ctypes.CDLL('/System/Library/Frameworks/CoreAudio.framework/CoreAudio')
    except OSError:
        core = None
    prev_cpu = prev_network = None
    prev_time = time.monotonic()
    interface = ''
    cycle = 0
    while True:
        if cycle % 10 == 0:
            new_interface = primary_interface()
            if new_interface != interface:
                interface = new_interface
                prev_network = None
        cpu = cpu_ticks(lib)
        traffic = network_bytes(interface)
        now = time.monotonic()
        interval = max(0.001, now - prev_time)
        cpu_pct = None
        if cpu and prev_cpu:
            delta = [max(0, a - b) for a, b in zip(cpu, prev_cpu)]
            total = sum(delta)
            if total:
                cpu_pct = 100 * (total - delta[2]) / total
        down = up = None
        if traffic and prev_network:
            down = max(0, traffic[0] - prev_network[0]) / interval
            up = max(0, traffic[1] - prev_network[1]) / interval
        data = {'cpu': f'{cpu_pct:.1f}%' if cpu_pct is not None else '--',
                'download': rate(down), 'upload': rate(up), 'music': music_output(core)}
        print(json.dumps(data, ensure_ascii=False), flush=True)
        prev_cpu, prev_network, prev_time = cpu, traffic, now
        cycle += 1
        time.sleep(2)

if __name__ == '__main__':
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        pass
