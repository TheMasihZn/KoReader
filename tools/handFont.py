#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The font of UniOS: neat handwriting, as one writes mathematics by hand (masih, 2026-12-27), Latin, Greek, mathematics and Persian.

A letter is the way of the pen, never an outline: moves (M) and curves (C) of its middle line. The pen is round, so its width
makes the weights, and the same strokes can be written by an animation. Units: the line is y = 0, y grows downwards, small letters
are 50 high. Persian letters meet at x = 0 and x = their width, at the height JOIN.

    pip install fonttools skia-pathops
    python3 tools/handFont.py                writes resources/icons/UniOSHand-Regular.ttf and -Bold.ttf
    python3 tools/handFont.py --check        stops when those files do not hold what is drawn here
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UNIT = 10.2       # font units per unit of the drawing; 1000 to the em
PENS = {"Regular": 8.2, "Bold": 12.4}
SIDE = 9.0        # free space beside a letter, from the middle of the pen
SLANT = 0.07      # Latin letters lean to the right; Persian ones and signs stand
JOIN = -4


def stem(x, top, foot=0):
    return f"M {x} {top} C {x + 0.4} {top * 0.66 + foot * 0.34:g} {x - 0.4} {top * 0.33 + foot * 0.67:g} {x} {foot}"


def bar(x1, x2, y):
    third = (x2 - x1) / 3
    return f"M {x1} {y + 0.4:g} C {x1 + third:g} {y - 0.4:g} {x2 - third:g} {y - 0.4:g} {x2} {y}"


def line(x1, y1, x2, y2):
    return f"M {x1} {y1} C {x1 + (x2 - x1) / 3:g} {y1 + (y2 - y1) / 3:g} {x1 + (x2 - x1) * 2 / 3:g} {y1 + (y2 - y1) * 2 / 3:g} {x2} {y2}"


def dot(x, y):
    """A small turn of the pen, so that a dot is a little wider than a line."""
    return f"M {x + 1.4:g} {y} C {x + 1.4:g} {y + 1.9:g} {x - 1.4:g} {y + 1.9:g} {x - 1.4:g} {y} C {x - 1.4:g} {y - 1.9:g} {x + 1.4:g} {y - 1.9:g} {x + 1.4:g} {y}"


BOWL = "M 36 -42 C 30 -50 20 -51 13 -47 C 3 -41 0 -30 0 -22 C 0 -8 6 1 15 1 C 25 1 33 -8 36 -22"
BELLY = "M 0 -26 C 3 -42 12 -51 21 -50 C 32 -49 37 -38 37 -26 C 37 -10 29 1 18 1 C 9 1 3 -6 0 -14"
ARCH = "M 0 -27 C 5 -42 14 -51 23 -50 C 33 -49 35 -40 35 -30 C 35 -19 35 -9 35 0"

