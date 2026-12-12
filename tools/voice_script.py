"""Lists every line 부기 says aloud, for recording a new voice.

Writes tools/voice_script.csv: one row per line with a number, the file
name the recording should have (the number, e.g. 001.mp3), where it is
said, whether it can be recorded once (no names, times or numbers in it)
and the words. Lines with {…} parts change every time (a medicine name, a
time, a count); the app reads those with the phone's voice.

    python3 tools/voice_script.py

Recordings named by number go in a folder and are turned into the app's
voice pack with tools/voice_pack.py --import <folder>.
"""
import csv
import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'tools', 'voice_script.csv')
NUMBERS = os.path.join(ROOT, 'tools', 'voice_numbers.json')

CALL = re.compile(
    r"(BoogiLine\(|_speak\(|_say\(|_react\(|_speakNow\(|speak\?\.call\(|"
    r"\bspeak\()"
)
LISTS = re.compile(r"const (_idleLines|_nightLines)\s*=\s*\[")
# Bodies whose every Korean string is something 부기 says.
BODIES = re.compile(r"(String _idleLine\(\)|String\? get advice|String get report)\s*\{")
SYMPTOM = re.compile(r"^\s*\w+\(\s*'([^']*[가-힣][^']*)',\s*'", re.M)
HANGUL = re.compile('[가-힣]')


def span(src, start, open_char='(', close_char=')'):
    """The text up to the bracket that closes the one before [start]."""
    depth, i = 1, start
    while i < len(src) and depth:
        c = src[i]
        if c == "'":
            i = skip_string(src, i)
            continue
        if c == '/' and src[i:i + 2] == '//':
            i = src.index('\n', i)
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        i += 1
    return src[start:i - 1]


def skip_string(src, i):
    """Index after the single-quoted string at [i], interpolations included."""
    j = i + 1
    while src[j] != "'":
        if src[j] == '\\':
            j += 2
        elif src[j:j + 2] == '${':
            depth, j = 1, j + 2
            while depth:
                if src[j] == "'":
                    j = skip_string(src, j)
                    continue
                depth += {'{': 1, '}': -1}.get(src[j], 0)
                j += 1
        else:
            j += 1
    return j + 1


def literal_groups(text):
    """Runs of adjacent string literals, each joined into one string."""
    groups, i = [], 0
    while i < len(text):
        if text[i] != "'":
            i += 1
            continue
        parts = []
        while i < len(text) and text[i] == "'":
            end = skip_string(text, i)
            parts.append(text[i + 1:end - 1])
            i = end
            while i < len(text) and text[i] in ' \n\t':
                i += 1
        groups.append(''.join(parts))
    return groups


def friendly(expr):
    expr = expr.strip()
    for words, name in [
        (('selected.name', 'medicine', 'names', '.name}', 'name'), None),
    ]:
        pass
    if re.fullmatch(r'(widget\.)?(name|_displayName|person)', expr):
        return '{호칭}'
    table = [
        (r'clockText|timeText|time|due', '시각'),
        (r'temp|high|low', '기온'),
        (r'rainChance', '비 올 확률'),
        (r'gained|coins|amount', '코인 수'),
        (r'level', '레벨'),
        (r'walk', '걸은 분'),
        (r'water', '물 컵 수'),
        (r'days|left', '날 수'),
        (r'title', '칭호'),
        (r'guardian|label', '보호자'),
        (r'scene', '장소'),
        (r'place|visit', '병원'),
        (r'symptom', '증상'),
        (r'count|length|chosen', '개수'),
        (r'weather|report', '날씨'),
        (r'name|medicine|names', '약 이름'),
    ]
    for pattern, name in table:
        if re.search(pattern, expr, re.I):
            return '{' + name + '}'
    return '{…}'


