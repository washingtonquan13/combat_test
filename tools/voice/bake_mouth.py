"""Turns a voice recording and the words it says into a VoicedLine: what the mouth does, and when.

    python -I tools/voice/bake_mouth.py LINE.wav "What it says." OUT.tres [--audio res://path/to/line.ogg]

The Windows speech recogniser is given the line and says when each word and
which sounds are heard. How far the mouth opens comes from how loud the voice
is there. A word the recogniser misses is spread over the sound left between
its neighbours, by its spelling. Nothing is sent anywhere.
"""
import argparse, base64, difflib, json, os, re, subprocess, tempfile
import numpy as np
import soundfile
from scipy.signal import correlate, resample_poly

RATE, HOP = 16000, 80  # 5 ms
VOWELS = {  # sound: [(viseme, strength)], two for a sound that glides
    'a͡i': [('aa', 1), ('I', .8)], 'a͡ʊ': [('aa', 1), ('U', .8)], 'e͡i': [('E', 1), ('I', .8)], 'ɔ͡i': [('O', 1), ('I', .8)],
    'o͡ʊ': [('O', 1), ('U', .9)], 'ju': [('I', .6), ('U', 1)],
    'ɑ': [('aa', 1)], 'a': [('aa', 1)], 'æ': [('aa', .9)], 'ʌ': [('aa', .7)], 'ɔ': [('O', 1)], 'o': [('O', 1)],
    'ɛ': [('E', 1)], 'e': [('E', 1)], 'ə': [('E', .5)], 'ɝ': [('RR', 1)], 'ɚ': [('RR', .9)], 'ɜ': [('RR', .9)],
    'i': [('I', 1)], 'ɪ': [('I', .8)], 'u': [('U', 1)], 'ʊ': [('U', .8)]}
CONSONANTS = {'t͡ʃ': 'CH', 'd͡ʒ': 'CH', 'ʃ': 'CH', 'ʒ': 'CH', 'p': 'PP', 'b': 'PP', 'm': 'PP', 'f': 'FF', 'v': 'FF', 'θ': 'TH', 'ð': 'TH',
    't': 'DD', 'd': 'DD', 'ɾ': 'DD', 'l': 'nn', 'n': 'nn', 'ŋ': 'kk', 'k': 'kk', 'g': 'kk', 'ɡ': 'kk', 's': 'SS', 'z': 'SS',
    'r': 'RR', 'ɹ': 'RR', 'w': 'U', 'j': 'I', 'h': 'sil'}
SPELLED = {'th': 'ð', 'sh': 'ʃ', 'ch': 't͡ʃ', 'ee': 'i', 'oo': 'u', 'ng': 'ŋ', 'a': 'æ', 'e': 'ɛ', 'i': 'ɪ', 'o': 'ɑ', 'u': 'ʌ', 'y': 'i',
    'c': 'k', 'q': 'k', 'x': 's', 'j': 'd͡ʒ'}
CLOSES = {'PP': 1.25, 'FF': 1.1}  # lips must meet whatever the loudness


def split(sounds, table):
    keys, out = sorted(table, key=len, reverse=True), []
    while sounds:
        hit = next((k for k in keys if sounds.startswith(k)), None)
        if hit: out.append(hit)
        sounds = sounds[len(hit) if hit else 1:]
    return out


def sounds_of(spelling):
    known = {**{k: k for k in CONSONANTS if len(k) == 1}, **SPELLED}
    return ''.join(known[k] for k in split(re.sub(r'(?<=[^aeiou\W])e$', '', spelling.lower()) or spelling.lower(), known))


def heard_words(wav, text, voice, language):
    with tempfile.TemporaryDirectory() as tmp:
        line, out, plain = (os.path.join(tmp, n) for n in ('line.txt', 'out.json', 'voice.wav'))
        open(line, 'w', encoding='utf-8').write(text)
        soundfile.write(plain, voice, RATE, subtype='PCM_16')
        subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            os.path.join(os.path.dirname(os.path.abspath(__file__)), 'words.ps1'), plain, line, out, language], check=True)
        phrases = json.load(open(out, encoding='utf-8'))
    words, after = [], 0
    for phrase in phrases:
        assert phrase['bits'] == 16, 'unexpected recogniser format'
        pcm = np.frombuffer(base64.b64decode(phrase['pcm']), '<i2') / 32768
        pcm = resample_poly(pcm, RATE, phrase['rate']) if phrase['rate'] != RATE else pcm
        fit = correlate(voice[after:], pcm, 'valid', 'fft') if len(pcm) <= len(voice) - after else np.zeros(1)
        start = after + int(np.argmax(fit))
        after = start + len(pcm) // 2
        words += [(w['word'].lower(), w['sounds'], start / RATE + w['start'], start / RATE + w['start'] + w['length'])
            for w in phrase['words'] if w['confidence'] > .3]
    return words