# character: (width, strokes)
LATIN = {
    "a": (43, [BOWL, "M 36 -50 C 35 -32 34 -18 35 -10 C 36 -2 40 1 44 -3"]),
    "b": (37, [stem(0, -84), BELLY]),
    "c": (34, ["M 33 -42 C 28 -50 19 -52 12 -48 C 4 -44 0 -34 0 -24 C 0 -9 8 1 18 1 C 25 1 31 -3 35 -9"]),
    "d": (43, [BOWL, "M 36 -84 C 36 -50 35 -25 35 -10 C 36 -2 40 1 44 -3"]),
    "e": (36, ["M 1 -27 C 12 -25 25 -26 35 -30 C 36 -43 28 -51 19 -50 C 7 -49 0 -37 0 -24 C 0 -9 8 1 19 1 C 27 1 33 -3 37 -9"]),
    "f": (28, ["M 32 -78 C 28 -85 19 -86 15 -79 C 11 -71 12 -40 12 0", bar(0, 28, -48)]),
    "g": (36, [BOWL, "M 36 -50 C 36 -30 36 -5 36 10 C 36 24 27 30 17 29 C 10 28 5 25 2 20"]),
    "h": (35, [stem(0, -84), ARCH]),
    "i": (13, ["M 2 -50 C 1 -37 0 -23 1 -12 C 2 -2 7 1 14 -4", dot(3, -70)]),
    "j": (14, ["M 14 -50 C 14 -25 14 0 14 12 C 14 24 7 30 -3 27", dot(14, -70)]),
    "k": (32, [stem(0, -84), "M 31 -49 C 22 -39 11 -30 1 -24 C 12 -18 23 -9 33 1"]),
    "l": (13, ["M 2 -84 C 1 -60 0 -35 1 -13 C 2 -2 7 2 14 -4"]),
    "m": (61, [stem(0, -50), "M 0 -27 C 4 -42 12 -51 20 -50 C 29 -49 30 -40 30 -30 C 30 -19 30 -9 30 0",
               "M 30 -27 C 34 -42 42 -51 50 -50 C 59 -49 61 -40 61 -30 C 61 -19 61 -9 61 0"]),
    "n": (35, [stem(0, -50), ARCH]),
    "o": (39, ["M 19 -50 C 7 -50 0 -38 0 -24 C 0 -10 8 1 19 1 C 31 1 39 -10 39 -25 C 39 -39 32 -50 19 -50"]),
    "p": (37, [stem(0, -50, 29), BELLY]),
    "q": (36, [BOWL, stem(36, -50, 29)]),
    "r": (24, [stem(0, -50), "M 0 -28 C 4 -42 13 -51 25 -49"]),
    "s": (31, ["M 29 -43 C 24 -51 14 -52 8 -48 C 0 -43 1 -33 9 -29 C 16 -25 26 -25 30 -17 C 33 -8 26 0 16 1 C 9 1 3 -2 0 -8"]),
    "t": (29, ["M 13 -70 C 12 -48 11 -26 12 -13 C 13 -1 22 3 31 -6", bar(0, 29, -48)]),
    "u": (42, ["M 0 -50 C 0 -38 -1 -26 0 -17 C 1 -4 8 1 15 1 C 25 1 32 -9 34 -23", "M 34 -50 C 34 -33 33 -18 34 -10 C 35 -2 39 1 43 -3"]),
    "v": (34, ["M 0 -50 C 5 -32 11 -15 17 0 C 23 -16 29 -33 34 -50"]),
    "w": (54, ["M 0 -50 C 3 -32 8 -15 13 0 C 18 -14 23 -28 27 -41 C 31 -28 36 -14 41 0 C 46 -16 51 -33 54 -50"]),
    "x": (34, [line(1, -50, 34, 0), line(33, -50, 0, 0)]),
    "y": (34, ["M 0 -50 C 0 -38 -1 -26 0 -18 C 1 -6 8 0 15 0 C 25 0 32 -9 34 -22", "M 34 -50 C 34 -30 34 -5 34 10 C 34 24 25 30 15 29 C 8 28 4 25 1 20"]),
    "z": (34, ["M 1 -49.5 C 12 -50 22 -50 33 -49.5 C 22 -33 11 -17 0 -0.5 C 12 -1 23 -1 35 -0.5"]),

    "A": (56, ["M 0 0 C 10 -26 20 -52 28 -77 C 36 -52 46 -26 56 0", bar(10, 46, -26)]),
    "B": (44, [stem(0, -76), "M 0 -75 C 14 -78 38 -78 38 -59 C 38 -46 24 -41 4 -41 C 26 -42 45 -38 45 -21 C 45 -2 20 0 0 -1"]),
    "C": (52, ["M 51 -62 C 45 -73 36 -78 27 -77 C 9 -76 0 -57 0 -37 C 0 -14 12 1 29 1 C 40 1 48 -5 53 -14"]),
    "D": (52, [stem(0, -76), "M 0 -75 C 32 -80 53 -64 53 -39 C 53 -12 32 2 0 -1"]),
    "E": (42, [stem(0, -76), bar(0, 41, -76), bar(0, 35, -40), bar(0, 43, -0.5)]),
    "F": (40, [stem(0, -76), bar(0, 41, -76), bar(0, 34, -39)]),
    "G": (56, ["M 52 -62 C 46 -73 37 -78 27 -77 C 9 -76 0 -57 0 -37 C 0 -14 12 1 29 1 C 46 1 55 -12 55 -34 C 47 -34.5 40 -34.5 32 -34"]),
    "H": (50, [stem(0, -76), stem(50, -76), bar(0, 50, -40)]),
    "I": (26, [stem(13, -76), bar(0, 26, -76), bar(0, 26, -0.5)]),
    "J": (32, ["M 32 -76 C 32 -50 32 -35 32 -20 C 32 -6 25 1 15 1 C 7 1 2 -4 0 -12"]),
    "K": (46, [stem(0, -76), "M 43 -76 C 30 -60 15 -47 1 -37 C 17 -27 32 -13 47 0"]),
    "L": (40, ["M 0 -76 C 0 -50 -0.5 -25 0 -0.5 C 14 -1 27 -1 41 -0.5"]),
    "M": (64, ["M 0 0 C 2 -25 4 -51 6 -76 C 15 -56 24 -36 32 -17 C 41 -36 50 -56 58 -76 C 60 -51 62 -25 64 0"]),
    "N": (50, ["M 0 0 C 0.4 -25 0 -51 0 -76 C 17 -51 33 -25 50 0 C 50.4 -25 50 -51 50 -76"]),
    "O": (60, ["M 30 -77 C 11 -77 0 -59 0 -38 C 0 -16 12 1 30 1 C 48 1 60 -17 60 -39 C 60 -61 49 -77 30 -77"]),
    "P": (42, [stem(0, -76), "M 0 -75 C 18 -79 43 -77 43 -55 C 43 -36 20 -32 0 -34"]),
    "Q": (60, ["M 30 -77 C 11 -77 0 -59 0 -38 C 0 -16 12 1 30 1 C 48 1 60 -17 60 -39 C 60 -61 49 -77 30 -77", line(38, -18, 61, 6)]),
    "R": (46, [stem(0, -76), "M 0 -75 C 18 -79 42 -77 42 -56 C 42 -39 20 -35 1 -36 C 18 -32 32 -16 47 0"]),
    "S": (45, ["M 42 -64 C 37 -74 28 -78 20 -77 C 8 -76 1 -68 2 -58 C 4 -38 42 -44 45 -21 C 46 -6 34 1 21 1 C 11 1 3 -5 0 -14"]),
    "T": (52, [stem(26, -76), bar(0, 52, -76)]),
    "U": (50, ["M 0 -76 C 0 -60 -1 -45 0 -28 C 1 -9 11 1 25 1 C 40 1 49 -9 50 -28 C 51 -45 50 -60 50 -76"]),
    "V": (54, ["M 0 -76 C 8 -51 17 -25 27 0 C 37 -25 46 -51 54 -76"]),
    "W": (80, ["M 0 -76 C 6 -51 13 -25 20 0 C 27 -20 34 -41 40 -61 C 46 -41 53 -20 60 0 C 67 -25 74 -51 80 -76"]),
    "X": (50, [line(1, -76, 50, 0), line(49, -76, 0, 0)]),
    "Y": (50, ["M 0 -76 C 8 -62 17 -49 25 -36 C 33 -49 42 -62 50 -76", stem(25, -36)]),
    "Z": (50, ["M 2 -76 C 17 -76.5 33 -76.5 48 -76 C 32 -51 16 -25 0 -0.5 C 17 -1 34 -1 51 -0.5"]),
    "ı": (13, ["M 2 -50 C 1 -37 0 -23 1 -12 C 2 -2 7 1 14 -4"]),
    "ß": (40, ["M 0 0 C 0 -30 -2 -84 18 -84 C 38 -84 36 -58 18 -50 C 30 -46 42 -36 40 -20 C 38 -3 26 3 13 0"]),

    "α": (46, ["M 45 -50 C 39 -28 30 1 15 1 C 5 1 0 -10 0 -23 C 0 -38 7 -50 17 -50 C 32 -50 33 -10 47 0"]),
    "β": (40, ["M 0 29 C 0 -10 -1 -45 3 -64 C 8 -84 36 -84 36 -65 C 36 -52 26 -46 13 -45 C 30 -45 41 -38 40 -22 C 39 -6 28 2 17 1 C 10 1 4 -3 1 -9"]),
    "γ": (40, ["M 0 -44 C 7 -54 14 -48 18 -30 C 22 -12 24 10 20 24 C 17 32 11 29 13 20 C 18 -2 31 -26 40 -50"]),
    "δ": (38, ["M 34 -74 C 26 -84 9 -82 11 -69 C 13 -57 38 -48 38 -24 C 38 -9 30 1 19 1 C 7 1 0 -9 0 -22 C 0 -37 10 -48 23 -48"]),
    "ε": (32, ["M 31 -44 C 24 -52 5 -53 4 -39 C 4 -29 14 -27 23 -27 C 12 -27 0 -24 0 -13 C 1 3 25 4 33 -7"]),
    "θ": (38, ["M 20 -84 C 6 -84 0 -62 0 -41 C 0 -18 7 1 18 1 C 32 1 38 -21 38 -43 C 38 -65 32 -84 20 -84", bar(1, 37, -42)]),
    "λ": (38, ["M 0 -79 C 9 -84 14 -76 17 -64 C 23 -42 28 -10 40 0", line(20, -48, 0, 0)]),
    "μ": (42, ["M 0 -50 C 0 -25 0 5 -2 29", "M 0 -20 C 1 -4 8 1 15 1 C 25 1 32 -9 34 -23", "M 34 -50 C 34 -33 33 -18 34 -10 C 35 -2 39 1 43 -3"]),
    "π": (46, ["M 0 -42 C 6 -51 14 -49 24 -49 C 32 -49 40 -49 47 -50", "M 14 -49 C 13 -30 11 -13 5 0", "M 34 -49 C 32 -30 31 -14 33 -6 C 35 1 40 1 45 -4"]),
    "ρ": (39, ["M 0 29 C 1 10 0 -8 1 -24 C 2 -40 10 -50 21 -50 C 33 -50 39 -39 39 -25 C 39 -10 31 1 20 1 C 10 1 4 -6 1 -14"]),
    "σ": (46, ["M 46 -50 C 38 -50 28 -50 19 -50 C 7 -50 0 -38 0 -24 C 0 -10 8 1 19 1 C 31 1 38 -10 38 -24 C 38 -36 33 -46 25 -50"]),
    "τ": (36, ["M 0 -42 C 6 -51 12 -49 20 -49 C 26 -49 31 -49 37 -50", "M 18 -49 C 16 -32 14 -16 17 -6 C 19 1 25 1 30 -4"]),
    "φ": (50, ["M 15 -49 C 5 -45 0 -35 0 -24 C 0 -8 10 1 24 1 C 40 1 50 -10 50 -26 C 50 -40 44 -50 35 -50 C 27 -50 25 -42 25 -30 C 25 -10 25 10 24 29"]),
    "ψ": (50, ["M 0 -50 C 6 -44 2 -26 6 -14 C 10 -2 20 1 25 1 C 40 1 49 -18 48 -50", stem(25, -66, 29)]),
    "ω": (54, ["M 11 -49 C 3 -42 0 -31 0 -20 C 0 -7 5 1 13 1 C 22 1 27 -9 27 -26 C 27 -9 32 1 41 1 C 49 1 54 -7 54 -20 C 54 -31 51 -42 43 -49"]),
    "Γ": (40, ["M 0 0 C 0.5 -25 0 -51 0 -76 C 14 -76.5 27 -76.5 41 -76"]),
    "Θ": (60, ["M 30 -77 C 11 -77 0 -59 0 -38 C 0 -16 12 1 30 1 C 48 1 60 -17 60 -39 C 60 -61 49 -77 30 -77", bar(16, 44, -38)]),
    "Λ": (54, ["M 0 0 C 10 -26 19 -52 27 -77 C 35 -52 44 -26 54 0"]),
    "Π": (52, ["M 0 0 C 0.5 -25 0 -51 0 -76 C 17 -76.5 35 -76.5 52 -76 C 52.5 -51 52 -25 52 0"]),
    "Σ": (46, ["M 45 -76 C 30 -76.5 15 -76.5 1 -76 C 10 -63 19 -51 27 -39 C 18 -26 9 -13 0 -0.5 C 15 -1 31 -1 47 -0.5"]),
    "Φ": (60, ["M 30 -61 C 12 -61 0 -52 0 -38 C 0 -24 12 -15 30 -15 C 48 -15 60 -24 60 -38 C 60 -52 48 -61 30 -61", stem(30, -77, 1)]),
    "Ψ": (60, ["M 0 -74 C 5 -66 1 -50 5 -40 C 10 -28 22 -26 30 -26 C 38 -26 50 -28 55 -40 C 59 -50 55 -66 60 -74", stem(30, -77, 0)]),
    "Ω": (60, ["M 0 -0.5 C 7 -1 14 -1 21 -1 C 9 -12 1 -26 1 -43 C 1 -63 13 -77 30 -77 C 47 -77 59 -63 59 -43 C 59 -26 51 -12 39 -1 C 46 -1 53 -1 60 -0.5"]),
}
LOOK_ALIKE = {"Α": "A", "Β": "B", "Ε": "E", "Ζ": "Z", "Η": "H", "Ι": "I", "Κ": "K", "Μ": "M", "Ν": "N", "Ο": "O", "Ρ": "P", "Τ": "T", "Υ": "Y", "Χ": "X", "ο": "o", "µ": "μ"}

