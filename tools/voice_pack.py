"""Records 부기's voice pack: one Gemini voice recording per fixed line.

Finds the lines 부기 says aloud that never change (no names, times or
medicines in them), asks Gemini to read them in the 'Leda' voice in the
same 부기 style the app uses (a few lines per request, cut apart at the
pauses, to make the most of the free daily allowance), and saves them as
small AAC files named by the line's FNV-1a hash (lib/speech.dart
stableHash), so the app can play them without a key or the internet.

    GEMINI_KEY=... python3 tools/voice_pack.py

Recordings made elsewhere (for example in ElevenLabs) can replace them:
name each file by its number in tools/voice_script.csv (001.mp3, 098.wav
…) and run

    python3 tools/voice_pack.py --import ~/Downloads/boogi-voice

Each file becomes the line's AAC file, trimmed the same way. Numbers whose
line changes at run time ({…} in the script) are skipped.

The key is read from the environment only and never written anywhere.
Needs ffmpeg. Lines already recorded are kept, so it can be run again when
Gemini's free allowance runs out; tools/voice_lines.json lists every
recorded line and its file. Lines without a recording use the voice chosen
in the app's settings.
"""
import base64
import glob
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'voice')
LIST = os.path.join(ROOT, 'tools', 'voice_lines.json')
VOICE = 'Leda'
MODEL = 'gemini-3.8-flash-tts'
# Newer Gemini voices take their style in brackets and do not read it out.
STYLE = ('[cheerful, warm, a little slow and very clear, like a cute young '
         'seagull talking to a grandparent she loves]')
BATCH = 6
EXTRA = ['안녕하세요! 저는 부기예요. 약 드실 시간이에요. 같이 챙겨요!']

CALL = re.compile(r"(BoogiLine\(|_speak\(|_say\(|_react\(|_speakNow\()")
LITERAL = re.compile(r"'((?:[^'\\]|\\.)*)'")


def fixed_lines():
    """Korean lines passed whole to 부기's speech, without interpolation."""
    found = []
    for path in sorted(glob.glob(os.path.join(ROOT, 'lib', '*.dart'))):
        src = open(path, encoding='utf-8').read()
        for call in CALL.finditer(src):
            depth, i = 1, call.end()
            while i < len(src) and depth:
                if src[i] == "'":
                    j = i + 1
                    while src[j] != "'":
                        j += 2 if src[j] == '\\' else 1
                    i = j
                elif src[i] in '([{':
                    depth += 1
                elif src[i] in ')]}':
                    depth -= 1
                i += 1
            args = src[call.end():i - 1]
            for lit in LITERAL.finditer(args):
                text = lit.group(1)
                if not re.search('[가-힣]', text):
                    continue
                before = args[:lit.start()].rstrip()
                after = args[lit.end():].lstrip()
                joined = (after[:1] in ("'", '+')) or (before[-1:] in ("'", '+'))
                if '$' not in text and not joined:
                    found.append(text.replace("\\'", "'"))
                break
    return list(dict.fromkeys(found + EXTRA))


def fnv(text):
    h = 0xcbf29ce484222325
    for b in text.strip().encode('utf-8'):
        h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return '%016x' % h


def speak(key, lines):
    """One recording of [lines] read in order with long pauses between."""
    text = STYLE + ' ' + ' [long pause] '.join(lines)
    body = json.dumps({
        'contents': [{'parts': [{'text': text}]}],
        'generationConfig': {
            'responseModalities': ['AUDIO'],
            'speechConfig': {
                'voiceConfig': {'prebuiltVoiceConfig': {'voiceName': VOICE}},
            },
        },
    }).encode()
    request = urllib.request.Request(
        'https://generativelanguage.googleapis.com/v1beta/models/'
        f'{MODEL}:generateContent',
        data=body,
        headers={'Content-Type': 'application/json', 'x-goog-api-key': key},
    )
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=180) as response:
                data = json.load(response)
            break
        except urllib.error.HTTPError as error:
            if error.code != 429 or attempt == 3:
                raise
            time.sleep(30 * (attempt + 1))
    for part in data['candidates'][0]['content']['parts']:
        if 'inlineData' in part:
            audio = base64.b64decode(part['inlineData']['data'])
            mime = part['inlineData']['mimeType']
            return audio, 'wav' in mime
    raise RuntimeError('no audio')


def to_wav(audio, is_wav, path):
    if is_wav:
        open(path, 'wb').write(audio)
        return
    raw = path + '.pcm'
    open(raw, 'wb').write(audio)
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-f', 's16le',
                    '-ar', '24000', '-ac', '1', '-i', raw, path], check=True)
    os.remove(raw)


def duration(path):
    out = subprocess.run(
        ['ffprobe', '-v', 'error', '-show_entries', 'format=duration',
         '-of', 'csv=p=0', path], capture_output=True, text=True, check=True)
    return float(out.stdout)


