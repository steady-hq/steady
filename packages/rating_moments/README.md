# rating_moments

Decides, on the device, when an app may ask for a store rating. Pure Dart
with no dependencies and nothing about Steady in it, so it can be lifted
into another app.

- **Who:** the app first ran at least 14 days ago, and the person was
  active on at least 8 of the last 14 local days (the app says what an
  active day is with `noteActiveDay` or `noteActiveDays`).
- **When:** only when the app calls `check` at a moment it thinks is
  calm, at least 10 seconds after coming to the front, and not within 24
  hours of `noteTrouble`.
- **How often:** once per app version, 120 days apart, at most twice in
  any 365 days.

Everything lives in one JSON record behind a `RatingStore`; nothing leaves
the device. The thresholds are in `RatingPolicy`.

```dart
final moments = RatingMoments(store: myStore, now: clock, version: '1.2.0');
await moments.noteActiveDay();
final verdict = await moments.check(calm: true, openedAt: openedAt);
if (verdict.ask) {
  await moments.noteAsked();
  // show the system rating prompt
}
```