# signs and figures; all figures are equally wide, so that columns of numbers stand
SIGNS = {
    "0": (42, ["M 22 -76 C 7 -77 0 -58 0 -37 C 0 -15 7 1 21 1 C 35 1 42 -18 42 -39 C 42 -60 36 -76 21 -76"]),
    "1": (42, ["M 7 -60 C 14 -64 20 -70 25 -76 C 25.5 -51 25 -25 25 0"]),
    "2": (42, ["M 3 -59 C 4 -70 12 -77 22 -77 C 33 -77 40 -69 39 -58 C 37 -38 14 -20 1 -0.5 C 15 -1 28 -1 42 -0.5"]),
    "3": (42, ["M 3 -67 C 8 -74 15 -77 22 -77 C 32 -77 38 -70 37 -60 C 36 -48 26 -43 15 -42 C 29 -43 41 -36 41 -21 C 41 -7 31 1 19 1 C 11 1 4 -3 0 -10"]),
    "4": (42, ["M 28 -76 C 21 -57 11 -39 0 -22 C 14 -22.5 28 -22.5 43 -22", stem(32, -46)]),
    "5": (42, ["M 38 -76 C 28 -76.5 18 -76.5 8 -76 C 7 -65 6 -54 4 -43 C 10 -48 15 -49 21 -49 C 33 -49 41 -39 41 -25 C 41 -9 31 1 18 1 C 11 1 4 -2 0 -9"]),
    "6": (42, ["M 34 -76 C 16 -68 0 -48 0 -25 C 0 -9 8 1 21 1 C 34 1 42 -8 42 -22 C 42 -36 34 -45 22 -45 C 12 -45 4 -39 1 -29"]),
    "7": (42, ["M 0 -76 C 14 -76.5 28 -76.5 41 -76 C 30 -52 20 -26 13 0"]),
    "8": (42, ["M 21 -42 C 10 -46 3 -52 3 -61 C 3 -71 11 -77 21 -77 C 31 -77 39 -71 39 -61 C 39 -52 32 -46 21 -42 C 8 -37 0 -30 0 -19 C 0 -7 9 1 21 1 C 33 1 42 -7 42 -19 C 42 -30 34 -37 21 -42"]),
    "9": (42, ["M 41 -48 C 38 -37 30 -31 21 -31 C 8 -31 0 -40 0 -53 C 0 -68 9 -77 21 -77 C 34 -77 42 -67 42 -52 C 42 -28 28 -8 9 0"]),
    ".": (4, [dot(2, -1)]), ",": (6, ["M 5 -2 C 6 4 4 9 0 14"]), ":": (4, [dot(2, -1), dot(2, -38)]),
    ";": (6, ["M 5 -2 C 6 4 4 9 0 14", dot(4, -38)]), "…": (52, [dot(2, -1), dot(26, -1), dot(50, -1)]),
    "!": (4, ["M 3 -76 C 3 -58 2 -40 2 -22", dot(2, -1)]), "?": (34, ["M 0 -62 C 3 -72 9 -77 17 -77 C 27 -77 34 -70 34 -60 C 34 -44 15 -42 15 -22", dot(15, -1)]),
    "'": (3, [line(2, -78, 1, -58)]), '"': (18, [line(2, -78, 1, -58), line(17, -78, 16, -58)]),
    "‘": (6, ["M 6 -78 C 2 -73 0 -68 1 -61"]), "’": (6, ["M 5 -78 C 6 -71 4 -65 0 -60"]),
    "“": (22, ["M 6 -78 C 2 -73 0 -68 1 -61", "M 22 -78 C 18 -73 16 -68 17 -61"]), "”": (22, ["M 5 -78 C 6 -71 4 -65 0 -60", "M 21 -78 C 22 -71 20 -65 16 -60"]),
    "(": (18, ["M 18 -86 C 3 -66 -3 -48 -1 -28 C 0 -10 7 5 18 17"]), ")": (18, ["M 0 -86 C 15 -66 21 -48 19 -28 C 18 -10 11 5 0 17"]),
    "[": (16, ["M 17 -85 C 11 -85.5 6 -85.5 0 -85 C 0.5 -51 0 -17 0 16 C 6 15.5 11 15.5 17 16"]), "]": (16, ["M 0 -85 C 6 -85.5 11 -85.5 17 -85 C 17.5 -51 17 -17 17 16 C 11 15.5 6 15.5 0 16"]),
    "{": (22, ["M 22 -86 C 5 -87 14 -64 12 -50 C 11 -39 7 -35 0 -34 C 7 -33 11 -29 12 -18 C 14 -4 5 18 22 17"]), "}": (22, ["M 0 -86 C 17 -87 8 -64 10 -50 C 11 -39 15 -35 22 -34 C 15 -33 11 -29 10 -18 C 8 -4 17 18 0 17"]),
    "/": (34, [line(34, -84, 0, 10)]), "\\": (34, [line(0, -84, 34, 10)]), "|": (2, [stem(1, -88, 18)]), "_": (44, [bar(0, 44, 12)]),
    "-": (24, [bar(0, 24, -28)]), "–": (40, [bar(0, 40, -28)]), "—": (68, [bar(0, 68, -28)]), "\u2011": (24, [bar(0, 24, -28)]),
    "+": (44, [bar(0, 44, -34), stem(22, -56, -12)]), "−": (44, [bar(0, 44, -34)]), "±": (44, [bar(0, 44, -42), stem(22, -62, -22), bar(0, 44, -6)]),
    "×": (34, [line(0, -51, 34, -17), line(34, -51, 0, -17)]), "÷": (44, [bar(0, 44, -34), dot(22, -54), dot(22, -14)]), "·": (4, [dot(2, -30)]), "•": (12, ["M 6 -34 C 2 -34 2 -28 6 -28 C 10 -28 10 -34 6 -34"]),
    # the middle of = is as high as the middle of 0 (masih, 2026-12-27)
    "=": (44, [bar(0, 44, -48), bar(0, 44, -28)]), "≠": (44, [bar(0, 44, -48), bar(0, 44, -28), line(32, -66, 12, -10)]),
    "≈": (44, ["M 0 -40 C 8 -52 16 -50 22 -45 C 28 -40 36 -39 44 -50", "M 0 -18 C 8 -30 16 -28 22 -23 C 28 -18 36 -17 44 -28"]), "~": (44, ["M 0 -29 C 8 -41 16 -39 22 -34 C 28 -29 36 -28 44 -39"]),
    "≡": (44, [bar(0, 44, -52), bar(0, 44, -34), bar(0, 44, -16)]), "∝": (52, ["M 52 -52 C 40 -52 32 -12 14 -12 C 5 -12 0 -21 0 -32 C 0 -43 5 -52 14 -52 C 32 -52 40 -12 52 -12"]),
    "<": (38, ["M 38 -58 C 25 -50 13 -42 0 -34 C 13 -26 25 -18 38 -10"]), ">": (38, ["M 0 -58 C 13 -50 25 -42 38 -34 C 25 -26 13 -18 0 -10"]),
    "≤": (38, ["M 38 -66 C 25 -58 13 -51 0 -44 C 13 -37 25 -30 38 -22", bar(0, 38, -4)]), "≥": (38, ["M 0 -66 C 13 -58 25 -51 38 -44 C 25 -37 13 -30 0 -22", bar(0, 38, -4)]),
    # each loop is as large as one t (masih, 2026-12-27)
    "∞": (124, ["M 62 -35 C 75 -56 87 -70 100 -70 C 115 -70 124 -54 124 -35 C 124 -15 115 0 100 0 C 87 0 75 -14 62 -35 C 49 -56 37 -70 24 -70 C 9 -70 0 -54 0 -35 C 0 -15 9 0 24 0 C 37 0 49 -14 62 -35"]),
    "→": (62, [bar(0, 60, -34), "M 44 -49 C 48 -42 54 -37 62 -34 C 54 -31 48 -26 44 -19"]), "←": (62, [bar(2, 62, -34), "M 18 -49 C 14 -42 8 -37 0 -34 C 8 -31 14 -26 18 -19"]),
    "↔": (70, [bar(2, 68, -34), "M 54 -49 C 58 -42 63 -37 70 -34 C 63 -31 58 -26 54 -19", "M 16 -49 C 12 -42 7 -37 0 -34 C 7 -31 12 -26 16 -19"]),
    "↑": (30, [stem(15, -74, 0), "M 0 -58 C 7 -62 12 -68 15 -76 C 18 -68 23 -62 30 -58"]), "↓": (30, [stem(15, -76, -2), "M 0 -18 C 7 -14 12 -8 15 0 C 18 -8 23 -14 30 -18"]),
    "∴": (44, [dot(22, -56), dot(2, -14), dot(42, -14)]), "⇒": (62, [bar(0, 53, -43), bar(0, 53, -25), "M 42 -56 C 47 -46 54 -38 62 -34 C 54 -30 47 -22 42 -12"]), "⇔": (74, [bar(9, 65, -43), bar(9, 65, -25), "M 54 -56 C 59 -46 66 -38 74 -34 C 66 -30 59 -22 54 -12", "M 20 -56 C 15 -46 8 -38 0 -34 C 8 -30 15 -22 20 -12"]),
    "∂": (38, ["M 6 -66 C 12 -78 24 -80 31 -68 C 40 -50 38 1 16 1 C 5 1 0 -8 0 -20 C 0 -36 8 -46 19 -46 C 28 -46 34 -39 36 -30"]),
    "∫": (34, ["M 36 -88 C 32 -96 23 -95 21 -82 C 18 -58 18 -16 14 8 C 12 21 3 22 -1 14"]), "∆": (62, ["M 31 -77 C 21 -51 11 -25 0 -0.5 C 21 -1 41 -1 62 -0.5 C 51 -25 41 -51 31 -77"]),
    "∇": (62, ["M 0 -76 C 21 -76.5 41 -76.5 62 -76 C 51 -51 41 -25 31 0 C 21 -25 11 -51 0 -76"]), "√": (62, ["M 0 -32 C 4 -35 7 -37 11 -39 C 15 -26 19 -13 23 0 C 28 -29 32 -58 36 -87 C 45 -87.5 53 -87.5 62 -87"]),
    "∑": (54, ["M 53 -86 C 35 -86.5 18 -86.5 1 -86 C 12 -70 22 -54 32 -38 C 21 -21 11 -4 0 12.5 C 18 12 37 12 55 12.5"]), "∏": (58, [bar(0, 58, -86), stem(9, -86, 13), stem(49, -86, 13)]),
    "∈": (42, ["M 42 -60 C 15 -62 0 -51 0 -34 C 0 -17 15 -6 42 -8", bar(0, 38, -34)]), "∅": (50, ["M 25 -66 C 10 -66 0 -52 0 -34 C 0 -16 10 -2 25 -2 C 40 -2 50 -16 50 -34 C 50 -52 40 -66 25 -66", line(46, -74, 4, 6)]),
    "∩": (44, ["M 0 -4 C 0 -28 -2 -64 22 -64 C 46 -64 44 -28 44 -4"]), "∪": (44, ["M 0 -64 C 0 -40 -2 -4 22 -4 C 46 -4 44 -40 44 -64"]), "⊂": (44, ["M 44 -60 C 15 -62 0 -51 0 -34 C 0 -17 15 -6 44 -8"]),
    "∀": (54, ["M 0 -76 C 8 -51 17 -25 27 0 C 37 -25 46 -51 54 -76", bar(9, 45, -50)]), "∃": (40, ["M 0 -76 C 14 -76.5 27 -76.5 40 -76 C 40.5 -51 40 -25 40 -0.5 C 27 -1 14 -1 0 -0.5", bar(6, 40, -39)]), "¬": (44, ["M 0 -40 C 15 -40.5 29 -40.5 44 -40 C 44 -33 44 -26 44 -19"]),
    "∧": (44, ["M 0 -6 C 8 -24 15 -43 22 -62 C 29 -43 36 -24 44 -6"]), "∨": (44, ["M 0 -62 C 8 -43 15 -24 22 -6 C 29 -24 36 -43 44 -62"]),
    "°": (18, ["M 9 -80 C 3 -80 0 -76 0 -71 C 0 -66 3 -62 9 -62 C 15 -62 18 -66 18 -71 C 18 -76 15 -80 9 -80"]), "^": (30, ["M 0 -56 C 5 -64 10 -71 15 -78 C 20 -71 25 -64 30 -56"]), "`": (12, [line(0, -80, 11, -66)]), "´": (12, [line(11, -80, 0, -66)]),
    "*": (32, [stem(16, -78, -46), line(2, -70, 30, -54), line(30, -70, 2, -54)]), "#": (50, [line(19, -70, 11, -4), line(41, -70, 33, -4), bar(4, 50, -48), bar(0, 46, -25)]),
    "%": (62, ["M 15 -76 C 6 -76 0 -69 0 -59 C 0 -49 6 -42 15 -42 C 24 -42 30 -49 30 -59 C 30 -69 24 -76 15 -76", "M 47 -34 C 38 -34 32 -27 32 -17 C 32 -7 38 0 47 0 C 56 0 62 -7 62 -17 C 62 -27 56 -34 47 -34", line(52, -76, 10, 0)]),
    "&": (58, ["M 56 0 C 40 -16 14 -44 13 -60 C 12 -71 18 -77 26 -77 C 35 -77 40 -71 39 -62 C 37 -46 0 -43 0 -19 C 0 -6 9 1 21 1 C 38 1 50 -13 54 -33"]),
    "@": (76, ["M 52 -47 C 47 -54 38 -55 31 -50 C 21 -42 19 -18 31 -15 C 42 -13 51 -30 53 -50 C 50 -34 49 -16 59 -15 C 70 -14 76 -28 76 -40 C 76 -62 60 -76 39 -76 C 15 -76 0 -58 0 -33 C 0 -6 17 12 42 12 C 52 12 60 9 66 5"]),
    "$": (40, ["M 37 -60 C 33 -68 26 -71 19 -70 C 8 -69 2 -62 3 -54 C 5 -36 38 -40 40 -20 C 40 -7 30 -1 19 -1 C 10 -1 3 -6 0 -14", stem(20, -84, 13)]), "€": (50, ["M 50 -65 C 45 -73 39 -77 32 -77 C 17 -76 9 -58 9 -37 C 9 -15 18 1 33 1 C 40 1 46 -3 50 -10", bar(0, 38, -46), bar(0, 35, -29)]),
    "«": (36, ["M 17 -48 C 11 -41 6 -35 0 -28 C 6 -21 11 -15 17 -8", "M 36 -48 C 30 -41 25 -35 19 -28 C 25 -21 30 -15 36 -8"]), "»": (36, ["M 0 -48 C 6 -41 11 -35 17 -28 C 11 -21 6 -15 0 -8", "M 19 -48 C 25 -41 30 -35 36 -28 C 30 -21 25 -15 19 -8"]),
    "،": (6, ["M 0 1 C -1 -5 2 -10 6 -14"]), "؛": (6, ["M 0 -22 C -1 -28 2 -33 6 -37", dot(2, -1)]), "؟": (34, ["M 34 -62 C 31 -72 25 -77 17 -77 C 7 -77 0 -70 0 -60 C 0 -44 19 -42 19 -22", dot(19, -1)]),
    "ـ": (30, []),
    "۰": (42, ["M 21 -36 C 14 -36 12 -31 12 -27 C 12 -22 16 -19 21 -19 C 27 -19 30 -23 30 -28 C 30 -32 27 -36 21 -36"]),
    "۱": (42, ["M 15 -74 C 21 -55 25 -30 25 0"]), "۲": (42, ["M 6 -74 C 14 -55 17 -30 17 0", "M 8 -68 C 12 -52 34 -50 36 -72"]),
    "۳": (42, ["M 2 -74 C 10 -55 13 -30 13 0", "M 4 -68 C 7 -53 20 -52 21 -70 C 23 -52 38 -52 40 -72"]),
    "۴": (42, ["M 4 -74 C 11 -55 14 -30 14 0", "M 37 -71 C 28 -79 14 -72 15 -60 C 16 -48 28 -46 38 -50"]),
    "۵": (42, ["M 21 -74 C 14 -56 0 -34 0 -17 C 0 -3 15 -1 21 -14 C 27 -1 42 -3 42 -17 C 42 -34 29 -58 21 -74"]),
    "۶": (42, ["M 34 -70 C 24 -80 8 -74 9 -60 C 10 -48 24 -46 36 -50 C 22 -40 11 -22 7 0"]),
    "۷": (42, ["M 1 -74 C 10 -52 17 -26 21 0 C 25 -26 32 -52 41 -74"]), "۸": (42, ["M 1 0 C 10 -22 17 -48 21 -74 C 25 -48 32 -22 41 0"]),
    "۹": (42, ["M 32 -52 C 24 -46 9 -47 9 -60 C 9 -70 15 -76 22 -76 C 31 -76 33 -66 33 -54 C 33 -34 34 -16 37 0"]),
}
SIGNS["٪"] = (50, [line(46, -72, 4, 0), dot(12, -58), dot(38, -14)])
SAME = {"Δ": "∆", "\u00ad": "-", "⁄": "/", "∕": "/", "٫": ","}

