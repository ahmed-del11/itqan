---
name: Tasmee
description: An offline mushaf that listens to your recitation and marks real mistakes, framed in woven Kiswah black with one gold thread.
colors:
  kiswah-black: "#121110"
  kiswah-raised: "#1B1917"
  hizam-gold: "#C9A24A"
  hizam-gold-dim: "#8E7535"
  ground-gold: "#85661F"
  silver-thread: "#B9BCC0"
  silver-thread-dim: "#B9BCC0C7"
  vermilion-knot: "#D9442E"
  amber-hint: "#E0A526"
  paper-ground: "#FBFBF9"
  paper-ink: "#1B1A18"
  sepia-ground: "#F4ECD9"
  sepia-ink: "#33291C"
  night-ink: "#E9E4D8"
typography:
  mushaf-page:
    fontFamily: "KFGQPC Uthmanic Script (per riwayah, e.g. KFGQPC HAFS Uthmanic Script)"
    fontSize: "fitted: min(width-fit, pageHeight/15/1.75, 34pt)"
    lineHeight: "pageHeight / 15"
  mushaf-flow:
    fontFamily: "KFGQPC Uthmanic Script (per riwayah)"
    fontSize: "20pt-48pt, reader-chosen in 2pt steps"
    lineHeight: "1 + 0.55em row gap"
  mushaf-card:
    fontFamily: "KFGQPC Uthmanic Script (per riwayah)"
    fontSize: "44pt"
  mushaf-list:
    fontFamily: "KFGQPC Uthmanic Script (per riwayah)"
    fontSize: "22pt, scales with Dynamic Type body"
  title:
    fontFamily: "SF Arabic, system"
    fontSize: "Dynamic Type headline (17pt)"
    fontWeight: 600
  body:
    fontFamily: "SF Arabic, system"
    fontSize: "Dynamic Type body (17pt)"
    fontWeight: 400
  label:
    fontFamily: "SF Arabic, system"
    fontSize: "Dynamic Type footnote (13pt)"
    fontWeight: 500
    fontFeature: "tnum (monospacedDigit) on any count or page number"
  caption:
    fontFamily: "SF Arabic, system"
    fontSize: "Dynamic Type caption (12pt)"
    fontWeight: 600
    fontFeature: "tnum"
rounded:
  band: "3px"
  card: "14px"
  full: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "14px"
  lg: "18px"
  xl: "22px"
  bar-inset: "26px"
components:
  top-bar:
    backgroundColor: "{colors.kiswah-black}"
    textColor: "{colors.hizam-gold}"
    typography: "{typography.title}"
    height: "44px"
    padding: "0 18px"
  bottom-bar:
    backgroundColor: "{colors.kiswah-black}"
    padding: "10px 26px 4px"
  mic-button:
    backgroundColor: "{colors.kiswah-raised}"
    textColor: "{colors.hizam-gold}"
    rounded: "{rounded.full}"
    size: "64px"
  mic-button-active:
    backgroundColor: "{colors.hizam-gold}"
    textColor: "{colors.kiswah-black}"
    rounded: "{rounded.full}"
    size: "64px"
  bar-button:
    textColor: "{colors.silver-thread}"
    size: "48px"
  hizam-band:
    backgroundColor: "{colors.kiswah-black}"
    textColor: "{colors.silver-thread}"
    typography: "{typography.label}"
    height: "44px"
    padding: "0 18px 8px"
  surah-band:
    backgroundColor: "{colors.kiswah-black}"
    textColor: "{colors.hizam-gold}"
    rounded: "{rounded.band}"
  number-ring:
    textColor: "{colors.hizam-gold}"
    typography: "{typography.label}"
    rounded: "{rounded.full}"
    size: "38px"
  list-row-current:
    backgroundColor: "{colors.kiswah-raised}"
    padding: "4px 0"
  note-card:
    backgroundColor: "{colors.kiswah-raised}"
    textColor: "{colors.silver-thread}"
    typography: "{typography.body}"
    rounded: "{rounded.card}"
    padding: "16px"
---

# Design System: Tasmee

## Overview

**Creative North Star: "The Kiswah and its Hizam"**

