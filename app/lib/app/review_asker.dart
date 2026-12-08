import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:steady_core/steady_core.dart' show SecretStore;
import 'package:steady_features/steady_features.dart';

import 'links.dart';

/// Asks for a rating with the system's own prompt (StoreKit on iOS, the
/// in-app review card on Android) and opens the store's review page.
///
/// TestFlight never shows the system prompt, so a test build first shows
/// a short note saying a store build would ask now, through [navigator].
final class SystemReviewAsker implements ReviewAsker {
  SystemReviewAsker({
    required this.openUrl,
    this.testBuild = false,
    this.navigator,
  });

  final Future<bool> Function(Uri) openUrl;
  final bool testBuild;
  final GlobalKey<NavigatorState>? navigator;

  @override
  Future<void> ask() async {
    if (testBuild) await _showTestNotice();
    final review = InAppReview.instance;
    if (await review.isAvailable()) await review.requestReview();
  }

  @override
  Future<void> openReviewPage() async {
    await openUrl(SteadyLinks.writeReview);
  }

  Future<void> _showTestNotice() async {
    final context = navigator?.currentContext;
    if (context == null || !context.mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        key: const Key('rating.testNotice'),
        title: const Text(RatingCopy.testNoticeTitle),
        content: const Text(RatingCopy.testNotice),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

/// A [RatingStore] in a small key-value file.
final class KeyValueRatingStore implements RatingStore {
  KeyValueRatingStore(this.values, {this.key = 'record'});

  final SecretStore values;
  final String key;

  @override
  Future<String?> read() => values.read(key);

  @override
  Future<void> write(String json) => values.write(key, json);
}