# Persian: a body in its four forms (width, strokes) and the place for dots: above (x, y), below (x, y)
BOAT = "C 50 -2 28 -2 15 -4 C 2 -6 -1 -14 2 -27"
DISH = "C 53 5 47 22 25 22 C 5 22 -3 9 3 -9"
TOOTH = {"init": (20, ["M 19 -27 C 21 -12 19 -4 9 -4 C 6 -4 3 -4 0 -4"], (15, -44), (12, 15)),
         "medi": (30, ["M 30 -4 C 20 -4 16 -8 16 -25 C 16 -9 12 -4 0 -4"], (16, -42), (15, 15))}
BODY = {
    "ا": {"isol": (6, ["M 3 -76 C 2 -50 2 -25 3 -1"], (3, -90), (3, 16)), "fina": (18, ["M 18 -4 C 8 -4 4 -7 4 -16 C 4 -36 3 -56 3 -76"], (3, -90), (4, 16))},
    "ب": {"isol": (80, ["M 78 -27 C 81 -10 77 -3 63 -3 " + BOAT], (40, -30), (40, 15)), "fina": (90, ["M 90 -4 C 80 -3 70 -3 62 -3 " + BOAT], (42, -30), (42, 15)), **TOOTH},
    "ج": {"isol": (50, ["M 3 -36 C 13 -47 25 -39 50 -39 C 28 -35 3 -21 3 2 C 3 24 28 31 51 20"], (26, -58), (30, 1)),
          "fina": (62, ["M 62 -4 C 54 -4 48 -9 40 -17 C 30 -27 18 -40 5 -32", "M 42 -15 C 21 -13 3 -1 3 14 C 3 34 28 41 51 30"], (24, -52), (30, 13)),
          "init": (48, ["M 4 -33 C 15 -43 29 -33 48 -28 C 33 -22 24 -4 0 -4"], (25, -52), (24, 14)),
          "medi": (60, ["M 6 -33 C 18 -43 31 -28 39 -17 C 45 -8 51 -4 60 -4", "M 40 -16 C 29 -14 20 -4 0 -4"], (24, -52), (28, 14))},
    "د": {"isol": (30, ["M 13 -44 C 22 -32 33 -19 30 -9 C 27 -1 12 -1 0 -5"], (14, -62), None), "fina": (40, ["M 10 -44 C 11 -24 15 -5 40 -4", "M 25 -6 C 17 -1 8 -1 0 -4"], (10, -62), None)},
    "ر": {"isol": (24, ["M 22 -24 C 27 -6 22 14 0 23"], (20, -42), None), "fina": (36, ["M 36 -4 C 26 -4 22 -9 21 -21 C 25 -4 21 15 0 23"], (20, -40), None)},
    "س": {"isol": (86, ["M 85 -27 C 87 -10 83 -4 77 -4 C 69 -4 67 -11 67 -23 C 67 -10 63 -4 57 -4 C 50 -4 48 -10 48 -24 " + DISH], (66, -46), None),
          "fina": (98, ["M 98 -4 C 89 -4 85 -8 85 -26 C 85 -10 82 -4 77 -4 C 69 -4 67 -11 67 -23 C 67 -10 63 -4 57 -4 C 50 -4 48 -10 48 -24 " + DISH], (66, -46), None),
          "init": (54, ["M 53 -27 C 55 -10 51 -4 45 -4 C 37 -4 35 -11 35 -23 C 35 -10 31 -4 25 -4 C 17 -4 16 -11 16 -23 C 16 -9 12 -4 0 -4"], (34, -46), None),
          "medi": (66, ["M 66 -4 C 57 -4 53 -8 53 -26 C 53 -10 50 -4 45 -4 C 37 -4 35 -11 35 -23 C 35 -10 31 -4 25 -4 C 17 -4 16 -11 16 -23 C 16 -9 12 -4 0 -4"], (34, -46), None)},
    "ص": {"isol": (94, ["M 50 -6 C 58 -23 72 -36 84 -34 C 97 -31 95 -9 80 -5 C 70 -3 58 -4 51 -5 C 47 -8 47 -14 47 -22 " + DISH], (76, -52), None),
          "fina": (106, ["M 50 -6 C 58 -23 72 -36 84 -34 C 97 -31 95 -9 80 -5 C 70 -3 58 -4 51 -5 C 47 -8 47 -14 47 -22 " + DISH, "M 106 -4 C 96 -4 86 -4 78 -5"], (76, -52), None),
          "init": (68, ["M 22 -6 C 31 -23 45 -36 57 -34 C 70 -31 68 -9 53 -5 C 43 -3 31 -4 23 -5 C 18 -8 18 -14 18 -21 C 18 -9 13 -4 0 -4"], (50, -52), None),
          "medi": (80, ["M 22 -6 C 31 -23 45 -36 57 -34 C 70 -31 68 -9 53 -5 C 43 -3 31 -4 23 -5 C 18 -8 18 -14 18 -21 C 18 -9 13 -4 0 -4", "M 80 -4 C 70 -4 60 -4 51 -5"], (50, -52), None)},
    "ط": {"isol": (60, ["M 14 -6 C 23 -23 37 -36 49 -34 C 62 -31 60 -9 45 -5 C 32 -3 14 -3 0 -4", "M 15 -78 C 16 -52 15 -28 15 -7"], (44, -52), None),
          "fina": (72, ["M 14 -6 C 23 -23 37 -36 49 -34 C 62 -31 60 -9 45 -5 C 32 -3 14 -3 0 -4", "M 15 -78 C 16 -52 15 -28 15 -7", "M 72 -4 C 62 -4 52 -4 43 -5"], (44, -52), None)},
    "ع": {"isol": (46, ["M 41 -40 C 31 -51 14 -47 14 -35 C 14 -26 26 -24 39 -27 C 18 -22 2 -10 3 6 C 4 25 28 31 48 20"], (26, -62), None),
          "fina": (58, ["M 58 -4 C 45 -4 31 -14 21 -27 C 28 -34 41 -34 45 -28 C 40 -18 29 -10 16 -2 C 2 7 1 22 12 29 C 24 36 39 33 50 26"], (33, -50), None),
          "init": (42, ["M 40 -44 C 28 -56 8 -49 9 -35 C 10 -23 25 -21 39 -25 C 28 -18 19 -4 0 -4"], (24, -68), None),
          "medi": (52, ["M 52 -4 C 38 -4 23 -15 14 -28 C 21 -35 34 -35 38 -29 C 33 -17 19 -4 0 -4"], (26, -50), None)},
    "ف": {"isol": (87, ["M 84 -24 C 73 -23 66 -30 68 -39 C 71 -50 85 -48 86 -35 C 87 -17 83 -4 65 -3 " + BOAT], (77, -64), None),
          "fina": (96, ["M 96 -4 C 84 -3 72 -3 62 -3 " + BOAT, "M 74 -5 C 60 -12 58 -33 72 -34 C 86 -34 85 -14 74 -5"], (72, -52), None),
          "init": (31, ["M 28 -22 C 16 -21 9 -29 12 -38 C 16 -49 29 -46 30 -33 C 31 -15 22 -4 0 -4"], (21, -62), None),
          "medi": (42, ["M 42 -4 C 28 -4 14 -4 0 -4", "M 22 -5 C 8 -12 6 -33 20 -34 C 34 -34 33 -14 22 -5"], (20, -52), None)},
    "ق": {"isol": (52, ["M 48 -18 C 37 -17 31 -24 33 -33 C 36 -44 49 -42 51 -29 C 54 -5 51 22 25 22 C 5 22 -3 9 3 -9"], (42, -58), None),
          "fina": (66, ["M 66 -4 C 60 -4 55 -4 49 -4 C 36 -5 30 -13 32 -22 C 35 -33 48 -30 50 -18 C 53 4 50 24 25 24 C 5 24 -3 11 3 -7"], (42, -48), None)},
    "ک": {"isol": (72, ["M 74 -74 C 60 -66 45 -59 32 -51 C 44 -39 64 -27 64 -13 C 64 -3 44 -3 34 -3 C 28 -3 20 -3 15 -4 C 2 -6 -1 -14 2 -27"], (54, -84), None),
          "fina": (82, ["M 76 -74 C 62 -66 47 -59 34 -51 C 45 -39 54 -25 58 -15 C 61 -7 69 -4 82 -4", "M 60 -11 C 56 -3 34 -3 15 -4 C 2 -6 -1 -14 2 -27"], (56, -84), None),
          "init": (40, ["M 49 -74 C 35 -66 20 -59 7 -51 C 19 -39 38 -27 38 -15 C 38 -5 20 -4 0 -4"], (29, -84), None),
          "medi": (54, ["M 49 -74 C 35 -66 20 -59 7 -51 C 18 -39 28 -24 32 -14 C 36 -6 43 -4 54 -4", "M 34 -10 C 28 -4 14 -4 0 -4"], (29, -84), None)},
    "ل": {"isol": (48, ["M 46 -78 C 46 -50 48 -20 47 -5 C 45 15 36 22 24 22 C 5 22 -3 8 3 -11"], (24, -30), None),
          "fina": (58, ["M 46 -78 C 46 -50 48 -20 47 -5 C 45 15 36 22 24 22 C 5 22 -3 8 3 -11", "M 58 -4 C 54 -4 50 -4 47 -6"], (24, -30), None),
          "init": (14, ["M 12 -78 C 12 -50 14 -20 12 -11 C 10 -4 5 -4 0 -4"], (12, -90), None),
          "medi": (26, ["M 12 -78 C 12 -56 13 -35 13 -15 C 13 -7 17 -4 26 -4", "M 13 -15 C 12 -6 8 -4 0 -4"], (12, -90), None)},
    "م": {"isol": (36, ["M 11 -9 C 9 -28 34 -34 35 -17 C 35 -3 20 -4 11 -9 C 1 -9 1 4 1 14 C 1 22 2 28 2 34"], (22, -44), None),
          "fina": (48, ["M 48 -4 C 40 -4 37 -7 33 -14 C 27 -28 11 -25 11 -12 C 13 -3 26 -3 36 -7", "M 11 -12 C 2 -9 1 8 2 34"], (22, -44), None),
          "init": (36, ["M 9 -5 C 7 -25 34 -32 35 -15 C 35 -2 18 -3 0 -4"], (22, -44), None),
          "medi": (44, ["M 44 -4 C 29 -4 14 -4 0 -4", "M 12 -4 C 8 -24 32 -30 33 -14 C 33 -8 31 -5 28 -4"], (22, -44), None)},
    "ن": {"isol": (50, ["M 48 -24 " + DISH], (25, -22), None), "fina": (62, ["M 62 -4 C 53 -4 49 -9 48 -22 " + DISH], (25, -22), None), **TOOTH},
    "و": {"isol": (36, ["M 32 -9 C 20 -8 13 -17 16 -26 C 20 -37 34 -34 35 -21 C 36 1 23 18 0 21"], (24, -52), None),
          "fina": (48, ["M 48 -4 C 36 -4 18 -4 15 -16 C 14 -30 33 -34 34 -17 C 35 3 21 19 0 21"], (24, -48), None)},
    "ه": {"isol": (36, ["M 17 -42 C 26 -31 38 -20 35 -10 C 32 1 4 3 1 -10 C 0 -19 10 -26 22 -32"], (17, -56), None),
          "fina": (42, ["M 42 -4 C 30 -4 25 -11 24 -31 C 12 -29 -1 -20 1 -10 C 4 2 22 -1 25 -16"], (20, -48), None),
          "init": (44, ["M 10 -40 C 30 -35 46 -23 43 -11 C 40 -2 24 -4 0 -4", "M 32 -4 C 17 -5 16 -22 29 -29"], (22, -56), None),
          "medi": (46, ["M 46 -4 C 32 -4 14 -4 14 -18 C 14 -31 32 -31 32 -17 C 32 -5 14 -2 14 10 C 14 22 31 21 30 9 C 29 -1 18 -4 0 -4"], (23, -44), None)},
    "ی": {"isol": (54, ["M 52 -32 C 47 -45 29 -44 27 -32 C 25 -20 43 -19 49 -7 C 55 9 40 22 23 22 C 5 22 -3 9 2 -7"], (38, -56), (26, 40)),
          "fina": (62, ["M 62 -4 C 50 -4 44 -16 35 -14 C 27 -11 35 -3 41 3 C 51 14 38 25 22 25 C 4 25 -3 13 2 -4"], (30, -34), (24, 42)), **TOOTH},
    "ء": {"isol": (28, ["M 24 -38 C 15 -45 4 -39 6 -30 C 8 -23 18 -23 25 -25 C 16 -20 8 -15 0 -9"], (14, -50), None)},
    "لا": {"isol": (48, ["M 46 -78 C 46 -52 48 -24 40 -12 C 33 -2 15 0 2 -5", "M 8 -76 C 12 -56 23 -32 40 -12"], (8, -90), None),
           "fina": (56, ["M 42 -78 C 42 -50 42 -22 44 -12 C 46 -5 50 -4 56 -4", "M 8 -76 C 12 -54 25 -31 43 -14 C 35 -2 15 0 2 -5"], (8, -90), None)},
}
BODY["ط"]["init"], BODY["ط"]["medi"] = BODY["ط"]["isol"], BODY["ط"]["fina"]
BODY["ق"]["init"], BODY["ق"]["medi"] = BODY["ف"]["init"], BODY["ف"]["medi"]
BODY["لآ"] = BODY["لا"]
TWO, THREE = 7.5, 8.5
HAMZA = "M 8 -14 C 0 -20 -10 -14 -8 -6 C -6 0 3 0 10 -2 C 4 2 -3 5 -11 8"
MADDA = "M -12 1 C -6 -8 2 6 12 -4"