The mushaf page is the screen; the Kiswah is the frame around it. Every bar, sheet and band is woven near-black cloth (a faint 5pt diagonal twill drawn over Kiswah Black), and one gold thread, the hizam, carries the single active thing: the surah name, the microphone, the recitation band, the ayah rosettes. The page itself, in paper, sepia or night ground, is the only bright, busy surface. Chrome recedes so reading comes first.

The teacher's marks are stitched under the words, and state is carried by line form first and colour second: a solid vermilion underline with a knot dot for a mistake, an amber dotted underline for a hint, a gold hairline that fades for a word heard right. A reader who cannot tell vermilion from amber still reads the difference. The interface is Arabic right to left throughout, native iOS controls (Form, List, segmented Picker, sheets with detents, SF Symbols), and SF Arabic at Dynamic Type sizes; the Quran text appears only in the King Fahd Complex face of the selected riwayah.

Density is quiet: two thin bars, a 15-line page, nothing floating over the text. The status of a session lives in a reserved row inside the band so the page never reflows when listening starts or stops.

**Key Characteristics:**
- Woven Kiswah black on every bar and sheet; sheets are always dark regardless of page theme.
- One gold thread for the active thing; silver thread for everything secondary.
- State as mark form (solid + knot / dotted / fading hairline), colour second.
- One Quran face per riwayah at a strict size ramp (page, flowing, card, list).
- Flat cloth, no shadows; depth by raised black and gold rules.

## Colors

A warm woven black, one gold thread with a silver companion, two signal colours for the teacher's marks, and three page grounds.

### Primary
- **Hizam Gold** (hizam-gold): the active thread. Surah name in the top bar, the microphone ring and its filled listening state, the stitched recitation band, ayah rosettes and surah-band rules on the night page, number rings, memory dots, the system tint (AccentColor matches), the "no mistakes" verdict.
- **Hizam Gold Dim** (hizam-gold-dim): the alternate stitch in the satin-stitched band only; never a standalone colour.
- **Ground Gold** (ground-gold): the gold re-cut for light grounds (paper, sepia) so rosettes, the opening frame and heard hairlines keep at least 4.5:1. On the night ground the page uses Hizam Gold.

### Secondary
- **Silver Thread** (silver-thread): bar icons, status text while active, remark text in the word card, the word itself in the word card.
- **Silver Thread Dim** (silver-thread-dim, silver at 78%): meta lines: juz and page in the top bar, makki/madani and ayah counts, page numbers in the index, idle status prompts.

### Tertiary
- **Vermilion Knot** (vermilion-knot): a real mistake, and only that. Solid underline and knot dot under the word, the knot on the hizam band, the mistake count, the offending letter in the word card, last-time mistake counts in the index.
- **Amber Hint** (amber-hint): a softer remark (tajweed or uncertain-severity note). Dotted underline and the bullet before a hint remark.

### Neutral
- **Kiswah Black** (kiswah-black): every bar, sheet and surah band, drawn with the weave (white at 3.5% in 0.6pt diagonal strokes every 5pt). Also the night page ground.
- **Kiswah Raised** (kiswah-raised): one step up: the resting mic fill, the current row in the index, the remark card.
- **Paper Ground / Paper Ink** (paper-ground, paper-ink): neutral white page, near-black ink; the default light theme.
- **Sepia Ground / Sepia Ink** (sepia-ground, sepia-ink): the ivory reading theme.
- **Night Ink** (night-ink): warm off-white text on the Kiswah Black night page.
- Secondary page ink is the theme ink at 58% (flow-mode page numbers).

### Named Rules
**The One Thread Rule.** Gold marks the one active or identifying thing in a region. Secondary information is silver, never a second gold.

**The Vermilion Means Wrong Rule.** Vermilion appears only where a word was judged wrong. It is never decoration, a brand accent, or a destructive-action colour.

**The Ground-Aware Gold Rule.** Gold drawn on the page takes the theme's gold (Ground Gold on paper and sepia, Hizam Gold on night); gold drawn on Kiswah black is always Hizam Gold.

## Typography