def pauses(path):
    """(start, end) of every quiet stretch longer than half a second."""
    out = subprocess.run(
        ['ffmpeg', '-hide_banner', '-i', path, '-af',
         'silencedetect=noise=-42dB:d=0.45', '-f', 'null', '-'],
        capture_output=True, text=True).stderr
    starts = [float(x) for x in re.findall(r'silence_start: ([\d.]+)', out)]
    ends = [float(x) for x in re.findall(r'silence_end: ([\d.]+)', out)]
    return list(zip(starts, ends))


def split(path, lines):
    """Cuts a batch recording at its longest pauses, one piece per line,
    or returns None when the pieces do not fit the lines."""
    total = duration(path)
    inside = [(a, b) for a, b in pauses(path) if a > .2 and b < total - .2]
    if len(inside) < len(lines) - 1:
        return None
    cuts = sorted(sorted(inside, key=lambda p: p[0] - p[1])[:len(lines) - 1])
    edges = [0.0] + [x for cut in cuts for x in cut] + [total]
    pieces = list(zip(edges[::2], edges[1::2]))
    for (a, b), text in zip(pieces, lines):
        speed = len(text.replace(' ', '')) / max(b - a, .1)
        if not 1.5 < speed < 12:
            return None
    return pieces


TRIM = ('silenceremove=start_periods=1:start_threshold=-50dB,areverse,'
        'silenceremove=start_periods=1:start_threshold=-50dB,areverse,'
        'apad=pad_dur=0.15')


def save(path, start, end, target):
    subprocess.run(
        ['ffmpeg', '-y', '-loglevel', 'error', '-i', path, '-ss', f'{start}',
         '-to', f'{end}', '-ac', '1', '-af', TRIM, '-c:a', 'aac', '-b:a',
         '40k', target], check=True)


def record(key, lines):
    """Records [lines] together, or one by one if the batch will not split."""
    work = os.path.join(OUT, '_batch.wav')
    audio, is_wav = speak(key, lines)
    to_wav(audio, is_wav, work)
    pieces = split(work, lines) if len(lines) > 1 else [(0, duration(work))]
    if pieces is None:
        os.remove(work)
        for text in lines:
            record(key, [text])
        return
    for (start, end), text in zip(pieces, lines):
        save(work, start, end, os.path.join(OUT, fnv(text) + '.m4a'))
        print('recorded', text)
    os.remove(work)


NUMBERS = os.path.join(ROOT, 'tools', 'voice_numbers.json')


def numbered_lines():
    """Fixed lines by their number in tools/voice_script.csv."""
    if not os.path.exists(NUMBERS):
        return {}
    numbers = json.load(open(NUMBERS, encoding='utf-8'))
    return {number: text for text, number in numbers.items() if '{' not in text}


def import_files(folder):
    """Turns 001.mp3 … into the voice pack, by number."""
    by_number = numbered_lines()
    done = 0
    for name in sorted(os.listdir(folder)):
        stem, ext = os.path.splitext(name)
        if ext.lower() not in ('.mp3', '.wav', '.m4a', '.ogg', '.flac'):
            continue
        number = re.sub(r'\D', '', stem).zfill(3)[-3:]
        text = by_number.get(number)
        if text is None:
            print('skipped (no fixed line numbered', number + '):', name)
            continue
        source = os.path.join(folder, name)
        save(source, 0, duration(source), os.path.join(OUT, fnv(text) + '.m4a'))
        print('imported', number, text)
        done += 1
    print(done, 'files imported')


def main():
    if len(sys.argv) == 3 and sys.argv[1] == '--import':
        os.makedirs(OUT, exist_ok=True)
        import_files(os.path.expanduser(sys.argv[2]))
        key = ''
    else:
        key = os.environ.get('GEMINI_KEY', '').strip()
    # Lines from the code, and fixed numbered lines that were imported.
    lines = fixed_lines()
    lines += [t for t in numbered_lines().values()
              if t not in lines and os.path.exists(os.path.join(OUT, fnv(t) + '.m4a'))]
    os.makedirs(OUT, exist_ok=True)
    todo = [t for t in lines
            if not os.path.exists(os.path.join(OUT, fnv(t) + '.m4a'))]
    if todo and not key:
        print('not recorded (no GEMINI_KEY):', *todo, sep='\n  ')
    while todo and key:
        batch, todo = todo[:BATCH], todo[BATCH:]
        try:
            record(key, batch)
        except urllib.error.HTTPError as error:
            print(f'Gemini said {error.code}; run again later for the rest.')
            break
        time.sleep(10)
    with open(LIST, 'w', encoding='utf-8') as out:
        recorded = {
            text: fnv(text) + '.m4a'
            for text in lines
            if os.path.exists(os.path.join(OUT, fnv(text) + '.m4a'))
        }
        json.dump(recorded, out, ensure_ascii=False, indent=1)
        out.write('\n')
    stale = set(os.listdir(OUT)) - set(recorded.values())
    for name in stale:
        os.remove(os.path.join(OUT, name))


if __name__ == '__main__':
    main()
