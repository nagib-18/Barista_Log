# ☕ Barista Log

**Your personal espresso journal for Android:** log every shot, dial in faster, keep track of your beans, and see where your coffee comes from.

Built with Flutter. Everything is stored on your phone, with no account and no cloud.

<p align="center">
  <img src="docs/screenshots/today.png" width="230" alt="Today screen: coffees today, week chart and quick actions">
  <img src="docs/screenshots/espresso-in.png" width="230" alt="Logging a shot with recipe memory">
  <img src="docs/screenshots/passport.png" width="230" alt="Coffee passport world map">
</p>

## Download

**[⬇️ barista_log.apk](barista_log.apk)** (v5.0.0, Android 7.0+)

1. Download the APK on your phone and open it.
2. Allow "Install unknown apps" for your browser or file manager if Android asks.
3. Already have Barista Log? Tap **Update**. Your logs, bags and settings are kept.

What's new is in the [changelog](CHANGELOG.md).

---

## Features

### 📅 Today
- See how many coffees you've had **today** (home + cafés), with a **7-day chart** and your weekly total.
- One-tap buttons to log a shot, log a café visit, add beans, open your coffee passport or play Wrapped.
- Shows **your best recent shot** so you can repeat it.
- **Home-screen widget "Coffees today"**: today's count at a glance. It updates as you log and resets at midnight.

### ☕ Home espresso
- Log dose, yield (the ratio is calculated for you), shot time (decimals like `27.5` work), grind, temperature, taste and rating.
- **Shot-type chips** pre-select the drink you make most.
- **Recipe memory:** pick a bag and see *"Your best: 4.6★ — 18 g in · grind 10 · 93 °C, aim for 36 g in 26 s"*. **Use this** fills in what you set before the shot (dose, grind, temp) and leaves yield and time for you to measure.
- **Taste outcome** (sour → bitter) with dial-in tips: grind finer, extend time and so on.
- Each shot's grams are taken off the selected bag automatically.

### 🏪 Cafés
- Rate café visits on vibes, coffee, service and price. The overall score is calculated from the four.
- Quick-pick cafés you've visited before.

### 🫘 Beans
- **Scan bag with AI:** photograph a bag and the form fills itself in (brand, blend, origin, flavour notes, weight, price). You check it before saving.
- Bean cards show the **weight left**, roughly how many shots that is, cost per shot and flavour notes.
- **Finish bag** clears a bag off your shelf without deleting it. It stays in your stats and passport, and you can put it back any time.

### 🌍 Coffee passport
- A world map of where your beans come from. Origin countries are shaded by how many bags you've had, with the coffee belt drawn in.
- **One pin per origin**, coloured by your rating, and the map zooms to fit your origins automatically.
- Tap a pin to see every bag from that origin with your best recipe for it.
- Drawn from built-in map data: **no API key, works offline**.

<p align="center">
  <img src="docs/screenshots/passport-origin.png" width="230" alt="Origin details sheet">
  <img src="docs/screenshots/beans.png" width="230" alt="Bean cards">
</p>

### ✨ AI with Mistral (optional, bring your own key)
- **Analyse last shots:** sends your recent shots to the AI and gets concrete dial-in advice for the next one, per bag or overall. The instructions the AI follows are editable in Settings.
- **Bag scanner:** reads the coffee bag photo, using a text-reading step first so brand names are spelled correctly.
- **Find new beans:** learns your taste from your espresso log (ratings, taste results and your own notes) and suggests coffees from **European roasters** that ship to your country, with shop links. It uses live web search when your Mistral plan allows it.
- Set it all up in **Settings → AI (Mistral)**. Get a key at [console.mistral.ai](https://console.mistral.ai).

### 🎉 Barista Log Wrapped
A story-style recap of your year: total coffees, kilos ground, your most-brewed and highest-rated beans, countries explored, favourite café, how often your shots tasted balanced, what time you usually drink coffee, and money spent. **Share any card as an image.**

<p align="center">
  <img src="docs/screenshots/wrapped-total.png" width="230" alt="Wrapped: total coffees">
  <img src="docs/screenshots/wrapped-bean.png" width="230" alt="Wrapped: most brewed bean">
</p>

### 🛠️ And also
- **Dashboard** with ratings, best roaster, best blend and cost per shot, plus café stats by city.
- **Backup & import:** export everything as CSV files through the share sheet, and import them back. Duplicates are skipped.
- **Cleaning reminder** every 120 shots.

---

## Privacy

- All your data stays in a local database on your phone.
- AI features only run when you use them. They send that feature's data to Mistral: your recent shots, the bag photo, or a summary of your taste. Your API key is stored only on your phone.
- Roast origins are turned into map coordinates with OpenStreetMap's Nominatim service when you add a bag.

## Build from source

Requirements: Flutter 3.x and JDK 17 or 21. Newer JDKs (25+) are not yet supported by the project's Gradle version.

```bash
flutter pub get
flutter build apk --release      # → build/app/outputs/flutter-apk/app-release.apk
```

If your default Java is too new, point the build at a JDK 21:

```bash
JAVA_HOME=/path/to/jdk-21 flutter build apk --release
```

Tests (UI smoke test with sample data and the database upgrade test):

```bash
flutter test --concurrency=1
```

### Project layout

```
lib/
  main.dart              app shell and navigation
  theme.dart             Material 3 theme
  db_helper.dart         SQLite database and upgrades
  mistral_service.dart   AI: shot analysis, bag scanner, bean finder
  csv_backup.dart        export / import
  today_service.dart     home-screen widget sync
  pages/                 Today, Espresso In/Out, Beans, map, Wrapped, settings…
android/.../CoffeeTodayWidget.kt   the home-screen widget
assets/geo/countries.json          world outlines for the coffee passport
```

## Credits

- Country outlines: [Natural Earth](https://www.naturalearthdata.com/) (public domain)
- Geocoding: [OpenStreetMap Nominatim](https://nominatim.org/)
- AI: [Mistral AI](https://mistral.ai/)
- Maps: [flutter_map](https://pub.dev/packages/flutter_map)

If you enjoy the app: **[Buy me a coffee ☕](https://buymeacoffee.com/mzcoffee)**