**Quran Font:** KFGQPC Uthmanic Script of the selected riwayah (Hafs, Warsh, Qalun, Duri, Susi, Shu'bah, Bazzi), registered from the bundled file
**Interface Font:** SF Arabic (system) at Dynamic Type text styles

**Character:** The printed King Fahd mushaf face does all the reading; the system face does all the talking, small and quiet, so the two never compete.

### Hierarchy
- **Mushaf Page** (KFGQPC, fitted size, never above 34pt): the 15-line page. Size is the largest that fits the widest line at 98.5% width and one fifteenth of the page height divided by 1.75. Full lines justify right to left; short lines and the first two pages centre.
- **Mushaf Flow** (KFGQPC, 20 to 48pt in 2pt steps, row gap 0.55em, word gap 0.28em): continuous reading mode at the reader's size.
- **Mushaf Card** (KFGQPC, 44pt): the single word in the word sheet.
- **Mushaf List** (KFGQPC, 22pt relative to body): surah names in the index.
- **Title** (headline, semibold): surah name in the top bar.
- **Body** (body, regular; medium for row titles): remarks, list rows, settings.
- **Label** (footnote, medium/semibold): status row, meta lines, number rings, mistake count.
- **Caption** (caption, semibold): mistake count in the index, flow page numbers.

### Named Rules
**The One Quran Face Rule.** Quran text is drawn only in the riwayah's KFGQPC face, at one of the four ramp sizes. Never set Quran text in SF Arabic or any other face.

**The Honest Digits Rule.** Every count and page number uses Arabic-Indic digits with tabular figures, and mistake counts use correct Arabic number agreement (one, dual, 3 to 10 plural, 11+ accusative singular).

## Layout

Single column, phone-first, right to left. The root is a vertical stack: top bar (44pt, 18pt side inset), the hizam band when present (44pt thread row plus an always-reserved 18pt status row, 4pt gap, 8pt bottom), the mushaf, and the bottom bar (26pt side inset, 10pt top, 4pt bottom, safe-area extended). Page mode pages horizontally in mushaf order, each page inset 14pt horizontal and 8pt vertical, split into exactly 15 equal line slots. Flow mode scrolls vertically with a 20pt side inset, 10pt between segments, and a hairline-gold page divider with the page number every page.

Sheets: the index and settings are full NavigationStack sheets with inline titles; the word sheet sizes its detent to its remarks (196pt plus 46pt per remark) with a 22pt side inset and 18pt vertical rhythm. List rows use a 14pt gap between number ring, text and trailing meta, and 3pt between a row's title and meta line.

**The No-Reflow Rule.** Nothing appearing or disappearing during a session may move the page: status text lives in the band's reserved row, never in a toast or overlay.

## Elevation & Depth

Flat. There are no shadows anywhere. Depth is tonal and textile: Kiswah Black for the frame, Kiswah Raised for the one lifted thing (the resting mic, the current index row, the remark card), and gold rules for framing (surah band rules, the double rule with corner diamonds around the opening pages). Motion is restrained ease-out: the band slides in from the top with a fade (0.28s), the thread fills (0.6s), the mic ring breathes with the voice level (0.12s), the heard hairline settles from 55% to 18% over 2.5s. With Reduce Motion, the hairline is static and the mic ring holds still.

### Named Rules
**The Woven-Not-Lifted Rule.** Surfaces are cloth, not cards on a desk. Separate with tone, weave and gold rules; never with drop shadows.

## Shapes

Circles and threads. Interactive and status glyphs are round (the 64pt mic, 38pt number rings, memory dots, the knot, the ayah rosette's double ring); marks are lines (2.2pt capsule, 1.6pt dotted, 0.8pt hairline). Corners are nearly square where cloth is cut: the surah band at 3pt, the remark card at 14pt continuous. The opening frame is a square double rule (1.2pt and 0.7pt, 5pt apart) with a 7pt diamond at each corner.

## Components

### Buttons
- **Mic (signature):** 64pt circle, Kiswah Raised fill, 1.5pt Hizam Gold ring, gold mic.fill at 24pt. Listening: gold fill, black stop.fill at 20pt, and an outer gold ring at 45% that scales 1.06 + 0.22 x voice level. Loading/checking shows a progress spinner. Disabled at 40% opacity when the riwayah cannot be checked. Medium haptic on toggle.
- **Bar button:** SF Symbol at 20pt regular in Silver Thread in a 48pt square target (index list.bullet on the right, textformat.size on the left).
- **Sheet confirm:** native "تم" confirmation action, tinted Hizam Gold.

### Navigation
- **Top bar:** woven black, surah name in gold Title on the leading (right) edge, "الجزء n · ص n" in dim silver tabular footnote on the trailing edge. Combined into one VoiceOver element.
- **Index:** segmented picker (surahs / ajza, 220pt) in the principal slot, always-visible search drawer, plain list on the weave, current surah or juz row in Kiswah Raised and auto-scrolled to centre.

### Cards / Containers
- **Remark card:** Kiswah Raised, 14pt continuous corners, 16pt padding, no border, no shadow; each remark a 7pt bullet (vermilion for clear mistakes, amber for hints) and silver body text; "قرأتَها صحيحة" in gold when empty.
- **Settings:** native inset Form on the weave, forced dark, gold tint; explanatory text lives in section footers.

### Hizam Band (signature)
The recitation progress as an 8pt-tall satin-stitched gold thread: 2.4pt round-capped slanted stitches every 3.2pt, alternating Hizam Gold and Gold Dim, over a full-length track at 8% gold. It fills from the right as the page is recited. Each mistake ties a Knot on it (two crossed vermilion ellipses on a 16pt black disc, in a 32pt tap target) that opens the word sheet. The mistake count sits at the end of the thread in vermilion, or "لا أخطاء" in gold; a silver reset arrow appears when idle with marks.

### Mark Line (signature)
Under each word, offset 0.18em: **mistake** = solid 2.2pt vermilion capsule with a 6pt knot dot at centre; **hint** = 1.6pt amber dotted line (dash 1.5, gap 3.2, round caps); **heard** = 0.8pt hairline in the theme gold that settles from 55% to 18%. VoiceOver reads "خطأ / تنبيه / صحيح".

### Ayah Rosette
A gold double ring (outer stroke 4.5% of the Quran size, inner ring inset 11% at 55%) sized 0.98em, holding the ayah number in Arabic-Indic semibold system digits (0.46em, 0.40em above 99).

### Surah Band
A woven-black band with 3pt corners across the page line, two 1pt Hizam Gold rules, "سُورَةُ name" in the Quran face at 0.92em gold centred, makki/madani and ayah count in dim silver at its ends.

### Number Ring and Memory Dot
Index rows lead with a 38pt number ring (1pt gold at 60%, gold tabular footnote digit). Recitation coverage is a gold dot on one fixed ramp: none (0), a little (5pt), about half (8pt), all (11pt), centred in a 14pt slot. A last-time mistake count shows as vermilion caption text over a 1.5pt vermilion underline.

## Do's and Don'ts

### Do:
- **Do** draw every bar, sheet and surah band on Kiswah Black with the 5pt woven twill, and force sheets to dark appearance.
- **Do** keep gold to the one active or identifying thing per region; use Silver Thread or its 78% dim for the rest.
- **Do** carry word state by line form first: solid + knot for wrong, dotted for hint, fading hairline for heard.
- **Do** use the theme's gold on the page (Ground Gold on paper and sepia) so gold keeps 4.5:1 on light grounds.
- **Do** show memorisation as gold dot diameter on the 0 / 5 / 8 / 11pt ramp.
- **Do** keep the band's status row reserved so the page never reflows.
- **Do** give every control a 44pt-plus target and an Arabic VoiceOver label.

### Don't:
- **Don't** set Quran text in any face other than the riwayah's KFGQPC font, or at sizes off the page / flow / card / list ramp.
- **Don't** use vermilion for anything other than a word judged wrong.
- **Don't** signal state by hue alone; every state mark has its own line form.
- **Don't** show memorisation as badges or percentages in the index.
- **Don't** float toasts, players or overlays over the mushaf page.
- **Don't** add shadows; depth is Kiswah Raised and gold rules.
