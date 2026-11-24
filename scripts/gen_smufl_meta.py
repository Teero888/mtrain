#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
"""Generates the engraver's font data:

- src/engrave/glyphs.c3 from resources/fonts/Leland.json (the music font's SMuFL metadata, D148): only the glyphs
  mtrain draws, with their codepoint, bounding box and the stem anchors the engraver needs, plus the font's
  engraving defaults (all in staff spaces, SMuFL's y axis pointing up);
- src/engrave/text_metrics.c3 from the Edwin text fonts (D150, needs fontTools): advance widths of printable
  ASCII, cap height and descender depth per style, so the engraver can place and centre text exactly.

Run it again after adding a glyph to GLYPHS or updating a font:  scripts/gen_smufl_meta.py
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# (C3 enum name, SMuFL glyph name, codepoint)
GLYPHS = [
    ("BRACE", "brace", 0xE000),
    ("REPEAT_DOT", "repeatDot", 0xE044),
    ("SEGNO", "segno", 0xE047),
    ("CODA", "coda", 0xE048),
    ("G_CLEF", "gClef", 0xE050),
    ("G_CLEF_8VB", "gClef8vb", 0xE052),
    ("G_CLEF_8VA", "gClef8va", 0xE053),
    ("C_CLEF", "cClef", 0xE05C),
    ("F_CLEF", "fClef", 0xE062),
    ("F_CLEF_8VB", "fClef8vb", 0xE064),
    ("PERCUSSION_CLEF", "unpitchedPercussionClef1", 0xE069),
    ("G_CLEF_CHANGE", "gClefChange", 0xE07A),
    ("C_CLEF_CHANGE", "cClefChange", 0xE07B),
    ("F_CLEF_CHANGE", "fClefChange", 0xE07C),
    ("TIME_SIG_0", "timeSig0", 0xE080),
    ("TIME_SIG_1", "timeSig1", 0xE081),
    ("TIME_SIG_2", "timeSig2", 0xE082),
    ("TIME_SIG_3", "timeSig3", 0xE083),
    ("TIME_SIG_4", "timeSig4", 0xE084),
    ("TIME_SIG_5", "timeSig5", 0xE085),
    ("TIME_SIG_6", "timeSig6", 0xE086),
    ("TIME_SIG_7", "timeSig7", 0xE087),
    ("TIME_SIG_8", "timeSig8", 0xE088),
    ("TIME_SIG_9", "timeSig9", 0xE089),
    ("TIME_SIG_COMMON", "timeSigCommon", 0xE08A),
    ("TIME_SIG_CUT", "timeSigCutCommon", 0xE08B),
    ("NOTEHEAD_DOUBLE_WHOLE", "noteheadDoubleWhole", 0xE0A0),
    ("NOTEHEAD_WHOLE", "noteheadWhole", 0xE0A2),
    ("NOTEHEAD_HALF", "noteheadHalf", 0xE0A3),
    ("NOTEHEAD_BLACK", "noteheadBlack", 0xE0A4),
    ("AUGMENTATION_DOT", "augmentationDot", 0xE1E7),
    ("FLAG_8TH_UP", "flag8thUp", 0xE240),
    ("FLAG_8TH_DOWN", "flag8thDown", 0xE241),
    ("FLAG_16TH_UP", "flag16thUp", 0xE242),
    ("FLAG_16TH_DOWN", "flag16thDown", 0xE243),
    ("FLAG_32ND_UP", "flag32ndUp", 0xE244),
    ("FLAG_32ND_DOWN", "flag32ndDown", 0xE245),
    ("FLAG_64TH_UP", "flag64thUp", 0xE246),
    ("FLAG_64TH_DOWN", "flag64thDown", 0xE247),
    ("FLAG_128TH_UP", "flag128thUp", 0xE248),
    ("FLAG_128TH_DOWN", "flag128thDown", 0xE249),
    ("ACCIDENTAL_FLAT", "accidentalFlat", 0xE260),
    ("ACCIDENTAL_NATURAL", "accidentalNatural", 0xE261),
    ("ACCIDENTAL_SHARP", "accidentalSharp", 0xE262),
    ("ACCIDENTAL_DOUBLE_SHARP", "accidentalDoubleSharp", 0xE263),
    ("ACCIDENTAL_DOUBLE_FLAT", "accidentalDoubleFlat", 0xE264),
    ("ACCIDENTAL_NATURAL_FLAT", "accidentalNaturalFlat", 0xE267),
    ("ACCIDENTAL_NATURAL_SHARP", "accidentalNaturalSharp", 0xE268),
    ("ACCIDENTAL_PARENS_LEFT", "accidentalParensLeft", 0xE26A),
    ("ACCIDENTAL_PARENS_RIGHT", "accidentalParensRight", 0xE26B),
    ("REST_DOUBLE_WHOLE", "restDoubleWhole", 0xE4E2),
    ("REST_WHOLE", "restWhole", 0xE4E3),
    ("REST_HALF", "restHalf", 0xE4E4),
    ("REST_WHOLE_LEGER", "restWholeLegerLine", 0xE4F4),
    ("REST_HALF_LEGER", "restHalfLegerLine", 0xE4F5),
    ("REST_QUARTER", "restQuarter", 0xE4E5),
    ("REST_8TH", "rest8th", 0xE4E6),
    ("REST_16TH", "rest16th", 0xE4E7),
    ("REST_32ND", "rest32nd", 0xE4E8),
    ("REST_64TH", "rest64th", 0xE4E9),
    ("REST_128TH", "rest128th", 0xE4EA),
]

# Anchor used as "stem attachment" for each glyph family: noteheads give the stem's attachment on the
# notehead, flags give where the stem meets the flag.
ANCHOR_UP = ("stemUpSE", "stemUpNW")
ANCHOR_DOWN = ("stemDownNW", "stemDownSW")

DEFAULTS = [
    ("STAFF_LINE_THICKNESS", "staffLineThickness"),
    ("STEM_THICKNESS", "stemThickness"),
    ("BEAM_THICKNESS", "beamThickness"),
    ("BEAM_SPACING", "beamSpacing"),
    ("LEGER_LINE_THICKNESS", "legerLineThickness"),
    ("LEGER_LINE_EXTENSION", "legerLineExtension"),
    ("THIN_BARLINE_THICKNESS", "thinBarlineThickness"),
    ("THICK_BARLINE_THICKNESS", "thickBarlineThickness"),
    ("THIN_THICK_BARLINE_SEPARATION", "thinThickBarlineSeparation"),
    ("BARLINE_SEPARATION", "barlineSeparation"),
    ("REPEAT_BARLINE_DOT_SEPARATION", "repeatBarlineDotSeparation"),
    ("TIE_ENDPOINT_THICKNESS", "tieEndpointThickness"),
    ("TIE_MIDPOINT_THICKNESS", "tieMidpointThickness"),
    ("TUPLET_BRACKET_THICKNESS", "tupletBracketThickness"),
    ("REPEAT_ENDING_LINE_THICKNESS", "repeatEndingLineThickness"),
]


def anchor(anchors, names):
    for n in names:
        if n in anchors:
            return anchors[n]
    return [0.0, 0.0]


def main():
    meta = json.load(open(os.path.join(ROOT, "resources/fonts/Leland.json")))
    bboxes = meta["glyphBBoxes"]
    anchors = meta["glyphsWithAnchors"]
    defaults = meta["engravingDefaults"]
    out = []
    out.append("// SPDX-License-Identifier: AGPL-3.0-only")
    out.append("// Copyright (C) 2026 Teero888")
    out.append("// GENERATED by scripts/gen_smufl_meta.py from resources/fonts/Leland.json "
               f"({meta.get('fontName', '?')} {meta.get('fontVersion', '?')}). Do not edit.")
    out.append("<*")
    out.append(" SMuFL glyphs the engraver uses: codepoint, bounding box (south-west x/y, north-east x/y) and the")
    out.append(" stem anchors (up: stemUpSE / flags stemUpNW, down: stemDownNW / flags stemDownSW). Staff spaces, y up.")
    out.append("*>")
    out.append("module mtrain::engrave;")
    out.append("")
    out.append("enum Sym : char (uint cp, float x0, float y0, float x1, float y1, float up_x, float up_y, float down_x, float down_y)")
    out.append("{")
    for name, smufl, cp in GLYPHS:
        if smufl not in bboxes:
            sys.exit(f"{smufl} not in Leland.json")
        bb = bboxes[smufl]
        a = anchors.get(smufl, {})
        up = anchor(a, ANCHOR_UP)
        down = anchor(a, ANCHOR_DOWN)
        vals = [bb["bBoxSW"][0], bb["bBoxSW"][1], bb["bBoxNE"][0], bb["bBoxNE"][1], up[0], up[1], down[0], down[1]]
        out.append(f"\t{name} {{ 0x{cp:04X}, " + ", ".join(f"{v:g}f" for v in vals) + " },")
    out.append("}")
    out.append("")
    out.append("// The font's engraving defaults (staff spaces).")
    for name, key in DEFAULTS:
        out.append(f"const float {name} = {defaults[key]:g}f;")
    path = os.path.join(ROOT, "src/engrave/glyphs.c3")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"wrote {path} ({len(GLYPHS)} glyphs)")
    text_metrics()


# (C3 enum name, file)
TEXT_STYLES = [
    ("ROMAN", "Edwin-Roman.otf"),
    ("ITALIC", "Edwin-Italic.otf"),
    ("BOLD", "Edwin-Bold.otf"),
]


def text_metrics():
    try:
        from fontTools.ttLib import TTFont
        from fontTools.pens.boundsPen import BoundsPen
    except ImportError:
        sys.exit("fontTools is needed for the text metrics (pacman -S python-fonttools / pip install fonttools)")
    advances, caps, descs, version = [], [], [], "?"
    for _, file in TEXT_STYLES:
        font = TTFont(os.path.join(ROOT, "resources/fonts", file))
        upem = font["head"].unitsPerEm
        version = (font["name"].getDebugName(5) or "?").replace("Version ", "")
        cmap = font.getBestCmap()
        hmtx = font["hmtx"]
        glyphs = font.getGlyphSet()

        def bounds(ch):
            pen = BoundsPen(glyphs)
            glyphs[cmap[ord(ch)]].draw(pen)
            return pen.bounds

        advances.append([hmtx[cmap[c]][0] / upem if c in cmap else 0.5 for c in range(32, 127)])
        caps.append(max(bounds("0")[3], bounds("H")[3]) / upem)
        descs.append(-bounds("g")[1] / upem)
    out = []
    out.append("// SPDX-License-Identifier: AGPL-3.0-only")
    out.append("// Copyright (C) 2026 Teero888")
    out.append("// GENERATED by scripts/gen_smufl_meta.py from resources/fonts/Edwin-*.otf "
               f"(Edwin {version}). Do not edit.")
    out.append("<* Text in the notation (D150): Edwin, MuseScore's text font. Sizes are in em. *>")
    out.append("module mtrain::engrave;")
    out.append("")
    out.append("enum TextStyle : char")
    out.append("{")
    for name, _ in TEXT_STYLES:
        out.append(f"	{name},")
    out.append("}")
    out.append("")
    out.append("const String[" + str(len(TEXT_STYLES)) + "] TEXT_FONT_FILES = { "
               + ", ".join(f'"{f}"' for _, f in TEXT_STYLES) + " };")
    out.append("// Height of digits and capitals; depth of descenders (positive).")
    out.append("const float[" + str(len(TEXT_STYLES)) + "] TEXT_CAP_HEIGHT = { " + ", ".join(f"{v:.4f}f" for v in caps) + " };")
    out.append("const float[" + str(len(TEXT_STYLES)) + "] TEXT_DESCENT = { " + ", ".join(f"{v:.4f}f" for v in descs) + " };")
    out.append("// Advance widths of the characters 32..126 per style (index [style][char - 32]).")
    out.append(f"const float[95][{len(TEXT_STYLES)}] TEXT_ADVANCE = {{")
    for (name, _), adv in zip(TEXT_STYLES, advances):
        rows = [", ".join(f"{v:.4f}f" for v in adv[i:i + 10]) for i in range(0, 95, 10)]
        out.append("	{ // " + name)
        for r in rows:
            out.append("		" + r + ",")
        out.append("	},")
    out.append("};")
    path = os.path.join(ROOT, "src/engrave/text_metrics.c3")
    with open(path, "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"wrote {path} ({len(TEXT_STYLES)} styles)")


if __name__ == "__main__":
    main()