def shift(path, x, y=0.0, slant=0.0):
    out, across = [], None
    for word in path.split():
        if word in "MC":
            out.append(word)
        elif across is None:
            across = float(word)
        else:
            down = float(word)
            out += [f"{across + x - down * slant:g}", f"{down + y:g}"]
            across = None
    return " ".join(out)


def dots(n, x, y, up):
    if n == 1:
        return [dot(x, y)]
    if n == 2:
        return [dot(x - TWO, y), dot(x + TWO, y)]
    far = y - 12 if up else y + 12
    return [dot(x - THREE, y), dot(x + THREE, y), dot(x, far)]


# letter: (body, dots above, dots below, sign above)
LETTERS = {
    "ا": ("ا", 0, 0, None), "آ": ("ا", 0, 0, MADDA), "أ": ("ا", 0, 0, HAMZA), "ب": ("ب", 0, 1, None), "پ": ("ب", 0, 3, None), "ت": ("ب", 2, 0, None),
    "ث": ("ب", 3, 0, None), "ج": ("ج", 0, 1, None), "چ": ("ج", 0, 3, None), "ح": ("ج", 0, 0, None), "خ": ("ج", 1, 0, None), "د": ("د", 0, 0, None),
    "ذ": ("د", 1, 0, None), "ر": ("ر", 0, 0, None), "ز": ("ر", 1, 0, None), "ژ": ("ر", 3, 0, None), "س": ("س", 0, 0, None), "ش": ("س", 3, 0, None),
    "ص": ("ص", 0, 0, None), "ض": ("ص", 1, 0, None), "ط": ("ط", 0, 0, None), "ظ": ("ط", 1, 0, None), "ع": ("ع", 0, 0, None), "غ": ("ع", 1, 0, None),
    "ف": ("ف", 1, 0, None), "ق": ("ق", 2, 0, None), "ک": ("ک", 0, 0, None), "گ": ("ک", 0, 0, "gaf"), "ل": ("ل", 0, 0, None), "م": ("م", 0, 0, None),
    "ن": ("ن", 1, 0, None), "و": ("و", 0, 0, None), "ؤ": ("و", 0, 0, HAMZA), "ه": ("ه", 0, 0, None), "ة": ("ه", 2, 0, None), "ۀ": ("ه", 0, 0, HAMZA),
    "ی": ("ی", 0, "ye", None), "ي": ("ی", 0, 2, None), "ى": ("ی", 0, 0, None), "ئ": ("ی", 0, 0, HAMZA), "ء": ("ء", 0, 0, None), "ك": ("ک", 0, 0, None),
    "إ": ("ا", 0, 0, "below"), "لا": ("لا", 0, 0, None), "لآ": ("لا", 0, 0, MADDA),
}
# signs over and under letters: drawn around x = 0, no width
MARKS = {
    "َ": [line(-8, -47, 8, -53)], "ِ": [line(-8, 17, 8, 11)], "ُ": ["M 6 -53 C 0 -53 -2 -60 3 -62 C 9 -62 7 -50 -5 -46"],
    "ّ": ["M -9 -56 C -9 -47 -1 -47 0 -55 C 1 -47 9 -48 9 -59"], "ْ": ["M 0 -60 C -7 -60 -7 -49 0 -49 C 7 -49 7 -60 0 -60"],
    "ً": [line(-8, -45, 8, -51), line(-8, -56, 8, -62)], "ٍ": [line(-8, 17, 8, 11), line(-8, 28, 8, 22)], "ٌ": ["M 2 -53 C -4 -53 -6 -60 -1 -62 C 5 -62 3 -50 -9 -46", "M 8 -47 C 12 -52 12 -58 9 -62"],
    "ٔ": [shift(HAMZA, 0, -60)], "ٰ": [line(0, -62, 0, -48)],
}
# accents over a small letter; over a capital they stand higher
ACCENTS = {"\u0301": [line(5, -72, -3, -62)], "\u0300": [line(-5, -72, 3, -62)], "\u0302": ["M -9 -62 C -6 -66 -3 -70 0 -73 C 3 -70 6 -66 9 -62"], "\u030c": ["M -9 -73 C -6 -69 -3 -65 0 -62 C 3 -65 6 -69 9 -73"],
           "\u0308": [dot(-8, -67), dot(8, -67)], "\u0303": ["M -11 -64 C -6 -72 4 -60 11 -69"], "\u0304": [bar(-10, 10, -66)], "\u030a": ["M 0 -76 C -8 -76 -8 -63 0 -63 C 8 -63 8 -76 0 -76"],
           "\u0327": ["M 1 2 C 0 6 6 7 5 12 C 4 17 -3 17 -6 15"], "\u0307": [dot(0, -67)], "\u0306": ["M -10 -73 C -8 -61 8 -61 10 -73"]}
