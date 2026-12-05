#!/usr/bin/env python3
"""Record the paced Mac integration demo and edit an app-only MP4 reel.

Requires Flutter, macOS screen-recording access, and ffmpeg (or imageio-ffmpeg).
Run with --edit-only to re-edit an existing raw.mov / chapters.json capture.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
WINDOW_HELPER = '''import Foundation
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for window in windows where window[kCGWindowOwnerPID as String] as? Int == pid {
 if let bounds = window[kCGWindowBounds as String] as? [String: CGFloat], (bounds["Height"] ?? 0) > 100,
    let number = window[kCGWindowNumber as String] as? Int { print(number); break }
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--flutter', default=shutil.which('flutter'))
    parser.add_argument('--ffmpeg', default=os.environ.get('FFMPEG') or shutil.which('ffmpeg'))
    parser.add_argument('--edit-only', action='store_true')
    args = parser.parse_args()
    out = args.output.expanduser().resolve()
    out.mkdir(parents=True, exist_ok=True)
    ffmpeg = args.ffmpeg
    if not ffmpeg:
        try:
            import imageio_ffmpeg
            ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
        except ImportError:
            parser.error('Install ffmpeg or imageio-ffmpeg, or pass --ffmpeg.')
    if not args.edit_only:
        if not args.flutter:
            parser.error('Pass --flutter with the Flutter executable path.')
        with tempfile.TemporaryDirectory(prefix='flatmates-demo-') as temporary:
            helper = Path(temporary) / 'window-id'
            source = helper.with_suffix('.swift')
            source.write_text(WINDOW_HELPER)
            subprocess.run(['swiftc', str(source), '-o', str(helper)], check=True)
            subprocess.run([
                args.flutter, 'drive', '--driver=test_driver/renderer_benchmark.dart',
                '--target=integration_test/room_friends_demo_test.dart', '-d', 'macos', '--profile',
                f'--dart-define=DEMO_OUTPUT={out}', f'--dart-define=DEMO_WINDOW_HELPER={helper}',
            ], cwd=ROOT, check=True)
    metadata = json.loads((out / 'chapters.json').read_text())
    chapters = metadata['chapters']
    start, end = chapters[0]['start'], metadata['end']
    # Window-only capture includes a 56-point shadow and 32-point title bar
    # at the test machine's 2x backing scale. Keep every pixel of the app UI.
    filters = [
        'trim=start=%.3f:end=%.3f,setpts=PTS-STARTPTS' % (start, end),
        'crop=iw-224:ih-288:112:140',
        'scale=1000:1004:force_original_aspect_ratio=decrease',
        'pad=1080:1240:(ow-iw)/2:158:color=0x161c1c', 'setsar=1', 'fps=30',
    ]
    font = '/System/Library/Fonts/Supplemental/Arial.ttf'
    def label(text, x, y, size, color, enable=None):
        file = out / f'label-{len(filters)}.txt'
        file.write_text(text)
        quoted_path = str(file).replace('\\', '\\\\').replace("'", "\\'").replace(':', '\\:')
        value = f"drawtext=fontfile='{font}':textfile='{quoted_path}':x={x}:y={y}:fontsize={size}:fontcolor={color}"
        if enable:
            value += f":enable='{enable}'"
        filters.append(value)
    label('FLATMATES   /   FRIENDS', 40, 26, 22, '0xe9b975')
    label('Native Mac capture  ·  Development build', 40, 1200, 19, '0x9ba7a7')
    for i, chapter in enumerate(chapters):
        a = chapter['start'] - start
        b = (chapters[i+1]['start'] if i + 1 < len(chapters) else end) - start
        enable = f'gte(t,{a:.3f})*lt(t,{b:.3f})'
        label(chapter['title'], 40, 65, 36, '0xf2f2e9', enable)
        label(chapter['detail'], 40, 112, 22, '0xb5c8d2', enable)
    filters += ['fade=t=in:d=0.3', f'fade=t=out:st={max(0,end-start-.6):.3f}:d=0.6']
    filter_file = out / 'reel.filter'
    filter_file.write_text(',\n'.join(filters))
    subprocess.run([
        ffmpeg, '-y', '-hide_banner', '-i', str(out/'raw.mov'),
        '-filter_script:v', str(filter_file), '-an', '-c:v', 'libx264', '-preset', 'medium',
        '-crf', '19', '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
        str(out/'flatmates-friends-demo.mp4'),
    ], check=True)
    subprocess.run([
        ffmpeg, '-y', '-hide_banner', '-ss', '15', '-i', str(out/'flatmates-friends-demo.mp4'),
        '-frames:v', '1', '-update', '1', str(out/'poster.jpg'),
    ], check=True)
    print(out/'flatmates-friends-demo.mp4')


if __name__ == '__main__':
    main()
