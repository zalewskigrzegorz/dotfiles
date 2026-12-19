---
name: price-hunt
description: Find a product cheaper than the price Greg is looking at, comparing final delivered totals across Allegro, eBay, AliExpress and clones, Amazon.de and OLX. Use on "znajdź taniej", "gdzie taniej", "czy jest gdzieś taniej", "porównaj ceny", "find it cheaper", or a product page / part number with a price question. Not for leasing or car offers.
---

# Price hunt

Totals, brutto/netto, source labels, conversion rate, "bez wysyłki, nie sprawdzone": rule `money-figures.md`. WebFetch 429/empty → `browsentic` in the same turn: rule `browser-stacks.md`.

## Start

- Baseline = the product page Greg has open, read via `browsentic` (`page_getPageInfo`, `page_extractText`): exact model, part number, variant, price **with shipping to Poland**. No page → ask for the link or part number in one line.
- One sentence: "szukam <model>, part <number>, baza <kwota> brutto z wysyłką".

## Search all, then report once (no popup between shops)

Allegro (filter "Nowe" unless used is fine) → eBay (shipping shown at checkout) → AliExpress, Temu, Banggood (generic items, parts) → Amazon.de/.pl → OLX (used). A shop behind a captcha gets "captcha" in the table.

- From outside the EU: add to cart and take the Poland checkout total (dummy address, no Greg data, stop before payment), labelled `oferta`; fall back to `szacunek` (23% VAT + the carrier's customs fee) only when blocked. Check the 1/2/3-unit steps: the duty threshold (EUR 150) and free-shipping thresholds change per-unit totals (cb43fc0b).
- Size: use the vendor's calculator first (needs height/weight: ask once); a generic-table guess is `szacunek`, never the recommendation.
- Sort by total only.
- Substitutes only with confirmed compatibility (listing names the exact model/part, or the maker's list); otherwise leave out or mark "zgodność niepotwierdzona". DIY only when he asks.

## Report

One table: shop, offer (link), total, brutto/netto, source, delivery time, condition; cheapest first, baseline row marked. One line under it: the cheapest real option and the saving. Never add to cart or pay.

## Presenting a comparison

A comparison across shops or quantities (per-unit cost, shipping or duty steps) is one `Artifact`: chart plus table with a marginal-cost column; chat gets one verdict line and the link, opened in a background tab (cb43fc0b).