FORMS = ("isol", "fina", "init", "medi")
NAMES = {"لا": "lamAlef", "لآ": "lamAlefMadda"}


def name_of(char):
    return NAMES.get(char) or "uni%04X" % ord(char)


def persian():
    """{glyph name: (advance, strokes)}, {letter: {form: glyph name}}"""
    glyphs, forms = {}, {}
    for letter, (body, above, below, sign) in LETTERS.items():
        forms[letter] = {}
        for form, (width, strokes, up, down) in BODY[body].items():
            free_right = form in ("isol", "init")
            free_left = form in ("isol", "fina")
            strokes = list(strokes)
            if above:
                strokes += dots(above, *up, True)
            count = {"ye": 2 if form in ("init", "medi") else 0}.get(below, below)
            if count:
                strokes += dots(count, *down, False)
            if sign == "gaf":
                x = up[0]
                strokes.append(f"M {x + 19} -91 C {x + 5} -83 {x - 9} -76 {x - 20} -69")
            elif sign == "below":
                strokes.append(shift(HAMZA, down[0], down[1]))
            elif sign:
                strokes.append(shift(sign, up[0], up[1] - (4 if sign == HAMZA else 0)))
            left, right = SIDE if free_left else 0, SIDE if free_right else 0
            glyph = name_of(letter) + ("" if form == "isol" else "." + form)
            glyphs[glyph] = (width + left + right, [shift(s, left) for s in strokes])
            forms[letter][form] = glyph
    return glyphs, forms


