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

# (C3 enum name, SMuFL glyph name); codepoints and advance widths come from Leland.otf by name
GLYPHS = [
    ("BRACE", "brace"),
    ("REPEAT_DOT", "repeatDot"),
    ("SEGNO", "segno"),
    ("CODA", "coda"),
    ("G_CLEF", "gClef"),
    ("G_CLEF_8VB", "gClef8vb"),
    ("G_CLEF_8VA", "gClef8va"),
    ("C_CLEF", "cClef"),
    ("F_CLEF", "fClef"),
    ("F_CLEF_8VB", "fClef8vb"),
    ("PERCUSSION_CLEF", "unpitchedPercussionClef1"),
    ("G_CLEF_CHANGE", "gClefChange"),
    ("C_CLEF_CHANGE", "cClefChange"),
    ("F_CLEF_CHANGE", "fClefChange"),
    ("TIME_SIG_0", "timeSig0"),
    ("TIME_SIG_1", "timeSig1"),
    ("TIME_SIG_2", "timeSig2"),
    ("TIME_SIG_3", "timeSig3"),
    ("TIME_SIG_4", "timeSig4"),
    ("TIME_SIG_5", "timeSig5"),
    ("TIME_SIG_6", "timeSig6"),
    ("TIME_SIG_7", "timeSig7"),
    ("TIME_SIG_8", "timeSig8"),
    ("TIME_SIG_9", "timeSig9"),
    ("TIME_SIG_COMMON", "timeSigCommon"),
    ("TIME_SIG_CUT", "timeSigCutCommon"),
    ("NOTEHEAD_DOUBLE_WHOLE", "noteheadDoubleWhole"),
    ("NOTEHEAD_WHOLE", "noteheadWhole"),
    ("NOTEHEAD_HALF", "noteheadHalf"),
    ("NOTEHEAD_BLACK", "noteheadBlack"),
    ("AUGMENTATION_DOT", "augmentationDot"),
    ("FLAG_8TH_UP", "flag8thUp"),
    ("FLAG_8TH_DOWN", "flag8thDown"),
    ("FLAG_16TH_UP", "flag16thUp"),
    ("FLAG_16TH_DOWN", "flag16thDown"),
    ("FLAG_32ND_UP", "flag32ndUp"),
    ("FLAG_32ND_DOWN", "flag32ndDown"),
    ("FLAG_64TH_UP", "flag64thUp"),
    ("FLAG_64TH_DOWN", "flag64thDown"),
    ("FLAG_128TH_UP", "flag128thUp"),
    ("FLAG_128TH_DOWN", "flag128thDown"),
    ("ACCIDENTAL_FLAT", "accidentalFlat"),
    ("ACCIDENTAL_NATURAL", "accidentalNatural"),
    ("ACCIDENTAL_SHARP", "accidentalSharp"),
    ("ACCIDENTAL_DOUBLE_SHARP", "accidentalDoubleSharp"),
    ("ACCIDENTAL_DOUBLE_FLAT", "accidentalDoubleFlat"),
    ("ACCIDENTAL_NATURAL_FLAT", "accidentalNaturalFlat"),
    ("ACCIDENTAL_NATURAL_SHARP", "accidentalNaturalSharp"),
    ("ACCIDENTAL_PARENS_LEFT", "accidentalParensLeft"),
    ("ACCIDENTAL_PARENS_RIGHT", "accidentalParensRight"),
    ("REST_DOUBLE_WHOLE", "restDoubleWhole"),
    ("REST_WHOLE", "restWhole"),
    ("REST_HALF", "restHalf"),
    ("REST_WHOLE_LEGER", "restWholeLegerLine"),
    ("REST_HALF_LEGER", "restHalfLegerLine"),
    ("REST_QUARTER", "restQuarter"),
    ("REST_8TH", "rest8th"),
    ("REST_16TH", "rest16th"),
    ("REST_32ND", "rest32nd"),
    ("REST_64TH", "rest64th"),
    ("REST_128TH", "rest128th"),
    ("DYNAMIC_P", "dynamicPiano"),
    ("DYNAMIC_M", "dynamicMezzo"),
    ("DYNAMIC_F", "dynamicForte"),
    ("DYNAMIC_R", "dynamicRinforzando"),
    ("DYNAMIC_S", "dynamicSforzando"),
    ("DYNAMIC_Z", "dynamicZ"),
    ("DYNAMIC_N", "dynamicNiente"),
    ("DYNAMIC_PPPPPP", "dynamicPPPPPP"),
    ("DYNAMIC_PPPPP", "dynamicPPPPP"),
    ("DYNAMIC_PPPP", "dynamicPPPP"),
    ("DYNAMIC_PPP", "dynamicPPP"),
    ("DYNAMIC_PP", "dynamicPP"),
    ("DYNAMIC_MP", "dynamicMP"),
    ("DYNAMIC_MF", "dynamicMF"),
    ("DYNAMIC_PF", "dynamicPF"),
    ("DYNAMIC_FF", "dynamicFF"),
    ("DYNAMIC_FFF", "dynamicFFF"),
    ("DYNAMIC_FFFF", "dynamicFFFF"),
    ("DYNAMIC_FFFFF", "dynamicFFFFF"),
    ("DYNAMIC_FFFFFF", "dynamicFFFFFF"),
    ("DYNAMIC_FP", "dynamicFortePiano"),
    ("DYNAMIC_FZ", "dynamicForzando"),
    ("DYNAMIC_SF", "dynamicSforzando1"),
    ("DYNAMIC_SFP", "dynamicSforzandoPiano"),
    ("DYNAMIC_SFPP", "dynamicSforzandoPianissimo"),
    ("DYNAMIC_SFZ", "dynamicSforzato"),
    ("DYNAMIC_SFZP", "dynamicSforzatoPiano"),
    ("DYNAMIC_SFFZ", "dynamicSforzatoFF"),
    ("DYNAMIC_RF", "dynamicRinforzando1"),
    ("DYNAMIC_RFZ", "dynamicRinforzando2"),
    ("ACCENT_ABOVE", "articAccentAbove"),
    ("ACCENT_BELOW", "articAccentBelow"),
    ("STACCATO_ABOVE", "articStaccatoAbove"),
    ("STACCATO_BELOW", "articStaccatoBelow"),
    ("TENUTO_ABOVE", "articTenutoAbove"),
    ("TENUTO_BELOW", "articTenutoBelow"),
    ("STACCATISSIMO_ABOVE", "articStaccatissimoAbove"),
    ("STACCATISSIMO_BELOW", "articStaccatissimoBelow"),
    ("MARCATO_ABOVE", "articMarcatoAbove"),
    ("MARCATO_BELOW", "articMarcatoBelow"),
    ("STRESS_ABOVE", "articStressAbove"),
    ("STRESS_BELOW", "articStressBelow"),
    ("FERMATA_ABOVE", "fermataAbove"),
    ("FERMATA_BELOW", "fermataBelow"),
    ("TRILL", "ornamentTrill"),
    ("TURN", "ornamentTurn"),
    ("TURN_INVERTED", "ornamentTurnInverted"),
    ("MORDENT_UPPER", "ornamentShortTrill"),
    ("MORDENT_LOWER", "ornamentMordent"),
    ("WIGGLE_TRILL", "wiggleTrill"),
    ("WIGGLE_ARPEGGIO", "wiggleArpeggiatoUp"),
    ("WIGGLE_ARPEGGIO_UP_ARROW", "wiggleArpeggiatoUpArrow"),
    ("WIGGLE_ARPEGGIO_DOWN_ARROW", "wiggleArpeggiatoDownArrow"),
    ("TREMOLO_1", "tremolo1"),
    ("TREMOLO_2", "tremolo2"),
    ("TREMOLO_3", "tremolo3"),
    ("TREMOLO_4", "tremolo4"),
    ("PEDAL_PED", "keyboardPedalPed"),
    ("PEDAL_UP", "keyboardPedalUp"),
    ("OTTAVA", "ottava"),
    ("QUINDICESIMA", "quindicesima"),
    ("MET_WHOLE", "metNoteWhole"),
    ("MET_HALF", "metNoteHalfUp"),
    ("MET_QUARTER", "metNoteQuarterUp"),
    ("MET_8TH", "metNote8thUp"),
    ("MET_16TH", "metNote16thUp"),
    ("MET_DOT", "metAugmentationDot"),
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
    ("SLUR_ENDPOINT_THICKNESS", "slurEndpointThickness"),
    ("SLUR_MIDPOINT_THICKNESS", "slurMidpointThickness"),
    ("HAIRPIN_THICKNESS", "hairpinThickness"),
    ("PEDAL_LINE_THICKNESS", "pedalLineThickness"),
    ("OCTAVE_LINE_THICKNESS", "octaveLineThickness"),
    ("BRACKET_THICKNESS", "subBracketThickness"),
]


