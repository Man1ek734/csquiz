# CSQUIZ – data sources

Roster snapshot: 12 December 2026. Each entry's provenance is recorded in `players-source.json`.

- Active archive and current clubs: [HLTV Active players](https://www.hltv.org/players/archive/active?filter=all), [HLTV ranking, 7 December 2026](https://www.hltv.org/ranking/teams/2026/december/7).
- Historical selection: [HLTV Top 20](https://www.hltv.org/players/top20/) (2011 and each year 2013–2020) and [DreamHack Winter 2012 participants](https://liquipedia.net/counterstrike/DreamHack/2012/Winter), plus additional era veterans. HLTV did not publish a 2012 top 20. A historical player's displayed team is a notable former club, not a claim about their current contract.
- Roles: Liquipedia and player profiles, with a fallback factual role field from the August 2026 [friberg-helper dataset](https://github.com/byJming/friberg-helper/blob/main/data/players_full.json) (MIT). Historical roles describe the player's playing career rather than any subsequent coaching position. Role classifications can change.
- Major appearances: HLTV individual player profiles where available, August 2026 dataset fallback. Zero means no appearance recorded in the available sources, not proof of no appearances. Counts describe player appearances, not Major wins or coaching appearances.
- Ages: public profile ages or exact birth dates where available. Snapshot age can differ by one year later.

Only factual attributes are incorporated into the independently written CSQUIZ app.

## MIT attribution – friberg-helper

MIT License

Copyright (c) 2026 ming woqiang0610@163.com

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
