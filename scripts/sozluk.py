#!/usr/bin/env python3
"""Taranan yazıyı düzeltmede kullanılan Türkçe sözcük listesini (sozcukler-tr.txt) ve ek listesini (ekler-tr.txt) ve
I ile yazılan yabancı adları (noktasiz-adlar.txt) oluşturur.

Kaynaklar: Türkçe Vikipedi (CC BY-SA 4.0) ve hermitdave/FrequencyWords altyazı sayımları (CC BY-SA 4.0).
Kullanım: sozluk.py <açılmış trwiki pages-articles.xml> <tr_full.txt> <sozcukler-tr.txt> <ekler-tr.txt> <noktasiz-adlar.txt>
          sozluk.py <sozcukler-tr.txt> <ekler-tr.txt>   (yalnızca ekler)
"""
import collections, html, math, re, sys

LETTERS = "abcçdefgğhıijklmnoöprsştuüvyzâîûqwxéáäöëèêñóôåøíúàãčžšćřýăâțș"
WORD = re.compile(r"[^\W\d_]+")
LIMIT = 500_000


def lower(text):
    return text.replace("I", "ı").replace("İ", "i").lower()


def wiki(path):
    """Sözcük sayıları. Büyük I'nin hangi harf olduğu bilinmediğinden tümü büyük yazılanlar atlanır."""
    counts = collections.Counter()
    foreign, dotted = collections.Counter(), collections.Counter()
    with open(path, encoding="utf-8", errors="ignore") as file:
        for line in file:
            if "<text" in line:
                line = line.split(">", 1)[-1]
            elif line.lstrip().startswith("<") and not line.lstrip().startswith("&lt;"):
                continue
            if line.startswith(("{", "|", "!", "}", "[[Kategori", "[[Dosya")):
                continue
            line = html.unescape(html.unescape(line))
            line = re.sub(r"<ref[^>]*/>|<ref.*?</ref>|<[^>]*>|https?://\S+|\{\{.*?\}\}", " ", line)
            line = re.sub(r"\[\[[^\]|]*\|", " ", line)
            if len(line) < 80:
                continue
            for word in WORD.findall(line):
                if len(word) > 1 and word.isupper():
                    continue
                if word[0] == "I" and len(word) > 1:
                    # "Irmak" da "Ivan" da olabilir; küçük harfli geçişleri sayılır.
                    foreign["i" + word[1:].lower()] += 1
                    continue
                if word[0] == "İ":
                    dotted[lower(word)] += 1
                counts[lower(word)] += 1
    names = {word for word, count in foreign.items() if count >= 5 and count > 2 * dotted[word] and all(letter in LETTERS for letter in word)}
    return counts, names


def subtitles(path):
    counts = collections.Counter()
    with open(path, encoding="utf-8") as file:
        for line in file:
            word, _, count = line.strip().rpartition(" ")
            if WORD.fullmatch(word):
                counts[word] += int(count)
    return counts


VOWELS = {"a": "a", "ı": "a", "â": "e", "o": "o", "u": "o", "e": "e", "i": "e", "î": "e", "ö": "ö", "ü": "ö", "û": "ö"}


def shape(stem):
    """Kökün hangi ekleri alabileceği: son ünlüsü ve ünlüyle bitip bitmediği ("a+", "e-" gibi)."""
    last = next((VOWELS[letter] for letter in reversed(stem) if letter in VOWELS), "x")
    return last + ("+" if stem[-1] in VOWELS else "-")


def suffixes(words_path, path):
    """Listede olmayan ekli sözcükler için: bir ekin, kökün sıklığını ortalama ne kadar azalttığı."""
    words = {}
    for line in open(words_path, encoding="utf-8"):
        word, _, level = line.rstrip("\n").rpartition(" ")
        words[word] = (ord(level) - 48) / 1.5
    shapes = {word: shape(word) for word, score in words.items() if len(word) >= 3 and score >= 5.5}
    totals = collections.Counter(shapes.values())
    shares, counts = collections.Counter(), collections.Counter()
    for word, score in words.items():
        if score < 5.3:
            continue
        for index in range(max(3, len(word) - 10), len(word)):
            stem = word[:index]
            if stem in shapes:
                key = shapes[stem], word[index:]
                shares[key] += min(1, 2 ** (score - words[stem]))
                counts[key] += 1
    with open(path, "w", encoding="utf-8", newline="\n") as file:
        for (kind, suffix), count in sorted(counts.items()):
            if count >= 25:
                file.write(f"{kind}{suffix} {math.log2(shares[kind, suffix] / totals[kind]):.1f}\n")


def main():
    if len(sys.argv) == 3:
        return suffixes(*sys.argv[1:])
    (a, names), b = wiki(sys.argv[1]), subtitles(sys.argv[2])
    totals = sum(a.values()), sum(b.values())
    print("vikipedi", len(a), totals[0], "altyazı", len(b), totals[1])
    scores = {}
    for word in a.keys() | b.keys():
        if not 2 <= len(word) <= 30 or a[word] + b[word] < 4 or any(letter not in LETTERS for letter in word):
            continue
        # Kitap dili ikisinin arasındadır; milyonda geçiş sayısının ortalaması.
        scores[word] = (a[word] / totals[0] + b[word] / totals[1]) / 2 * 1e6
    kept = sorted(scores, key=lambda word: (-scores[word], word))[:LIMIT]
    with open(sys.argv[3], "w", encoding="utf-8", newline="\n") as file:
        # Telefonda açılmadan, ikili aramayla okunur; bu yüzden bayt sırasında. Harf: sıklığın logaritması.
        for word in sorted(kept, key=lambda word: word.encode()):
            level = max(0, min(50, round(math.log2(scores[word] * 1000 + 1) * 1.5)))
            file.write(f"{word} {chr(48 + level)}\n")
    print("yazılan", len(kept), "en seyrek", scores[kept[-1]])
    suffixes(sys.argv[3], sys.argv[4])
    # "Ivan" gibi, noktasız I ile yazılan yabancı adlar. "Irmak" gibi Türkçe sözcüklerin ı'lı yazılışı daha sıktır.
    names = sorted(name for name in names if a["ı" + name[1:]] + b["ı" + name[1:]] <= b[name] + 5)
    with open(sys.argv[5], "w", encoding="utf-8", newline="\n") as file:
        file.writelines(f"{name}\n" for name in names)
    print("yabancı", len(names), [n for n in "ivan ian isaac isabelle ingrid irene iris ibrahim istanbul ihsan iki irmak isparta ishak".split() if n in names])


main()
