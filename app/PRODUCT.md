# Product

<!-- impeccable:product-schema 1 -->

> Written 2026-11-27 without the init interview: the user asked for the whole app to be built overnight without
> stopping ("هروح انام… كمّل"). Facts below come from the user's own messages in this session; anything marked
> *(inferred)* is my reading of the brief and is open to change.

## Platform

ios

## Stack
delegated: native SwiftUI (iOS 17+), Accelerate for the on-device model, no third-party binaries. Chosen because
Xcode 26.6 is installed and the user wants a very light, fast, fully offline app; Flutter is not installed and
GitHub binary downloads are not usable on this network.

## Users
Muslims who memorise or review the Quran and want a teacher-like listener when no teacher is present. The user
describes himself as someone whose own recitation "is not the best" — a learner, Arabic speaker (Egyptian). Typical
session: open the mushaf at the passage being memorised, recite aloud from memory or from the page, see which words
were wrong. *(inferred)* used daily, often alone, in a quiet room, sometimes at night.

## Product Purpose
Listen to the user's recitation and correct real mistakes: wrong harakat (fatha / kasra / damma), wrong or forgotten
letters and hamzat, skipped words, a wrong ayah. Success = it never passes a real mistake and never corrects a
correct reader (it must not correct the sheikhs). Tajweed fine points (madd counts, ghunnah, qalqalah, ikhfa) are
judged only when the reader asks for that level.

## Positioning
Fully on-device and offline: the recognition model, the phonetic rules and the whole mushaf live in the app; no
account, no network, no ads. Mistakes are judged against the exact expected phonetic script of the words actually
recited, with a second opinion that drops remarks the model itself is unsure of.

## Operating Context
Reciting aloud with the phone on a table or in hand; the mushaf page must stay readable while speaking; the user
switches riwayah (Hafs, Warsh, and the other printed riwayat) and the script; strictness chosen by the reader.

## Capabilities and Constraints
- Recitation checking: Hafs and Warsh (the model supports these two). Display: 7 riwayat (Hafs, Warsh, Qalun, Duri,
  Susi, Shuʿbah, Bazzi) from the King Fahd Complex texts and fonts (quran-ws/quran-text, CC BY 4.0 — attribution
  required).
- Strictness levels: basic (default, clear mistakes only) / tajweed.
- Model input window 30 s; live checking works in breaths.
- Measured on studio + learner recordings: false alarms 1.4 % of words on 18 sheikhs, 3.9 % on 159 home-recorded
  learners; ~35 ms per ayah on M4.
- Undecided: audio playback of reciters (not bundled; would add size), Android version.

## Brand Commitments
Requested by the user: very simple, premium ("راقي جدا"), very clear reading, the mushaf always present while
reciting, everything controllable (riwayah, script). Name: *(inferred)* «تسميع» — working title.

## Evidence on Hand
Benchmarks in `../prototype/` (bench_sheikhs_results.txt, eval_qdat_results.txt). No testimonials, users, store
listing or reviews exist; none may be invented.

## Product Principles
1. A real mistake never passes; a correct reading is never marked wrong. When unsure, say less.
2. The mushaf is the interface: reading comes first, controls recede.
3. Offline, private, instant — nothing leaves the phone.
4. Teach, don't scold: a remark names the exact letter / haraka and what was expected.

## Accessibility & Inclusion
Arabic RTL first; Dynamic Type for interface text and adjustable mushaf size; contrast that holds in sepia and dark
themes for long night reading *(inferred)*; VoiceOver labels for every control.