def constants():
    """Coin amounts that never change at run time, from boogi.dart."""
    src = open(os.path.join(ROOT, 'lib', 'boogi.dart'), encoding='utf-8').read()
    found = {}
    enum = re.search(r'enum Mission\s*\{(.*?);', src, re.S)
    if enum:
        for name, coins in re.findall(r"(\w+)\('[^']*',\s*(\d+)\)", enum.group(1)):
            found[f'Mission.{name}.coins'] = coins
    for name, value in re.findall(r'static const (\w+Pay) = (\d+);', src):
        found[f'BoogiState.{name}'] = value
    return found


CONSTANTS = constants()


def value(expr):
    expr = expr.strip()
    return CONSTANTS.get(expr) or friendly(expr)


def readable(text):
    text = re.sub(r"\$\{((?:[^{}]|\{[^{}]*\})*)\}", lambda m: value(m.group(1)), text)
    text = re.sub(r"\$([A-Za-z_]\w*)", lambda m: friendly(m.group(1)), text)
    return text.replace("\\'", "'").replace('\\n', ' ')


METHOD = re.compile(
    r"^\s*(?:static\s+)?(?:Future<[^>]*>|void|String\??|BoogiLine\??|Widget|"
    r"bool|int|List<[^>]*>)\s+(_?\w+)\s*\(", re.M)


def where(src, at, path):
    names = [m.group(1) for m in METHOD.finditer(src[:at])]
    return f"{os.path.basename(path)} {names[-1] if names else ''}".strip()


def lines():
    """(where, aloud, words) for each line, in source order."""
    found = []
    for path in sorted(glob.glob(os.path.join(ROOT, 'lib', '*.dart'))):
        src = open(path, encoding='utf-8').read()
        stage = path.endswith('stage.dart')
        for call in CALL.finditer(src):
            args = span(src, call.end())
            # Every line in 부기's bubble is read aloud unless told not to.
            aloud = 'aloud: false' not in args
            for group in literal_groups(args):
                if HANGUL.search(group):
                    found.append((where(src, call.start(), path), aloud, readable(group)))
        for match in LISTS.finditer(src):
            body = span(src, match.end(), '[', ']')
            for group in literal_groups(body):
                found.append((f"{os.path.basename(path)} {match.group(1)}", True, readable(group)))
        for match in BODIES.finditer(src):
            body = span(src, match.end(), '{', '}')
            name = re.search(r'(_idleLine|advice|report)', match.group(1)).group(1)
            for group in literal_groups(body):
                if HANGUL.search(group):
                    found.append((f"{os.path.basename(path)} {name}", True, readable(group)))
        if path.endswith('health.dart'):
            for match in SYMPTOM.finditer(src):
                found.append(('health.dart Symptom', True, readable(match.group(1))))
    # A line read aloud anywhere is read aloud.
    heard = {text for _, aloud, text in found if aloud}
    seen, rows = set(), []
    for place, _, text in found:
        if text in seen or len(text) < 4:
            continue
        seen.add(text)
        rows.append((place, text in heard, text))
    return rows


def main():
    numbers = json.load(open(NUMBERS, encoding='utf-8')) if os.path.exists(NUMBERS) else {}
    rows = lines()
    nxt = max([int(n) for n in numbers.values()] + [0]) + 1
    for _, _, text in rows:
        if text not in numbers:
            numbers[text] = f'{nxt:03d}'
            nxt += 1
    json.dump(numbers, open(NUMBERS, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    rows.sort(key=lambda row: numbers[row[2]])
    with open(OUT, 'w', encoding='utf-8-sig', newline='') as out:
        writer = csv.writer(out)
        writer.writerow(['번호', '파일 이름', '어디서', '소리', '한 번 녹음', '대사'])
        for place, aloud, text in rows:
            fixed = '예' if '{' not in text else '아니요(바뀌는 부분 있음)'
            writer.writerow([numbers[text], numbers[text] + '.mp3', place,
                             '읽어요' if aloud else '말풍선만', fixed, text])
    print(len(rows), 'lines,', sum('{' not in t for _, _, t in rows), 'fixed ->', OUT)


if __name__ == '__main__':
    main()
