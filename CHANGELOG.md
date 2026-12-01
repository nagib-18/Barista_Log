# Changelog

## 5.0.0 (1 December 2026)

### New
- [x] **Today tab:** coffees today, a 7-day chart, quick actions and your best recent shot.
- [x] **Home-screen widget "Coffees today".**
- [x] **Coffee passport:** world map with shaded origin countries, the coffee belt, rated pins and origin details. Needs no API key.
- [x] **Recipe memory:** your best shot per bag. "Use this" fills dose, grind and temperature, and shows yield and time as a target.
- [x] **Barista Log Wrapped:** a yearly recap you can share as images.
- [x] **Finish bag:** clears a bag off the shelf and the shot dropdown but keeps it for the passport and stats. Nothing is deleted.
- [x] **AI (Mistral):** shot analysis, bag scanner (OCR plus vision) and bean finder for European roasters.
- [x] **Backup & import:** export everything as CSV and import it back, with duplicates skipped.

### Improved
- [x] New Material 3 design, clearer navigation and simpler forms.
- [x] Shot time accepts decimals (`27.5`).
- [x] Shot-type chips pre-select your usual drink.
- [x] Beans shown as cards with weight left, roughly how many shots that is and cost per shot.

### Under the hood
- [x] Database version 6. The upgrade only adds a column, so all existing data is kept.
- [x] Automated tests for the main screens and the database upgrade.

## 2.0.1 (April 2026)
- Pixel 8 crash fix, origins map, euro prices, manual shot timer, decimal weights, time and cost per shot.
