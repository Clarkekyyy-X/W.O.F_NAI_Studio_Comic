# Third-Party Notices

## Geist Typography

The bundled Geist and Geist Mono fonts are licensed under SIL OFL 1.1.
The full notice is in `assets/licenses/Geist-OFL.txt` and on the app's license page.
`GeistMono-Prototype600.ttf` and `GeistMono-Prototype700.ttf` are derived from
the bundled Medium font by `tool/fonts/build_prototype_weights.py`. Only SFNT
weight metadata and checksums change; all glyphs, metrics, kerning, hinting and
name tables remain unchanged. These two files retain the same OFL license.

## Native Local Upscaling

The bundled unmodified Real-ESRGAN NCNN/Vulkan v0.2.0 engine and default
Real-ESRGAN x4plus Anime model use the MIT license. Full engine, NCNN,
libwebp and glslang notices, official sources and runtime dependencies
are included under `assets/local_upscale/`. The compiled manifest pins
the engine and model archive versions, SHA-256 hashes and file sizes.
See `assets/local_upscale/THIRD_PARTY_NOTICES.md` and `windows/LICENSE`.

## Danbooru/e621 Tag Data

The bundled `assets/databases/tag_catalog.db` is generated from the complete
`danbooru_e621_merged.csv` snapshot distributed by
[ComfyUI-Lora-Manager](https://github.com/willmiao/ComfyUI-Lora-Manager).
The tag data originates from
[DraconicDragon/dbr-e621-lists-archive](https://github.com/DraconicDragon/dbr-e621-lists-archive).
Both Danbooru categories `0`, `1`, `3`, `4`, and `5` and e621 categories `7`
through `12`, `14`, and `15` are imported. The source snapshot, URL, SHA256,
expected record counts, and included category set are locked in
`tool/tag_catalog/source_lock.json`.

The source data is dedicated to the public domain under the Unlicense:

> This is free and unencumbered software released into the public domain.
> Anyone is free to copy, modify, publish, use, compile, sell, or distribute
> this software, either in source code form or as a compiled binary, for any
> purpose, commercial or non-commercial, and by any means.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
> ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
> WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

ComfyUI-Lora-Manager is GPL-3.0 licensed. Only its pinned copy of the
Unlicense tag dataset is used here; no Python, JavaScript, or other GPL
implementation code from that project is included in this application.

## DanbooruSearchOnline Chinese Semantic Data

`assets/databases/tag_semantics.db` is an independent Chinese semantic
supplement derived from the `origin_database/tags_enhanced.csv` snapshot in
[SuzumiyaAkizuki/DanbooruSearchOnline](https://github.com/SuzumiyaAkizuki/DanbooruSearchOnline),
commit `4e99f95adfcd53a8cabd1eb097294b1c7af069a6`.
The upstream repository declares GPL-3.0. This imported data retains that
notice; it is not relicensed under the application code's MIT license.
The complete upstream license is included as
`assets/licenses/DanbooruSearchOnline-GPL-3.0.txt` and registered on the
application's license page.

The original GBK CSV is retained unchanged in `tool/tag_semantics/sources/`.
`tool/tag_semantics/source_lock.json` records the pinned URL, size, SHA-256,
license and expected counts; `build_profiles.py` is this project's converter.
It parses Chinese synonyms, derives the first synonym as the core term,
and keeps the supplied short explanation separate from the full Wiki.
Three anomalous source rows are preserved in a review table instead of
being used as canonical tags. No upstream application implementation is copied.
See `tool/tag_semantics/README.md` for the conversion and coverage boundaries.

The tag-search reference corpus in `tool/rag/danbooru_tags.csv` is a separate,
unchanged UTF-8 snapshot from the DanbooruSearch Hugging Face Space, revision
`f50d563d8b40f126e1509c1291977afd73b173dc` (48,308 rows). Its checksum and source
are recorded in `tool/rag/danbooru_tags.source.json`. This data retains the same
upstream GPL-3.0 notice and bundled license; the application's independently
written retrieval implementation is not copied from the upstream engine.

## Danbooru Co-occurrence Data

The bundled `assets/databases/cooccurrence.db` is generated only from
`danbooru_tags_cooccurrence.csv` in the
[newtextdoc1111/danbooru-tag-csv](https://huggingface.co/datasets/newtextdoc1111/danbooru-tag-csv)
dataset. The upstream README declares the dataset under the MIT License. The
pinned revision, source URL, SHA256, output hash, and record count are recorded
in `tool/database/cooccurrence_source_lock.json`. The dataset's separate base
tag CSV is not used by this application.

## OpenCC Dictionaries

`tool/l10n/opencc/` contains dictionaries exported from
[OpenCC](https://github.com/BYVoid/OpenCC) 1.4.2 (`s2twp` chain). They are used
only at development time to generate the Traditional Chinese (Taiwan) interface
text and are not packaged with the application. OpenCC is licensed under the
Apache License 2.0; the full license text is in `tool/l10n/opencc/LICENSE`.

## Pretendard

`assets/fonts/Pretendard-*.otf` are the unmodified Regular, Medium, SemiBold
and Bold static fonts from [Pretendard](https://github.com/orioncactus/pretendard)
1.3.9, bundled as the Korean fallback after HarmonyOS Sans SC. Pretendard is
Copyright (c) 2021 Kil Hyung-jin, with Reserved Font Name Pretendard, and is
licensed under the SIL Open Font License 1.1; the full text is in
`assets/licenses/Pretendard-OFL.txt` and on the app's license page.

## Pica

This project contains a pure Dart port of the Lanczos3 resize pipeline from
[Pica](https://github.com/nodeca/pica).

The MIT License

Copyright (C) 2014-2017 by Vitaly Puzrin

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

## PromptCard-Studio (algorithm reference)

The style-exploration deep-iteration mutation engine
(`lib/core/utils/explore_mutation_engine.dart`) is a pure Dart
reimplementation whose *algorithm design* is inspired by
[monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)
(`backend/app/style_explore_algorithm.py`, `generate_deep_candidates`).
PromptCard-Studio is licensed under GPL-3.0. No source code from that
project is copied into this application; the Dart implementation follows
the same high-level semantics (per-parent fairness guarantee, random
injection quota, weighted-parent crossover, dedup attempts) with
intentional, documented deviations for this app's prompt-block model.

---

## Comic Edition Additions

### Upstream Fork Attribution

[Clarkekyyy-X/W.O.F_NAI_Studio_Comic](https://github.com/Clarkekyyy-X/W.O.F_NAI_Studio_Comic)
is a community derivative fork of
[z15087716457-stack/W.O.F_NAI_Launcher](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher)
(MIT License, synchronized through `v2.8.0`), which itself builds upon
[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)
(MIT License). All original application notices above remain in full effect.

### novelai_local_web (workflow & layout reference)

The manual multi-page comic panel workflow and selected basic panel layout
concepts in the Comic Studio were inspired by
[YILING0013/novelai_local_web](https://github.com/YILING0013/novelai_local_web)
(AGPL-3.0). No source code, assets, or shaders from `novelai_local_web` are
copied into or redistributed with this repository; all Comic Studio models,
geometry engines, rendering, state management, and UI are independently written
in Dart and Flutter for W.O.F NAI Studio's architecture.

### Bundled Comic Open-Source Fonts (`assets/comic_fonts/`)

The Comic Studio bundles 16 open-source font families (20 static font files)
licensed under the **SIL Open Font License 1.1 (OFL-1.1)**, permitting free
personal, commercial, embedding, and redistribution use:

- **Claude Editorial Style**: Source Serif 4 (Regular/Bold/Italic), Inter (Regular/Bold), LXGW WenKai Lite (Regular)
- **Manga Dialogue & Monologue**: Shippori Mincho (Medium), Zen Maru Gothic (Medium), Kiwi Maru (Regular), Zen Kurenaido (Regular)
- **Doujinshi & Manga SFX**: Yuji Boku (Regular), Potta One (Regular), Dela Gothic One (Regular), Reggae One (Regular), Mochiy Pop One (Regular), Hachi Maru Pop (Regular), Kaisei Tokumin (Bold)
- **CN / KR Modern Comic**: Smiley Sans (Oblique), Pretendard (Regular/Bold; reuses the upstream `assets/fonts/Pretendard-*.otf` font registration)

Complete per-family upstream repository links and license details are included
in `assets/comic_fonts/LICENSES.txt` and `assets/comic_fonts/fonts_manifest.json`.

### Bundled Procedural Comic Stickers (`assets/comic_stickers/`)

All 157 built-in comic stickers (PNG and Flutter-safe SVG assets indexed by
`assets/comic_stickers/manifest.json`) are procedurally generated original
abstract manga graphic elements (speed/focus lines, screentones, speech-bubble
accents, emotion symbols, SFX lettering rendered from SIL OFL 1.1 fonts, and
abstract comic effects/censor bars) created specifically for this project and
distributed under CC0-1.0 / MIT-compatible terms with zero third-party
restricted artwork.

`assets/comic_stickers/external_sources.json` contains **outbound reference
links only** to third-party free-to-use manga material websites (such as
TOPECONHEROES sites, BOOTH free listings, and CC0 screentone packs) whose
terms prohibit redistribution. None of those third-party files are bundled in
this repository or its releases; users may optionally download materials
directly from those websites into their local `user-data/comic_stickers/custom/`
folder for personal use under each site's respective terms.
