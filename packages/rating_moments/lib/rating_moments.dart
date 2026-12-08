/// Decides, on the device, when an app may ask for a store rating.
///
/// The app reports what happens ([RatingMoments.noteActiveDay],
/// [RatingMoments.noteTrouble]) and, at a moment it considers good, asks
/// [RatingMoments.check] whether to show the system rating prompt now.
/// Everything is kept in a small JSON record through a [RatingStore];
/// nothing leaves the device.
library;

export 'src/policy.dart';
export 'src/record.dart';
export 'src/rules.dart';
export 'src/moments.dart';