def anchor(anchors, names):
    for n in names:
        if n in anchors:
            return anchors[n]
    return [0.0, 0.0]


def font_glyphs():
    """SMuFL name -> (codepoint, advance width in staff spaces) from Leland.otf (needs fontTools)."""
    try:
        from fontTools.ttLib import TTFont
    except ImportError:
        sys.exit("fontTools is needed (pacman -S python-fonttools / pip install fonttools)")
    font = TTFont(os.path.join(ROOT, "resources/fonts/Leland.otf"))
    upem = font["head"].unitsPerEm
    hmtx = font["hmtx"]
    out = {}
    for cp, name in font.getBestCmap().items():
        if 0xE000 <= cp <= 0xF8FF:
            out[name] = (cp, hmtx[name][0] / upem * 4)  # SMuFL: 1 em = 4 staff spaces
    return out


def main():
    meta = json.load(open(os.path.join(ROOT, "resources/fonts/Leland.json")))
    font = font_glyphs()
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
    out.append(" stem anchors (up: stemUpSE / flags stemUpNW, down: stemDownNW / flags stemDownSW), and the advance width.")
    out.append(" Staff spaces, y up.")
    out.append("*>")
    out.append("module mtrain::engrave;")
    out.append("")
    out.append("enum Sym : char (uint cp, float x0, float y0, float x1, float y1, float up_x, float up_y, float down_x, float down_y, float adv)")
    out.append("{")
    for name, smufl in GLYPHS:
        if smufl not in bboxes:
            sys.exit(f"{smufl} not in Leland.json")
        if smufl not in font:
            sys.exit(f"{smufl} not in Leland.otf")
        cp, adv = font[smufl]
        bb = bboxes[smufl]
        a = anchors.get(smufl, {})
        up = anchor(a, ANCHOR_UP)
        down = anchor(a, ANCHOR_DOWN)
        vals = [bb["bBoxSW"][0], bb["bBoxSW"][1], bb["bBoxNE"][0], bb["bBoxNE"][1], up[0], up[1], down[0], down[1], round(adv, 4)]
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