def bake(wav, text, language='en-US'):
    voice, rate = soundfile.read(wav, always_2d=True)
    voice = resample_poly(voice.mean(1), RATE, rate) if rate != RATE else voice.mean(1)
    window = np.hanning(HOP * 5); window /= window.sum()
    level = 10 * np.log10(np.convolve(voice ** 2, window, 'same')[::HOP] + 1e-10)
    loud = np.percentile(level[level > level.max() - 35], 90)
    spoken = level > loud - 28
    at = lambda s: min(int(s * RATE / HOP), len(level) - 1)

    line = re.findall(r"[\w']+", text.replace('’', "'").lower())
    heard = heard_words(wav, text, voice, language)
    words, missed = [], []
    for tag, a, b, c, d in difflib.SequenceMatcher(None, line, [w[0] for w in heard], False).get_opcodes():
        if tag == 'equal':
            words += heard[c:d]
        elif b > a:
            begin = heard[c - 1][3] if c else 0.
            end = heard[d][2] if d < len(heard) else len(voice) / RATE
            frames = np.flatnonzero(spoken[at(begin):at(end) + 1]) + at(begin)
            missed += line[a:b]
            if len(frames) * HOP / RATE < .04: continue
            # The sound left over is cut between the missed words by their length.
            cuts = np.cumsum([0] + [len(w) for w in line[a:b]]) / sum(len(w) for w in line[a:b]) * (len(frames) - 1)
            edge = [frames[int(round(x))] * HOP / RATE for x in cuts]
            words += [(w, sounds_of(w), edge[i], edge[i + 1]) for i, w in enumerate(line[a:b])]
    words.sort(key=lambda w: w[2])

    keys, ended = [], -1.  # [seconds, viseme or '', strength]
    table = {**VOWELS, **CONSONANTS}
    for word, sounds, start, end in words:
        # A word is given room for its trailing quiet; the mouth is done when the sound is.
        frames = np.flatnonzero(spoken[at(start):at(end) + 1])
        if len(frames): end = min(end, (at(start) + frames[-1] + 1) * HOP / RATE + .02)
        if start - ended > .12:
            if ended >= 0: keys.append([ended + .06, '', 0.])
            keys.append([max(start - .06, 0.), '', 0.])
        parts = []
        for sound in split(sounds, table):
            if sound in VOWELS:
                parts += [(v, s, 1.6 / len(VOWELS[sound]) ** .5, True) for v, s in VOWELS[sound]]
            else:
                parts.append((CONSONANTS[sound], CLOSES.get(CONSONANTS[sound], .8), 1., False))
        step = (end - start) / max(sum(p[2] for p in parts), 1e-6)
        t = start
        for viseme, strength, share, vowel in parts:
            middle = t + share * step / 2
            if vowel:
                here = level[at(t):at(t + share * step) + 1].max()
                strength *= np.interp(here - loud, [-22, -10, 0, 4], [.35, .7, 1.05, 1.2])
            keys.append([middle, 'viseme_' + viseme, float(strength)])
            t += share * step
        ended = end
    if ended >= 0: keys.append([ended + .08, '', 0.])
    return keys, words, missed


def write(keys, out, audio):
    head = ['[gd_resource type="Resource" script_class="VoicedLine" load_steps=%d format=3]' % (3 if audio else 2), '',
        '[ext_resource type="Script" path="res://systems/unit_system/voiced_line.gd" id="1"]']
    if audio: head.append('[ext_resource type="AudioStream" path="%s" id="2"]' % audio)
    body = ['', '[resource]', 'script = ExtResource("1")'] + (['audio = ExtResource("2")'] if audio else []) + [
        'seconds = PackedFloat32Array(%s)' % ', '.join('%.3f' % k[0] for k in keys),
        'shapes = PackedStringArray(%s)' % ', '.join('"%s"' % k[1] for k in keys),
        'weights = PackedFloat32Array(%s)' % ', '.join('%.2f' % k[2] for k in keys), '']
    open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(head + body))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ('wav', 'text', 'out'): parser.add_argument(name)
    parser.add_argument('--audio', help='res:// path of the recording, stored in the line')
    parser.add_argument('--language', default='en-US')
    a = parser.parse_args()
    keys, words, missed = bake(a.wav, a.text, a.language)
    assert keys, 'no word of the line was heard in the recording'
    write(keys, a.out, a.audio)
    print('%d mouth keys, %d words, spelled out: %s' % (len(keys), len(words), ' '.join(missed) or 'none'))
