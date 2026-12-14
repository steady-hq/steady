# Content licenses

Everything in `snacks.json` is written in our own words and released with the
rest of the repository under its code license. The snacks are summaries of
general guidance published by US government agencies. Each snack carries
`sourceIds` that point at the pages it is based on, and the app shows them as a
"Based on" line.

## Sources used

| Id | Publisher | Page | License |
| --- | --- | --- | --- |
| `consensus_tir` | PubMed Central (National Library of Medicine, NIH) | open-access article on pmc.ncbi.nlm.nih.gov | We link and restate in our own words; no text copied; no implied endorsement |
| `medlineplus_glucose`, `medlineplus_carbs` | MedlinePlus (National Library of Medicine, NIH) | health topic pages on medlineplus.gov | We link and restate in our own words; no text copied; no implied endorsement |
| `cdc_activity`, `cdc_sleep` | CDC | pages on cdc.gov | US government work, public domain; no logo use, no implied endorsement |
| `dga` | USDA and HHS | Dietary Guidelines for Americans | US government work, public domain |
| `pag` | HHS (health.gov) | Physical Activity Guidelines for Americans | US government work, public domain |

Rules we follow:

- No text is copied. Facts and general advice are restated in our own words.
- No agency logos or marks, and nothing that suggests CDC, NIH or HHS endorse Steady.
- The app shows the source name and a link on each snack, plus the "not medical advice" line.

## Non-commercial (NC) material

None is used. If NC material is ever added it goes in a separate folder
(`content/nc/`) with its own license file, and it is listed here with its
license, author and a note that it cannot be reused commercially. It must not
be mixed into `snacks.json`.

## Not yet checked

The sandbox that wrote this content could not reach cdc.gov or nih.gov, so the
links and the match between each snack and its page have not been verified. Run
`python3 content/tool/check_links.py` from a networked machine, and have a
person skim each snack against its source before release.