def drawn():
    """All glyphs as {name: (advance, strokes)}, {code: name}, the Persian forms."""
    import unicodedata
    glyphs, cmap = {}, {}

    def put(char, width, strokes, slant):
        lean = 20 * slant  # the middle of a small letter stays where it is
        glyphs[name_of(char)] = (width + 2 * SIDE, [shift(s, SIDE - lean, 0, slant) for s in strokes])
        cmap[ord(char)] = name_of(char)

    for char, (width, strokes) in LATIN.items():
        put(char, width, strokes, SLANT)
    for char, (width, strokes) in SIGNS.items():
        if char == "ـ":
            glyphs[name_of(char)] = (width, [f"M 0 {JOIN} C 10 {JOIN} 20 {JOIN} 30 {JOIN}"])
            cmap[ord(char)] = name_of(char)
        else:
            put(char, width, strokes, SLANT if char.isascii() and char.isdigit() else 0)
    for more, same in {**LOOK_ALIKE, **SAME}.items():
        cmap[ord(more)] = name_of(same)
    for i in range(10):  # Arabic figures that look the same
        if i not in (4, 5, 6):
            cmap[0x660 + i] = name_of(chr(0x6F0 + i))
    for code in list(range(0xC0, 0x180)) + [0x1E9E]:
        parts = unicodedata.normalize("NFD", chr(code))
        if len(parts) != 2 or parts[1] not in ACCENTS or parts[0] not in LATIN:
            continue
        base = {"i": "ı", "j": None}.get(parts[0], parts[0])
        if not base:
            continue
        width, strokes = LATIN[base]
        rise = 0 if parts[1] == "\u0327" else -26 if parts[0].isupper() else -34 if parts[0] in "bdfhklt" else 0
        middle = 3 if base == "ı" else width / 2 - (3 if parts[0] in "adu" else 0)
        put(chr(code), width, strokes + [shift(s, middle, rise) for s in ACCENTS[parts[1]]], SLANT)
    more, forms = persian()
    glyphs.update(more)
    for letter, by in forms.items():
        if len(letter) == 1:
            cmap[ord(letter)] = by["isol"]
    for mark, strokes in MARKS.items():
        glyphs[name_of(mark)] = (0, strokes)
        cmap[ord(mark)] = name_of(mark)
    for code, width in ((0x20, 27), (0xA0, 27), (0x2009, 14), (0x202F, 14), (0x200B, 0), (0x200C, 0), (0x200D, 0), (0x200E, 0), (0x200F, 0)):
        glyphs["uni%04X" % code] = (width, [])
        cmap[code] = "uni%04X" % code
    return glyphs, cmap, forms


