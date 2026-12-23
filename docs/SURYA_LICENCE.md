# Surya's licence: the real terms (#563)

> **History.** The code of this reader is deleted (D68). The last commit that has it is `fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4`.

**For the owner, in three lines:**

1. **The cap on Surya 2.5's weights is $5M, not $2M.** They are free to use
   commercially only while you, your employer and any entity you are
   affiliated with made no more than $5M gross revenue in the prior year
   **and** have raised no more than $5M in total, ever. $2M is the cap of a
   different Datalab model, Chandra.
2. **Size is not the only condition.** Whatever your size, the licence
   forbids any use if you offer a product or service that competes with any
   Datalab product or service, and it asks for credit, a link and a copy of
   the licence, for its use restrictions to be passed on to your users, and
   for the licence to apply to the model's output too.
3. **The fallback, Qwen3.5-9B, is plain Apache-2.0** with none of those
   conditions.

**The owner's answer: accepted, on 2026-12-08**, after these terms were
read, as recorded on #563: "the $5M revenue cap counts her employer too,
the competition clause, and the credit, link and licence copy that go with
stored output." The fallback is not taken. Section 13 reads the text again
on 2026-12-16 (unchanged) and sets out what it means for a free app with
Premium and tips; the questions it leaves are listed there, not answered.

Read on 2026-12-07 (21:37 to 21:42 UTC) from the files installed on this
machine and from the public pages named below, and again on 2026-12-16
(section 13). Everything in a quote block is copied from the source named
above it, spelling mistakes included. Nothing here is legal advice: it says
what the text says, and marks what the text leaves open.

## 1. What was read

| Artefact | Version read | Licence | Where the text is | sha256 of the licence file |
|---|---|---|---|---|
| Surya 2.5 weights, the files KetoClub ran: `surya-2.5-Q8_0.gguf` (628,680,096 B) and `surya-2.5-mmproj.gguf` (207,345,920 B) | `datalab-to/surya-ocr-2.5-gguf`, revision `bb8e8dc` (2026-12-04) | "AI PUBS OPEN RAIL-M LICENSE (MODIFIED)", "Version 0.1, March 2, 2023 (Modified)" | https://huggingface.co/datalab-to/surya-ocr-2.5-gguf/blob/main/LICENSE | `636dfb8e…55440276` |
| Surya 2.5 weights, the original (`model.safetensors`) | `datalab-to/surya-ocr-2.5`, revision `4b3f475` (2026-12-07) | the same file | https://huggingface.co/datalab-to/surya-ocr-2.5/blob/main/LICENSE | `636dfb8e…55440276` |
| The same text in the code repository | `datalab-to/surya`, tag `v0.24.0` (commit `2538880`) and `master` | the same file, named `MODEL_LICENSE` | https://github.com/datalab-to/surya/blob/v0.24.0/MODEL_LICENSE | `636dfb8e…55440276` |
| `surya-ocr` client (the Python code) | 0.24.0, as installed in `ml/eval_photos/venv-surya` (wheel uploaded to PyPI 2026-11-13) | Apache License, Version 2.0 | `surya_ocr-0.24.0.dist-info/licenses/LICENSE`; https://github.com/datalab-to/surya/blob/v0.24.0/LICENSE | `5228cdd1…cb6504ad` |
| Qwen3.5-9B, the fallback reader | `Qwen/Qwen3.5-9B`, revision `c202236` (2026-03-02) | Apache License, Version 2.0 | https://huggingface.co/Qwen/Qwen3.5-9B/blob/main/LICENSE | `bbedc3fd…40f1e57a` |

Full digests:
`636dfb8eb19efc5835ed6efb878f8b694a93f028c715d2547d831e2a55440276` (weights
licence, 14,726 bytes, 59 lines),
`5228cdd1e10f251cfb4e1644f341e88c204129e8a2c64573c256d448cb6504ad` (client
licence, 9,135 bytes),
`bbedc3fda3305820b977265f01b8619d87570a6739de3a5582c3464840f1e57a` (Qwen's
licence, 11,544 bytes).

What the checks showed:

- **The weights on this machine are the published ones.** The two GGUF files
  are in `ml/eval_505/tools/surya_gguf` (not under `ml/eval_photos/models`;
  the photo bake-off ran #505's copy). Their sha256 digests
  (`5ab34c76…fb9aca57` and `f245dbf7…f861f659`) equal the ones Hugging Face
  lists for those two files in `datalab-to/surya-ocr-2.5-gguf`.
- **No licence file sits beside the weights.** #505 saved a copy of the
  Hugging Face `LICENSE` on 2026-12-03 as
  `ml/eval_505/work/surya_weights_LICENSE.txt`. It is byte-identical to the
  file served on 2026-12-07 by both Hugging Face repositories, to the file
  at each repository's first release commit (2026-10-25), and to
  `MODEL_LICENSE` at the `v0.24.0` tag. So one text has covered Surya 2.5
  since its release.
- **The wheel carries only the code's licence.** `surya-ocr` 0.24.0 installs
  one licence file, the Apache text; its metadata says `License: Apache-2.0`.
  `MODEL_LICENSE` is in the repository but not in the wheel, and neither the
  wheel nor the repository has a `NOTICE` file. The client's defaults name
  the weights it would download: `datalab-to/surya-ocr-2.5` and
  `datalab-to/surya-ocr-2.5-gguf` (`surya/settings.py`).
- **The licence text has no version or date of its own** beyond the header it
  inherits, "Version 0.1, March 2, 2023 (Modified)". It does not name the
  Licensor; the only name in it is the address
  `https://www.datalab.to/` in its last line. The package's author is given
  as Vik Paruchuri, `datalab.to`.

## 2. Two artefacts, two licences

The code and the weights are licensed separately. The project's own words,
from the README shipped in the 0.24.0 wheel (the same sentence is on both
Hugging Face model cards and in the repository's README):

> The Surya code is licensed under Apache 2.0. The model weights use a
> modified AI Pubs Open Rail-M license (free for research, personal use, and
> startups under $5M funding/revenue). For broader commercial licensing of
> the model weights, visit our pricing page

The weights licence says the same of itself: its definition 1(a) ends
"Complementary Material is not licensed under this License", and
Complementary Material is "the applicable source code and scripts used to
define, run, load, benchmark or evaluate the Model".

So: installing and calling `surya-ocr` is governed by Apache-2.0 alone.
Downloading or running the weights is governed by the modified OpenRAIL-M
text, and everything from section 3 on is about that text. Its opening
paragraph makes use itself the acceptance:

> BY DOWNLOADING, REPRODUCING, DISTRIBUTING OR USING THE MODEL OR A
> DERIVATIVE WORK OF THE MODEL IN ANY MANNER, YOU (“YOU”) AGREE TO BE BOUND
> BY THESE TERMS (THE “AGREEMENT”) TO THE EXCLUSION OF ALL OTHER TERMS.

## 3. The cap

Attachment A, "USE RESTRICTIONS", opens:

> As conditions to the Licenses set forth in this Agreement, You agree not
> to use, reproduce, modify, create or Distribute the Model, Derivatives of
> the Model, or Output (collectively, “Use”)  in any of the following ways:

and its part 2, "Commercial", reads in full:

> (a) for any purpose if You (your employer, or the entity you are
> affiliated with) generated more than five million US Dollars ($5,000,000)
> in gross revenue in the prior year, except where Your Use is limited to
> personal use or research purposes;

> (b) for any purpose if You (your employer, or the entity you are
> affiliated with) has raised more than five million US dollars ($5,000,000)
> in total equity or debt funding from any source, except where Your Use is
> limited to personal use or research purposes; or

> (c)  for any purpose if You (your employer, or the entity you are
> affiliated with) provides or otherwise makes available any product or
> service that competes with any product or service offered by or made
> available by Licensor or any of its affiliates.

> Commercial and broader use licenses may be available from Licensor at the
> following URL: https://www.datalab.to/

What that says, point by point:

- **The figure is $5,000,000**, twice: once for revenue, once for funding.
- **Revenue is counted for one year**: "gross revenue in the prior year".
  Gross, not profit.
- **Funding is counted over all time**: "has raised … in total equity or debt
  funding from any source". There is no yearly window, and debt counts as
  well as equity.
- **Either one is enough to lose the free use.** (a), (b) and (c) are
  separate bars joined by "or". Datalab's pricing page puts it the same way
  (section 8): free "if your company is under the threshold on both revenue
  and funding".
- **Who is counted** is "You (your employer, or the entity you are
  affiliated with)". The text does not limit that to the organisation that
  runs the model: read as written, a person's employer counts even when the
  project is not the employer's. Whether that reaches the owner's own
  situation is a fact only she knows.
- **Who qualifies regardless of size**: a use "limited to personal use or
  research purposes" is exempt from (a) and (b). The text defines neither
  term.
- **(c) has no such exemption**: see the next section.

## 4. Competing with Datalab

Clause (c), quoted above, is the whole of it. Three things about its wording:

- It is not limited to Datalab's API. It covers "any product or service
  offered by or made available by Licensor or any of its affiliates", and it
  is triggered by any competing "product or service" of yours, your
  employer's or an affiliated entity's, not only by the one that uses the
  model.
- The personal-use and research exception of (a) and (b) is absent from (c).
- It bars use "for any purpose", not only the competing one.

Datalab's own summaries are narrower than the clause. Its Chandra model card
says "Cannot be used competitively with our API"; Surya's README does not
mention the condition at all. The clause in the licence file is what binds.

Datalab sells document reading: OCR, layout and conversion of documents to
text, through a hosted API and on-premises licences. Whether a menu scanner
inside a diet app "competes" with that is a judgement the text does not make
for us. KetoClub does not offer OCR or document conversion as a product; it
reads a menu only to classify its dishes.

## 5. Attribution, notice and what must be passed on

These apply while the model is used, under the cap or not.

Paragraph 7 covers credit. It names the model's output as well as the model:

> 7.  Attribution.  In connection with any Output, or use of Distribution of
> any Model or Derivatives of the Model, You agree to give appropriate
> credit and attribution to Licensor, provide a link to the original Model
> or Derivatives of the Model, provide a copy of this License, and identify
> any changes You have made to the Model or Derivatives of the Model
> (collectively, the “Attribution”).  The Attribution must not suggest
> endorsement by any Licensor.

Paragraph 8 extends the licence to the output:

> 8.  Share-a-Like.  As a condition to the license and authorizations
> herein, You agree to apply this License (to the exclusion of all others)
> to any and all copies of the Model, Derivatives of the Model, any changes
> or improvements to the Model or Derivatives of the Model, and to the
> Output and any derivatives, changes or improvements to or of the Output.

"Output" is defined in 1(k) as "the results of operating a Model as embodied
in informational content resulting therefrom". For KetoClub that is the
text Surya reads off a menu photograph. Paragraph 6 adds: "No use of the
Output can contravene any provision as stated in the License."

Paragraph 5 makes the use restrictions travel to users:

> You shall require all of Your users who use the Model or a Derivative of
> the Model to comply with the terms of this paragraph 5.

Paragraph 4 sets the conditions for distributing or hosting the model:

> 4. Distribution and Redistribution. You may host the Model or Derivatives
> of the Model for remote access by Third Parties, including but not limited
> to  software-as-a-service, reproduce,  or Distribute copies of the Model
> or Derivatives of the Model thereof in any medium, with or without
> modifications, provided that You meet the conditions in this Section III:

> (a) Use-based restrictions in paragraph 5 MUST be included as an
> enforceable provision by You in any type of legal agreement (for example,
> a license) governing the use and/or distribution of the Model or
> Derivatives of the Model, and You shall give notice to subsequent users
> You Distribute to, that the Model and Derivatives of the Model are subject
> to paragraph 5;

> (b) You must give any Third Party recipients of the Model or Derivatives
> of the Model a copy of this License;

> (c) You must cause any modified files to carry prominent notices stating
> that You changed the files; and

> (d) You must retain all copyright, patent, trademark, and attribution
> notices excluding those notices that do not pertain to any part of the
> Model or  Derivatives of the Model.

"Distribution" is defined in 1(f) to include "providing the Model as a
hosted service made available by electronic or other remote means, including
but not limited to API-based or web access".

What follows for KetoClub, and what is open:

- **Certain:** wherever Surya is used, credit Datalab, link to the original
  model (https://huggingface.co/datalab-to/surya-ocr-2.5), provide a copy of
  the licence, and say what was changed (KetoClub changes nothing: the Q8_0
  GGUF is Datalab's own file). Paragraph 10 adds that the licence gives no
  right to Datalab's trademarks or logos, and the credit "must not suggest
  endorsement".
- **Open:** whether a backend that runs Surya on a user's photograph and
  returns only dishes is "providing the Model as a hosted service". If it
  is, 4(a) wants paragraph 5's restrictions in KetoClub's own terms of use
  and a notice to users. The repository held no terms of use on 2026-12-07;
  since D42 (2026-12-08) the app has a Terms of use page, which says nothing
  of Surya yet (section 13).
- **Open:** what paragraph 8 means for the text of a scanned menu once
  KetoClub keeps it (the device cache, and the shared menu store of D24).
  The clause says the licence applies "to the Output and any derivatives";
  it does not say how that meets a restaurant's own rights in its menu.
- The Apache-2.0 client asks for something only when it is redistributed (a
  copy of the licence, notices kept, changes marked). Installing it from
  PyPI on a server is not redistribution.

## 6. If KetoClub later goes over the cap

The licence has no grace period, no notice period and no clause on what to
do when a licensee grows. What it has:

- The restrictions are conditions of the grant: "As conditions to the
  Licenses set forth in this Agreement, You agree not to …". Once (a) or (b)
  describes KetoClub (or the owner's employer or an affiliated entity),
  every use that is not personal or research is one the licensee agreed not
  to make. Paragraph 5 says the same: "You cannot use the Model or the
  Derivatives of the Model in violation of such restrictions."
- The test looks back: revenue "in the prior year", funding "has raised".
  So the free use ends with the first use after a year that closed above
  $5M gross, or after the funding round that takes the total above $5M.
  The text does not say whether "the prior year" is a calendar year, a
  financial year or the last twelve months.
- The way on is a paid licence: "Commercial and broader use licenses may be
  available from Licensor at the following URL: https://www.datalab.to/".
  Datalab's pricing page (section 8): "Above either threshold, commercial
  use needs a license."
- The licence does not say what becomes of output made while under the cap.
  Paragraph 8 already places that output under this licence.

Datalab also reserves a means of enforcement:

> 9. Updates and Runtime Restrictions. To the maximum extent permitted by
> law, Licensor reserves the right to restrict (remotely or otherwise) usage
> of the Model in violation of this License, update the Model through
> electronic means, or cause modification to the Output resulting from
> updates to the Model based.

A GGUF file run by llama.cpp on KetoClub's own server has no channel through
which that could happen; the clause is recorded because it is in the text.

Read plainly, going over the cap means stopping Surya, buying Datalab's
commercial licence, or switching to the fallback reader, before the next
scan is served. Nothing in the text allows a wind-down.

## 7. The cap has changed between versions

The $2M and $5M figures are both real; they belong to different texts.

| When | Where | What it said |
|---|---|---|
| before 2025-08-20 | `datalab-to/surya` README | weights `cc-by-nc-sa-4.0`, waived "for any organization under $5M USD in gross revenue in the most recent 12-month period AND under $5M in lifetime VC/angel funding raised"; code GPL-3.0 |
| 2025-08-20 (commit `b9f64ff`) | README and licence file | modified OpenRAIL-M, "two million US Dollars ($2,000,000)"; code GPL |
| 2025-10-21 (commit `f890b6d`) | `MODEL_LICENSE` added | $2,000,000 |
| 2026-05-14 (commit `8e40566`) | `LICENSE` | code relicensed from GPL-3.0 to Apache-2.0; README still "$2M funding/revenue" |
| 2026-05-26 (commit `91bccf7`) | `MODEL_LICENSE` and README | figure raised to $5,000,000 (the words still said "two million") |
| 2026-07-20 (commit `a380fde`) | `MODEL_LICENSE` | words corrected to "five million US Dollars ($5,000,000)": the text in force today |
| 2026-10-25 | Hugging Face, Surya 2.5 released | that text, as `LICENSE`, unchanged since |

So every Surya 2.5 artefact carries the $5M text, and so has the code
repository since 2026-07-20, the `v0.24.0` tag included. An older Surya
checkout, or a cached page about it, says $2M.
**Chandra OCR 2**, Datalab's other model in the photo bake-off, is still at
$2M today: its `LICENSE`
(https://huggingface.co/datalab-to/chandra-ocr-2/blob/main/LICENSE, read
2026-12-07) is the same text with "two million US Dollars ($2,000,000)" in
(a) and (b).

A later Surya release may change the figure again. The text that binds
KetoClub is the one published with the weights it actually runs, so the
weights should be pinned by digest and this document re-checked when they
are replaced.

## 8. Datalab's own summaries

These are not the licence, but they show how Datalab reads it. The pricing
page (https://www.datalab.to/pricing, read 2026-12-07), under "Who needs to
pay for the models?":

> Our models are open source. The weights are free for research and personal
> use, and free for commercial use if your company is under the threshold on
> both revenue and funding: $2M for Chandra and $5M for Marker and Surya.
> Above either threshold, commercial use needs a license.

The same page describes a "startup program" (under three years old, under
$15M raised, under $5M ARR). That is a discount on Datalab's hosted API and
has nothing to do with the weights licence.

Where the summaries and the licence differ, the licence is wider: it counts
"your employer, or the entity you are affiliated with", not only "your
company"; it has clause (c), which the Surya summaries leave out; and it has
paragraphs 7 and 8 on credit and output, which no summary mentions.

## 9. The fallback: Qwen3.5-9B

Confirmed Apache-2.0, from the model card and the licence file.

- The model card of `Qwen/Qwen3.5-9B`
  (https://huggingface.co/Qwen/Qwen3.5-9B, read 2026-12-07) declares
  `license: apache-2.0` and
  `license_link: https://huggingface.co/Qwen/Qwen3.5-9B/blob/main/LICENSE`.
- That `LICENSE` is the standard Apache License 2.0: compared line by line
  with https://www.apache.org/licenses/LICENSE-2.0.txt, the only difference
  is the copyright line, "Copyright 2026 Alibaba Cloud".
- The files KetoClub ran are a third party's conversion:
  `Qwen3.5-9B-Q4_K_M.gguf` and `mmproj-F16.gguf` from
  `unsloth/Qwen3.5-9B-GGUF` (revision `3885219`, 2026-03-02). That card
  declares `license: apache-2.0`, the same `license_link` and
  `base_model: Qwen/Qwen3.5-9B`; the repository has no licence file of its
  own. The two local files' sha256 digests (`03b74727…af52b7e8` and
  `f70dc350…16ae029f`) equal the ones Hugging Face lists there.
- Apache-2.0 has no revenue or funding cap, no clause on competing products
  and no claim on output. Its duties arise on redistribution: give a copy
  of the licence, keep the notices, mark changed files.

## 10. Which KetoClub document was wrong

- **`docs/OCR_RESEARCH.md` (#505) is right**: $5M. It left out clause (c);
  one sentence now names it and points here.
- **`ml/eval_photos/REPORT.md` (not in git) is wrong about Surya.** It gives
  Chandra's $2M figure to both models ("Both carry Datalab's licence: free
  only under $2M revenue or funding", "Surya: the same Datalab licence as
  Chandra", and the "$2M cap" cells in Surya's table rows). Its Chandra
  figure is right. Its "no competing API" is narrower than clause (c).
- **Issue #563's description** says "a cap on yearly revenue or funding" and
  "no use that competes with Datalab's own API". The funding cap is on the
  total raised, not a yearly amount, and the competition clause covers any
  Datalab product or service.

## 11. Third-party notices

The backend has no third-party notices list today: no `NOTICE`, `LICENSES`
or similar file is tracked anywhere in the repository, and
`backend/README.md` names licences only in two per-feature dependency
tables. Surya is not a backend dependency on this branch either (it is run
only by the research tool `backend/tools/ocr_read.py`). So nothing was
added. When a notices file exists and Surya is served, paragraph 7 and 4(b)
want it to carry at least:

- Surya OCR 2.5 model weights, by Datalab:
  https://huggingface.co/datalab-to/surya-ocr-2.5 (served from the GGUF
  files of https://huggingface.co/datalab-to/surya-ocr-2.5-gguf, unmodified).
- Licence: AI Pubs Open RAIL-M License (Modified), Version 0.1, March 2, 2023
  (Modified):
  https://huggingface.co/datalab-to/surya-ocr-2.5-gguf/blob/main/LICENSE,
  with a copy of the text shipped beside the weights.
- A line that use of the model is subject to the use restrictions of
  paragraph 5 and Attachment A of that licence.
- `surya-ocr` 0.24.0 (client code), Apache License 2.0:
  https://github.com/datalab-to/surya/blob/v0.24.0/LICENSE.

## 12. What this document does not settle

- Whether the owner accepts the licence: no longer open. She accepted it on
  2026-12-08 (#563).
- The facts the cap turns on: KetoClub's revenue and funding, and those of
  the owner's employer or any entity she is affiliated with. None was
  checked here.
- The three open readings marked above: "competes" (section 4), hosted use
  as "Distribution" and the output clause (section 5).
- The licence of the llama.cpp runtime that serves the GGUF files, and the
  other Datalab model, Chandra, beyond its cap.
- Which parts of the text are Datalab's changes: it was not compared with
  the unmodified AI Pubs Open RAIL-M.

## 13. Read again on 2026-12-16, and what it means for a free app, Premium and tips

### The text has not changed

Fetched on 2026-12-16 at 10:17 UTC, straight from the sources (raw files,
hashed on this machine):

| File | Where | sha256 | Since 2026-12-07 |
|---|---|---|---|
| Weights licence, GGUF repository | https://huggingface.co/datalab-to/surya-ocr-2.5-gguf/blob/main/LICENSE (repository still at revision `bb8e8dc`, last changed 2026-12-04) | `636dfb8e…55440276` | unchanged |
| Weights licence, original repository | https://huggingface.co/datalab-to/surya-ocr-2.5/blob/main/LICENSE (revision `4b3f475`, 2026-12-07) | `636dfb8e…55440276` | unchanged |
| `MODEL_LICENSE`, code repository | https://github.com/datalab-to/surya/blob/master/MODEL_LICENSE (`master` at `8863cea`, 2026-12-15; the last commit to touch the file is still `a380fde`, 2026-07-20) and https://github.com/datalab-to/surya/blob/v0.24.1/MODEL_LICENSE | `636dfb8e…55440276` | unchanged |
| Code licence | https://github.com/datalab-to/surya/blob/master/LICENSE | `5228cdd1…cb6504ad` (Apache-2.0) | unchanged |

The weights KetoClub runs were downloaded again for #562 and still match
the digests in section 1 (`5ab34c76…fb9aca57`, `f245dbf7…f861f659`).

Three things are new, none of them in the licence itself:

- **`surya-ocr` 0.24.1** was released on 2026-12-04 (PyPI and the
  `v0.24.1` tag). The epic and #562 use 0.24.0. Its `MODEL_LICENSE` is the
  same file, and its code is still Apache-2.0.
- **The code repository's README and a new `MODEL_CARD.md`** (commit
  `8863cea`, 2026-12-15) now summarise the weights licence with the
  competition condition in it, still more narrowly than the licence:

  > The model weights use a modified OpenRAIL-M license: free for research,
  > personal use, and startups under $5M in funding or revenue, and not for
  > use that competes with the Datalab API. To remove the OpenRAIL license
  > requirements, or for broader commercial licensing, see our pricing page.

  The two Hugging Face cards still carry the older sentence of section 2.
  Clause (c) of the licence covers "any product or service offered by or
  made available by Licensor or any of its affiliates", not only the API
  (section 4).
- **Datalab's pricing page** (https://www.datalab.to/pricing, read
  2026-12-16) repeats the sentences of section 8 and adds that "our sales
  team can work with you on high-volume discounts or an on-prem license
  based on your needs". No price for a weights licence is published.

So the cap ($5M of gross revenue in the prior year, or $5M raised in total
from any source, counting "your employer, or the entity you are affiliated
with"), clause (c) and paragraphs 4, 5, 7 and 8 stand as quoted in sections
3 to 5.

### What the terms mean for the ways KetoClub plans to earn

The plan is `docs/BUSINESS_PLAN.md`, with the owner's decisions of
2026-12-13: the app is free, scans are unlimited for everyone, Premium
(about ₪49 a year or ₪9.90 a month) sells backup and sync, offline use and
advanced filters, tips of ₪5 to ₪20 unlock nothing, and later income may
come from restaurants' listings, marked affiliate links and articles made
from the app's data.

| How KetoClub earns | What the licence says about it | Reading |
|---|---|---|
| **Nothing (the free app as it is)** | (a) and (b) allow use "for any purpose" below both caps; the exemption for "personal use or research purposes" is only needed above them | A public app is not personal use, but below the caps it needs no exemption. Being free of charge changes nothing: the conditions of clause (c) and paragraphs 4 to 8 apply either way |
| **Premium** | Paragraph 4 lets a licensee "host the Model … for remote access by Third Parties, including but not limited to software-as-a-service"; nothing in the text bars charging for a service that uses the model | Subscriptions are gross revenue for (a). The plan's own table puts 100,000 users at about ₪100,000 a year, under 1% of $5M. That scans stay outside the paywall does not matter to the licence; a paid tier that included Surya's reading would be allowed too, below the cap |
| **Tips** | (a) counts "gross revenue" | Tips are revenue to whoever receives them, so they count, at a size that cannot approach the cap. The text does not say whether gross revenue is before or after the stores' 15%; "gross" reads as before |
| **Restaurant listings, affiliate links** | (a), and clause (c) | Revenue like the rest. A paid restaurant service is where clause (c) could bite: selling restaurants the reading or conversion of their menus (a photo or PDF in, text or structured dishes out) is the kind of product Datalab sells. A listing or a badge is not |
| **Articles made from the app's data** | Paragraph 8 applies the licence "to the Output and any derivatives, changes or improvements to or of the Output" | If an article is built from menus Surya read, it is arguably a derivative of the Output and would carry the licence, credit included (paragraph 7). Open reading |
| **Funding of any kind** | (b): "more than five million US dollars ($5,000,000) in total equity or debt funding from any source" | Counted over all time, debt included. A grant is neither equity nor debt; the text does not say whether it counts |

Two conditions are about people rather than income, and are facts only the
owner knows:

- **Her employer, or an entity she is affiliated with, is counted in all
  three bars**, (c) included: if any of them "provides or otherwise makes
  available any product or service that competes with any product or
  service" of Datalab's, use is barred "for any purpose". The record on #563
  names the employer for the revenue cap; it does not say that (c) was
  checked against the employer too.
- **Going over the cap later** ends the free use at once (section 6): a
  year that closes above $5M of gross revenue, or a funding round that takes
  the total above $5M, for KetoClub, the employer or an affiliated entity.

### What has to be in place before Surya is switched on

Surya is off (`SCAN_PHOTO_READER=tesseract`, D36). These follow from
paragraphs 4, 5, 7 and 8 once it is on; none of them is built, and where
each goes is the owner's call:

1. **Credit, a link and a copy of the licence** "in connection with any
   Output" (paragraph 7). The text does not say where. The app's About
   section has a Terms of use page (D42) and an open-source licences page
   (#611, Flutter packages only); the backend has no notices file
   (section 11). With D44 to D47, a scan whose restaurant is named and
   shared goes on the map for everyone, so Surya's reading of a photo
   becomes content other users see, not only the user who scanned it.
2. **Paragraph 5's restrictions in the terms of use**, if a backend that
   runs Surya on a user's photo counts as "providing the Model as a hosted
   service" (paragraph 4(a); open, section 5). The Terms of use page (D42)
   says nothing of Surya today; any added text needs the owner's English and
   Hebrew wording.
3. **Knowing which stored menus Surya read.** Paragraph 8 puts Surya's
   output under this licence wherever it is copied: the shared store, the
   map, Premium's backup. Nothing in the shared menu store records which
   reader produced a menu's dishes (a search of
   `backend/app/services/menu_store.py` on this branch found none). Without
   that, the credit cannot be shown only where it applies, and the output
   cannot be found again if KetoClub ever has to stop using Surya (section
   6).
4. **Pinning the weights by digest** (section 7), and reading this text
   again whenever they are replaced.
