import '../model/glucose_reading.dart';

/// A health store that glucose readings can be saved to, such as Apple
/// Health or Health Connect. Every method throws `SourceException` on
/// failure.
abstract interface class GlucoseExportTarget {
  /// The store's product name, for settings texts ("Apple Health").
  String get name;

  /// Shows the system sheet that asks to save (and read) glucose. False
  /// when the person declined or the sheet could not be shown. Apple
  /// Health hides a declined read, so true only means saving may work.
  Future<bool> requestAccess();

  /// Times of the glucose samples other apps saved with
  /// `from <= time <= to`, so a reading they already have is not saved
  /// twice. Samples Steady saved itself are left out. Empty when the store
  /// does not let Steady read.
  Future<List<DateTime>> othersSamples(DateTime from, DateTime to);

  /// Whether saving is allowed now: false when the store refuses it (the
  /// person turned it off in the store's settings), null where the store
  /// does not tell.
  Future<bool?> canWrite();

  /// Saves the readings, oldest first. Saving the same reading again must
  /// not make a second sample where the store can prevent it.
  Future<void> write(List<GlucoseReading> readings);
}
