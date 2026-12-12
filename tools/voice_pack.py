"""Builds 부기's recorded voices from ElevenLabs (or any) recordings.

The app has two recorded voices, assets/voice/female/ (Dana) and
assets/voice/male/ (Klamon). Each file holds the words of one line, or the
fixed words of a line whose name, medicine or number changes, and is named
by those words (lib/voice_lines.dart voiceKey, hashed with stableHash), so
the app finds it without a list. tools/voice_lines.json lists every file
with its words.

Add or replace recordings with one file per line, named by its number in
tools/voice_script.csv (fixed lines) or tools/voice_extra.csv (lines to
record without a changing part): 001.mp3, 098.wav, A03.mp3 …

    python3 tools/voice_pack.py --import ~/Downloads/male --voice male

Lines whose words change ({…} in the script) cannot be recorded whole and
are skipped. Needs ffmpeg.

The first recordings were whole-script takes cut at their pauses; each
cut was checked by transcribing it (tools/voice_lines.json keeps where it
came from).
"""
import csv
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VOICES = ('female', 'male')
LIST = os.path.join(ROOT, 'tools', 'voice_lines.json')
SCRIPTS = [os.path.join(ROOT, 'tools', name)
           for name in ('voice_script.csv', 'voice_extra.csv')]

TRIM = ('silenceremove=start_periods=1:start_threshold=-55dB,areverse,'
        'silenceremove=start_periods=1:start_threshold=-55dB,areverse,'
        'afade=t=in:d=0.008,areverse,afade=t=in:d=0.04,areverse,'
        'apad=pad_dur=0.1')


def voice_key(text):
    """lib/voice_lines.dart voiceKey: the words without spaces or marks."""
    return re.sub(r'[^가-힣0-9A-Za-z]', '', text)


def fnv(text):
    """lib/speech.dart stableHash (FNV-1a, 64 bits)."""
    h = 0xcbf29ce484222325
    for b in text.strip().encode('utf-8'):
        h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return '%016x' % h


def file_name(text):
    return fnv(voice_key(text)) + '.m4a'


def save(source, target, start=None, end=None):
    """Trims the silence around [source] (from [start] to [end] seconds)
    and saves it as a small AAC file."""
    cmd = ['ffmpeg', '-y', '-loglevel', 'error']
    if start is not None:
        cmd += ['-ss', f'{start}', '-to', f'{end}']
    cmd += ['-i', source, '-ac', '1', '-af', TRIM, '-c:a', 'aac',
            '-b:a', '48k', target]
    subprocess.run(cmd, check=True)


def numbered_lines():
    """Fixed lines by number, from the script files."""
    lines = {}
    for path in SCRIPTS:
        if not os.path.exists(path):
            continue
        for row in csv.DictReader(open(path, encoding='utf-8-sig')):
            text = row['대사']
            if '{' not in text:
                lines[row['번호']] = text
    return lines


def load_list():
    if os.path.exists(LIST):
        return json.load(open(LIST, encoding='utf-8'))
    return {voice: {} for voice in VOICES}


def write_list(recorded):
    """Writes the list, and removes files the list does not name."""
    for voice in VOICES:
        folder = os.path.join(ROOT, 'assets', 'voice', voice)
        os.makedirs(folder, exist_ok=True)
        named = {entry['file'] for entry in recorded.get(voice, {}).values()}
        for name in os.listdir(folder):
            if name not in named:
                os.remove(os.path.join(folder, name))
    with open(LIST, 'w', encoding='utf-8') as out:
        json.dump(recorded, out, ensure_ascii=False, indent=1, sort_keys=True)
        out.write('\n')


def import_files(folder, voice):
    lines = numbered_lines()
    recorded = load_list()
    mine = recorded.setdefault(voice, {})
    done = 0
    for name in sorted(os.listdir(folder)):
        stem, ext = os.path.splitext(name)
        if ext.lower() not in ('.mp3', '.wav', '.m4a', '.ogg', '.flac'):
            continue
        number = stem.upper() if stem[:1].isalpha() else stem.zfill(3)
        text = lines.get(number)
        if text is None:
            print('skipped (no fixed line numbered', number + '):', name)
            continue
        target = os.path.join(ROOT, 'assets', 'voice', voice, file_name(text))
        save(os.path.join(folder, name), target)
        mine[text] = {'file': file_name(text), 'from': f'{name} (line {number})'}
        print('imported', number, text)
        done += 1
    write_list(recorded)
    print(done, 'files imported into', voice)


def main():
    args = sys.argv[1:]
    if len(args) == 4 and args[0] == '--import' and args[2] == '--voice' \
            and args[3] in VOICES:
        import_files(os.path.expanduser(args[1]), args[3])
        return
    print(__doc__)
    sys.exit(2)


if __name__ == '__main__':
    main()