def outline(strokes, pen):
    """The pen's trace as one shape of quadratic curves, in font units."""
    import pathops
    whole = pathops.Path()
    for stroke in strokes:
        one, words, i, order = pathops.Path(), stroke.split(), 0, None
        while i < len(words):
            if words[i] in "MC":
                order, i = words[i], i + 1
            n = 2 if order == "M" else 6
            p = [float(w) * UNIT * (1 if k % 2 == 0 else -1) for k, w in enumerate(words[i:i + n])]
            one.moveTo(*p) if order == "M" else one.cubicTo(*p)
            i += n
        one.stroke(pen * UNIT, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
        one.convertConicsToQuads()
        whole.addPath(one)
    whole.simplify(fix_winding=True, keep_starting_points=False, clockwise=True)
    whole.convertConicsToQuads()
    return whole


FEATURES = """
languagesystem DFLT dflt;
languagesystem arab dflt;
languagesystem arab FAR;
languagesystem arab ARA;
"""


def build(style):
    from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.cu2quPen import Cu2QuPen
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    glyphs, cmap, forms = drawn()
    pen = PENS[style]
    order = [".notdef"] + sorted(glyphs)
    glyphs[".notdef"] = (50, ["M 9 -70 C 20 -70 30 -70 41 -70 C 41 -47 41 -23 41 0 C 30 0 20 0 9 0 C 9 -23 9 -47 9 -70"])
    shapes, widths = {}, {}
    for name in order:
        advance, strokes = glyphs[name]
        to = TTGlyphPen(None)
        if strokes:
            outline(strokes, pen).draw(Cu2QuPen(to, 0.6, reverse_direction=False))
        shapes[name] = to.glyph()
        widths[name] = round(advance * UNIT * (1 if style == "Regular" else 1 if ".init" in name or ".medi" in name or ".fina" in name else 1.03))
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(shapes)
    fb.setupHorizontalMetrics({n: (w, getattr(shapes[n], "xMin", 0) or 0) for n, w in widths.items()})
    fb.setupHorizontalHeader(ascent=1010, descent=-360)
    fb.setupNameTable({"familyName": "UniOS Hand", "styleName": style, "uniqueFontIdentifier": f"UniOS Hand {style}", "fullName": f"UniOS Hand {style}",
                       "psName": f"UniOSHand-{style}", "version": "Version 1.0"})
    bold = style == "Bold"
    fb.setupOS2(sTypoAscender=1010, sTypoDescender=-360, sTypoLineGap=0, usWinAscent=1100, usWinDescent=460, sxHeight=510, sCapHeight=780,
                usWeightClass=700 if bold else 400, fsSelection=0x20 if bold else 0x40, fsType=0)
    fb.setupPost()
    fb.font["head"].macStyle = 1 if bold else 0
    fb.font["head"].created = fb.font["head"].modified = 3881952000  # always the same file from the same strokes
    lines = [FEATURES]
    for form in ("init", "medi", "fina"):
        rules = [f"  sub {by['isol']} by {by[form]};" for by in forms.values() if form in by and len(by) > 1 and by["isol"] not in NAMES.values()]
        lines.append("feature %s {\n%s\n} %s;" % (form, "\n".join(rules), form))
    lam, alef, madda = forms["ل"], forms["ا"], forms["آ"]
    lines.append(f"""feature rlig {{
  lookupflag IgnoreMarks;
  sub {lam['init']} {alef['fina']} by {forms['لا']['isol']};
  sub {lam['medi']} {alef['fina']} by {forms['لا']['fina']};
  sub {lam['init']} {madda['fina']} by {forms['لآ']['isol']};
  sub {lam['medi']} {madda['fina']} by {forms['لآ']['fina']};
}} rlig;""")
    marks = " ".join(name_of(m) for m in MARKS)
    lines.append("table GDEF { GlyphClassDef , [%s %s], [%s], ; } GDEF;" % (forms["لا"]["isol"], forms["لا"]["fina"], marks))
    addOpenTypeFeaturesFromString(fb.font, "\n".join(lines))
    fb.font.recalcTimestamp = False
    return fb.font


def path_of(style):
    return ROOT / f"resources/icons/UniOSHand-{style}.ttf"


if __name__ == "__main__":
    import io
    for style in PENS:
        data = io.BytesIO()
        build(style).save(data)
        if "--check" in sys.argv:
            if not path_of(style).is_file() or path_of(style).read_bytes() != data.getvalue():
                sys.exit(f"{path_of(style)} is not what tools/handFont.py draws: run it")
        else:
            path_of(style).write_bytes(data.getvalue())
            print(path_of(style).name, len(data.getvalue()))
