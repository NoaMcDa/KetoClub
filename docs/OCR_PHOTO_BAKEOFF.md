# Free readers on the owner's menu photos: the bake-off and the choice (#572)

> **History.** The code of this reader is deleted (D68). The last commit that has it is `fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4`.

A bake-off of every free reader that could be run on this project's machine,
on 23 of the owner's menu photographs (nearly all Hebrew), run on 2026-12-03
and 2026-12-04. It continues `docs/OCR_RESEARCH.md` (#505), which measured the
readers on 14 pages the project had built. The decision it led to is
`architecture.md` D36, and it is **decided and planned, not built**.

**What this page holds.** Numbers, and descriptions of how readers fail in
general words. It holds no photo, no dish name, no line of menu text and no
reader output, and it must not: the photos, their hand transcriptions and every
reader's output stay on the owner's machine, under `ml/eval_photos/`, which is
not in git. The full report and the per-photo dumps are there, not here.

## Method

- **The photos.** 25 arrived; one was an exact duplicate and one was a
  different file format that was converted for the readers. 2 were left out as
  unreadable even to the person transcribing them (letters 2 to 3 pixels
  tall), so **23 were scored: 547 dishes**, 241 of them with a description.
  6 are phone photographs, 17 are digital images (menus made on a computer
  and sent as pictures). All 23 are Hebrew; one has its dish names printed in
  English. **There are no English photographs**, so English figures come from
  the 3 English units of #505. Keton's verdicts on the hand transcription are
  262 nonKeto, 189 modifiable, 95 orderAsIs and 1 notADish.
- **The truth.** One person's hand transcription of each photo, in #505's
  truth format, and no language model was used to make it and nobody else
  checked it. Three small, compressed phone photos are transcribed only where
  they could be read, so a reader that reads a real line the truth left out is
  charged for it as junk.
- **The score.** `backend/tools/ocr_eval.py`, unchanged. A reader's dishes are
  matched to the truth's (fuzzy names at 0.8 or above, then containment) and
  Keton 0.4 (`backend/bundle/keton-0.4`, the server's runtime) judges both.
  The figure that matters is **Keton agreement**: the share of the truth's
  dishes that the reader found and that Keton judges as it judges the hand
  transcription. It is the number a user feels. The other columns:
  **rec** (truth dishes found at all), **exact** (found with the name exactly
  right), **desc** (of the dishes that have a description, those found with it
  attached) and **junk** (lines that match no dish but still get a verdict, so
  the app would list them as dishes).
- **The bounds.** The hand transcription pasted as text gets 100% on the
  photos and on #505. Its names alone get 88% and 81%: a perfect name with no
  description already costs about 12 points.
- **The readers.** Family 1, classic OCR: Tesseract 5 with `tessdata_fast` and
  `tessdata_best`, with and without #505's price-row repair, small images
  scaled up; the reader `/v1/scan` serves today (D33: a PDF's text layer, else
  Tesseract fast with the row repair); and Surya 2.5 (a Q8_0 GGUF run under
  llama.cpp), on the image as given and on the image scaled up first. Family
  2, open-weight vision-language models under llama.cpp's `llama-server`,
  quantised to fit an 8 GB card: Qwen3-VL (8B and 4B), Qwen3.5-9B, Gemma 4
  E4B, dots.ocr, HunyuanOCR and Chandra OCR 2. Each got one fixed prompt and a
  JSON schema the server enforces (transcribe exactly, do not translate,
  headings and notes are not dishes, leave out what you cannot read), decoded
  greedily with thinking off. The three OCR-specialised models were also run
  with their own OCR prompt, their text going through the paste parser as
  Tesseract's does. A repetition penalty of 1.1 was tried on the models that
  looped most, and a loop guard was applied after the fact (a run repeated
  three times or more is kept once; a line at most three times; a dish at most
  twice).
- **The machine.** Windows 11, an i7-10700 (8 cores, 16 threads), 64 GB of RAM
  and an RTX 2080 SUPER (8 GB). Model servers listened on 127.0.0.1 only, the
  weights were plain downloads with no login, and nothing went to Gemini or to
  a cloud OCR service. Everything ran in its own virtual environments.
- **CPU-only times are estimates.** Each model read one 19-dish photo on the
  CPU build (8 threads, no GPU, stopped after 600 output tokens); the measured
  speeds were applied to that reader's median page. Surya's CPU range is
  #505's measured one. Tesseract's photo timings were taken while a GPU job
  used one other thread.

## Results

Percentages of the truth dishes, except junk, which is a count. "Owner photos"
is rec / exact / desc / junk / Keton on the 23 photos; "phone" is rec / Keton
on the 6 phone photographs; "#505" is the same five figures on its 14 units;
"#505 pictures / PDF" is Keton on its 6 pictures and 8 PDF pages.

### Family 1: classic OCR

| Reader | Owner photos | Phone | #505 | #505 pictures / PDF | s/page | Licence |
|---|---|---|---|---|---|---|
| Surya 2.5, scaled up | 78 / 31 / 40 / 419 / **64** | 59 / 47 | 94 / 45 / 19 / 406 / **68** | 69 / 67 | 9 GPU; 200 to 490 CPU | Datalab OpenRAIL-M |
| Tesseract best, rows | 59 / 20 / 18 / 412 / **46** | 32 / 22 | 83 / 37 / 36 / 326 / **62** | 52 / 70 | 4.0 CPU | Apache-2.0 |
| Surya 2.5, as given | 55 / 10 / 22 / 446 / **45** | 21 / 18 | 80 / 43 / 13 / 531 / **56** | 42 / 67 | 14 GPU; 200 to 490 CPU | Datalab OpenRAIL-M |
| Tesseract best | 56 / 17 / 17 / 419 / **42** | 37 / 27 | 76 / 29 / 21 / 339 / **56** | 49 / 61 | 4.1 CPU | Apache-2.0 |
| Served today (`/v1/scan`) | 53 / 28 / 22 / 261 / **41** | 22 / 16 | 81 / 62 / 80 / 99 / **70** | 51 / 84 | 2.8 CPU | Apache-2.0 |
| Tesseract fast, rows | 52 / 23 / 14 / 405 / **39** | 33 / 22 | 84 / 36 / 36 / 324 / **65** | 56 / 71 | 1.8 CPU | Apache-2.0 |
| Tesseract fast | 51 / 19 / 15 / 420 / **37** | 36 / 26 | 75 / 28 / 21 / 341 / **57** | 50 / 62 | 1.9 CPU | Apache-2.0 |

The served reader's lead on #505 comes from the eight PDF pages, where it reads
the PDF's own text layer instead of the picture; on pictures it is level with
Tesseract. Surya's weights are 0.8 GB plus a 0.16 GB client; it needs about
2 GB of RAM or 2.2 GB of VRAM. Tesseract is a 240 MB program plus 5 to 19 MB
of Hebrew and English models.

### Family 2: vision-language models

| Reader | Owner photos | Phone | #505 | #505 pictures / PDF | s/page GPU; CPU est. | Pages that looped (of 39) | Weights | Licence |
|---|---|---|---|---|---|---|---|---|
| Chandra OCR 2, own prompt | 82 / 41 / 33 / 416 / **66** | 54 / 45 | 77 / 32 / 15 / 391 / **54** | 48 / 59 | 27; ~400 | 1 | 4.7 GB | Datalab OpenRAIL-M |
| Qwen3.5-9B, JSON | 71 / 28 / 60 / 134 / **61** | 60 / 50 | 61 / 39 / 48 / 249 / **52** | 50 / 54 | 35; ~500 | 4 | 6.6 GB | Apache-2.0 |
| Qwen3.5-9B, JSON, penalty 1.1 | 69 / 22 / 61 / 275 / **60** | 56 / 51 | 59 / 27 / 46 / 223 / **50** | 39 / 57 | 33; ~470 | 4 | 6.6 GB | Apache-2.0 |
| HunyuanOCR, own prompt, penalty 1.1 | 69 / 31 / 22 / 508 / **48** | 48 / 37 | 80 / 33 / 25 / 399 / **55** | 50 / 58 | 4.2; ~100 | 0 | 1.3 GB | Tencent (excludes EU, UK, South Korea) |
| HunyuanOCR, own prompt | 56 / 24 / 20 / 2450 / **47** | 45 / 37 | 73 / 37 / 18 / 897 / **47** | 45 / 49 | 7.1; ~95 | 3 | 1.3 GB | as above |
| Gemma 4 E4B, JSON | 55 / 24 / 35 / 186 / **45** | 31 / 28 | 68 / 45 / 42 / 99 / **53** | 35 / 65 | 17; ~250 | 0 | 6.0 GB | Apache-2.0 |
| dots.ocr, own prompt | 56 / 24 / 22 / 3141 / **44** | 24 / 22 | 48 / 27 / 12 / 1064 / **29** | 23 / 32 | 24; ~270 | 10 | 3.2 GB | MIT |
| dots.ocr, own prompt, penalty 1.1 | 55 / 25 / 16 / 533 / **43** | 25 / 23 | 64 / 30 / 25 / 820 / **41** | 33 / 47 | 10; ~250 | 3 | 3.2 GB | MIT |
| Chandra OCR 2, JSON | 50 / 26 / 41 / 394 / **44** | 46 / 36 | 66 / 45 / 72 / 70 / **57** | 60 / 55 | 22; ~340 | 3 | 4.7 GB | Datalab OpenRAIL-M |
| Qwen3-VL-8B, JSON, penalty 1.1 | 46 / 18 / 27 / 363 / **36** | 42 / 31 | 62 / 39 / 52 / 224 / **47** | 47 / 47 | 33; ~505 | 5 | 5.8 GB | Apache-2.0 |
| Qwen3-VL-8B, JSON | 36 / 13 / 25 / 541 / **27** | 45 / 39 | 53 / 36 / 34 / 168 / **40** | 42 / 38 | 57; ~520 | 10 | 5.8 GB | Apache-2.0 |
| HunyuanOCR, JSON | 33 / 17 / 33 / 615 / **25** | 16 / 14 | 31 / 27 / 13 / 234 / **25** | 24 / 26 | 12; ~105 | 6 | 1.3 GB | Tencent |
| Qwen3-VL-4B, JSON | 6 / 3 / 0 / 761 / **4** | 6 / 6 | 29 / 26 / 27 / 350 / **21** | 13 / 27 | 68; ~1650 | 21 | 3.0 GB | Apache-2.0 |
| dots.ocr, JSON | 1 / 0 / 0 / 4 / **1** | 0 / 0 | 9 / 6 / 4 / 6 / **5** | 5 / 5 | 48; ~1130 | 21 | 3.2 GB | MIT |

On the 3 English units of #505 the JSON models score 96 to 100% found and 89 to
98% Keton (Qwen3.5-9B: 100 and 98). Peak VRAM runs from 3.0 GB (HunyuanOCR) to
7.5 GB (Qwen3-VL-8B); Surya needs 2.2 GB.

### The five that matter, side by side

| Reader | Owner photos | Phone photos | #505 | Weights | Licence |
|---|---|---|---|---|---|
| Chandra OCR 2, own prompt | 66% | 45% | 54% | 4.7 GB | Datalab OpenRAIL-M |
| Surya 2.5, scaled up | 64% | 47% | 68% | 0.8 GB | Datalab OpenRAIL-M |
| Qwen3.5-9B, JSON | 61% | 50% | 52% | 6.6 GB | Apache-2.0 |
| Tesseract best, with rows | 46% | 22% | 62% | 19 MB | Apache-2.0 |
| Served reader (D33) | 41% | 16% | 70% | 5 MB | Apache-2.0 |

### Where the missing dishes go

A second piece of research measured whether a layer that corrects misread words
would help (a food-word lexicon with look-alike letter distance, a masked
language model, whole-phrase snapping, Tesseract's alternatives, a local text
model as corrector, reader voting). Share of the truth dishes, by what
happened to them:

| Reader (owner photos, 547 dishes) | Agree | Never produced as a dish | Description lost | Name misread | Other | Agree with a perfect word fixer |
|---|---|---|---|---|---|---|
| Served | 41.3 | 47.3 | 3.8 | 5.7 | 1.8 | 45.7 |
| Tesseract best, rows | 45.5 | 41.5 | 6.6 | 5.3 | 1.1 | 47.2 |
| Surya, scaled up | 63.8 | 22.5 | 5.7 | 6.4 | 1.6 | 67.1 |
| Qwen3.5-9B | 60.5 | 29.4 | 2.0 | 6.8 | 1.3 | 66.4 |
| Chandra OCR 2, own prompt | 66.0 | 17.6 | 6.6 | 5.3 | 4.6 | 71.1 |

Most of the disagreement is dishes the reader never produced as a dish, not
misspelt words. The best cheap corrector (the lexicon layer, 0.01 to 0.04
seconds a page) gained 1 to 2 points in practice and damaged about 7 to 9
words for each 117 to 236 it fixed; even a perfect word fixer would add 2 to 6
points. The local text model as corrector made things worse and took 3 to 5
minutes a page on a CPU. A side finding: Surya's price lines, written beside a
dish, break the paste parser, and a parser fix moved Surya's photo score from
63.8 to 71.3 but lowered it on #505, so it needs its own test.

## How readers fail

Described in general; no photograph's content is quoted.

- **A photograph of a small or compressed picture.** Tesseract returns noise
  and finds nothing. A phone photo of a dense menu loses whole columns, mixes
  letters from two columns into one line, or breaks the page into a few long
  runs the parser takes as two dishes. Tesseract reads photo captions and card
  borders as text.
- **Layout, not letters.** Surya and Chandra read the words well but a name
  can be joined to its description, a price column can be read apart from the
  names, and a line of tags (vegan, vegetarian) between a name and its
  description breaks the pairing. On a reader that finds 82% of the dishes,
  about a third of the remaining loss is the paste parser pairing names with
  descriptions badly. A layout-aware parser for native OCR text would help
  every reader.
- **Repetition loops.** Under greedy decoding the Qwen3-VL models and dots.ocr
  fall into loops on 10 to 21 of 39 pages. Each loop costs 70 to 160 s of GPU
  time and hundreds of fake dishes. A repetition penalty of 1.1 helps the
  loopy models (Qwen3-VL-8B 27% to 36%) and not Qwen3.5 (61% to 60%). The loop
  guard removes most of the fake dishes after the fact and never changes
  "found" or Keton agreement by more than a point.
- **Hebrew written backwards.** Qwen3-VL and Qwen3.5 sometimes write Hebrew in
  visual order, on 2 to 4 pages per model, mostly rendered PDF pages.
  Gemma 4 puts Arabic letters into Hebrew words and confuses look-alike
  letters; dots.ocr puts Chinese and Devanagari letters into them.
- **Hebrew is the weakness, not the task.** On the English units the same
  models score 94 to 96%.
- **Inventions.** On the two unreadable photographs, models wrote believable
  dishes, from 3 to about 200 each, where Tesseract wrote gibberish a filter
  can catch. Qwen3.5-9B wrote 138 and 46. A model reader needs a readability
  gate in front of it.
- **Wrong structure.** Some models put a section heading in the name field and
  the dish in the description, or turn a column heading into the category of
  every dish. In JSON mode dots.ocr cannot do the task (1%), and HunyuanOCR
  returns one dish for a whole page.
- **Safety.** Red dishes read as green, of 547: 2 to 4 for Tesseract, 4 for
  Chandra with its own prompt, 7 for Qwen3.5 (four on one photo, where it
  dropped a word from a dish's name). No reader is markedly less safe than
  Tesseract.
- **Server errors.** Surya under llama.cpp on Windows had its server refuse 12
  blocks with HTTP 500. Each lost block is a silent hole in a page.

## Recommendation

- **Surya 2.5 with small images scaled up first** is the reader to add, in the
  background. It is within two points of the best (64% against 66%) and has the
  best #505 score (68%, where the other two top readers fall to 52 and 54%). It
  is the only one of the top three that could fit a free host (0.8 GB of
  weights and about 2 GB of RAM, against 4.7 to 6.6 GB of weights and 5 to 8
  GB of RAM), the fastest of the three (9 s a page on the GPU, 200 to 490 s on
  8 desktop cores), and `backend/tools/ocr_read.py` already runs it.
- **Tesseract stays the instant reader.** It is the only reader that takes
  seconds on a CPU (2 to 4 s a page on one core), where every model takes 1.5
  to 8 minutes on 8 fast cores. Within Tesseract, `tessdata_best` with the
  price-row repair beats today's served reader on the owner's photos (46%
  against 41%) at about 1.5 times the time.
- **The PDF text layer is unchanged.** It reaches 84% on #505's eight PDF pages,
  where it beats every reader here.
- **The fallback is Qwen3.5-9B (Apache-2.0)** if the owner rules out Datalab's
  licence. It is 3 to 5 points behind, best on phone photos (50%), has by far
  the fewest fake dishes (134) and the best descriptions (60%), but needs
  nearly 8 GB, sometimes reverses Hebrew and invents dishes on unreadable
  photographs. Its time is about 500 s a page on 8 desktop cores.
- **Whichever model: a readability gate before it and the loop guard after
  it.**
- **The cheapest big gain is not a model.** A layout-aware parser for native
  OCR text (blocks, tag lines, prices on their own lines) is the larger lever;
  word correction is a small one.
- **Not worth it:** HunyuanOCR on a CPU (about 100 s a page for 2 points over
  Tesseract, and a licence that excludes the EU, the UK and South Korea).

How it is to be served, in three lanes: a PDF with a text layer is read from
the layer; a photo is answered at once by Tesseract; the same photo is then
read by Surya in the background and the better reading replaces the first.
This is **decided and planned, not built** (`architecture.md` D36; epic #561,
issues #562 to #572). #562 measures first whether a free host is fast enough;
until it reports, Surya is off.

## Caveats

- **23 photos and 547 dishes.** A difference of 2 to 5 points between readers
  is not decisive: the top three are a tie for practical purposes. Per-photo
  results swing a lot.
- **One quantisation and one decoding setting per model** (Q4_K_M, Q8_0 or
  Q6_K; greedy, except the penalty runs). Qwen recommends sampling for
  Qwen3-VL; that might loop less and was not tried.
- **The truth is one person's reading** of the photos, and three photos are
  partly readable only.
- **No Surya read has run on a host or inside the backend.** The CPU figures
  are estimates from one desktop and one page per model; loops would make them
  much worse. Whether a free host's one or two slow cores can read a page in a
  tolerable time is what #562 is for.
- **The owner's photos are the owner's.** Nothing here may be reproduced
  from them, and anyone re-running the bake-off needs their own photos
  (`backend/README.md`, "Re-running the photo bake-off").
- **The licence.** Surya and Chandra carry Datalab's modified OpenRAIL-M
  licence. Surya 2.5's weights are free under $5M of gross revenue and $5M
  raised in total, and Chandra's cap is $2M (the bake-off first noted $2M for
  both; `docs/SURYA_LICENCE.md` read Surya's from the licence itself). Both
  forbid use that competes with a Datalab product or service. Whether the
  terms are acceptable is the owner's answer; it is not recorded.
- **Models not run**, with the reason: PaddleOCR-VL, LightOnOCR, olmOCR,
  Nanonets-OCR, DeepSeek-OCR and MiniCPM-V (no Hebrew claim, or English-only);
  Gemma 3 (gated, superseded by Gemma 4); a 12B Gemma 4 (does not fit 8 GB);
  Qwen2.5-VL and InternVL (superseded or unsupported in this build). Any cloud
  OCR and Gemini were out of scope by instruction.
