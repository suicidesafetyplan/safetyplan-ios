# Guide pages

`en.json` is the source for the seven Guide pages in both apps. Each translation is `<lang>.json` with the same articles and the same blocks in the same order. The apps' own `guide.json` files are generated from these; don't edit them by hand.

## Format

```json
{ "articles": [ { "id": "coping", "title": "Coping", "headline": "...", "blocks": [ ... ] } ] }
```

`title` is the row in the Guide list; `headline` is the large heading on the page. Articles, in order: `overview`, `coping`, `recovering`, `safetyPlan`, `suicidePrevention`, `environment`, `resources`.

| Block | Fields | Shows |
|---|---|---|
| `paragraph`, `heading`, `note` | `text` | Text |
| `bullets`, `numbered` | `items` | A list |
| `openCrisis` | none | A button that opens Crisis |
| `planSection` | `section` | The person's own entries for that section, or nothing if it is empty |
| `link` | `text`, `url` | A web link |

Apps ignore a block type they don't know.

## Writing and translating

- Plain, short sentences. No phone numbers, laws or services of one country: `openCrisis` leads to the local ones.
- No details of suicide methods, and never "committed suicide".
- Plan, Guide, Crisis and the section names (such as Warning Signs) must match that language's app text.
- Translate the text only. Keep `id`, `type`, `section` and `url`. Link text says which language the website is in.

## Sources

All opened on 2026-12-24 unless marked.

**Overview**
- 9 in 100 adults, 17 countries: Nock et al. 2008 (9.2%), https://pmc.ncbi.nlm.nih.gov/articles/PMC2259024 (abstract)
- Strongest moments pass in minutes or hours: Harvard Means Matter, https://hsph.harvard.edu/research/means-matter/means-matter-basics/duration-of-suicidal-crises
- Distress, not weakness; help is available: WHO, https://www.who.int/news-room/questions-and-answers/item/suicide

**Coping**
- Waiting, moving away from danger, telling someone: HelpGuide, https://www.helpguide.org/mental-health/suicide-self-harm/are-you-feeling-suicidal
- Alcohol: Borges et al. 2017, https://pubmed.ncbi.nlm.nih.gov/27928972/ (abstract)
- "Do the opposite" and "Solve one small problem" are kept from the original app.

**Recovering**
- Sleep, food, movement, connection: NIMH, https://www.nimh.nih.gov/health/topics/caring-for-your-mental-health
- Causes and risk factors: WHO, https://www.who.int/news-room/fact-sheets/detail/suicide
- Antidepressants (also in Suicide Prevention): NIMH, https://www.nimh.nih.gov/health/topics/mental-health-medications

**Safety Plan**
- Less suicidal behavior with safety planning: Nuij et al. 2021, https://doi.org/10.1192/bjp.2021.50 (abstract). It found no clear effect on the thoughts themselves, so don't claim one.

**Suicide Prevention**
- Warning signs: NIMH, https://www.nimh.nih.gov/health/publications/warning-signs-of-suicide
- Sudden calm, and asking about plan, time and means: HelpGuide, https://www.helpguide.org/mental-health/suicide-self-harm/suicide-prevention-tips
- Asking, listening, safety, follow-up: NIMH, https://www.nimh.nih.gov/health/publications/5-action-steps-to-help-someone-having-thoughts-of-suicide
- Asking does no harm: DeCou and Schumann 2018, https://pubmed.ncbi.nlm.nih.gov/28678380/ (abstract)
- No low-to-high risk scale: NICE NG225 says not to use one to predict suicide, https://www.nice.org.uk/guidance/ng225 (read through search summaries, not opened)

**Making Environment Safe**
- Harvard Means Matter, https://hsph.harvard.edu/research/means-matter/taking-action/families/
- WHO fact sheet, above

**Resources:** open every link before each release. All six worked on 2026-12-24.
