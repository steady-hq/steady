import 'package:steady_core/steady_core.dart';

/// The words of the LibreLinkUp setup flow: plain facts and where to find
/// a setting, no health advice.
abstract final class LluTexts {
  static const failureTitle = 'Could not connect to LibreLinkUp';

  static const emailKey = 'email';
  static const passwordKey = 'password';

  static SetupCredentials signIn({String? email, String? errorText}) =>
      SetupCredentials(
        title: 'Sign in to LibreLinkUp',
        body:
            'Use the LibreLinkUp account that follows your sensor. The '
            'password stays in this phone’s secure storage and goes only to '
            'LibreLinkUp.',
        fields: [
          SetupField(
            key: emailKey,
            label: 'Email',
            kind: SetupFieldKind.email,
            initialValue: email,
          ),
          const SetupField(
            key: passwordKey,
            label: 'Password',
            kind: SetupFieldKind.password,
          ),
        ],
        errorText: errorText,
        helpTitle: noAccountTitle,
        helpSteps: noAccountSteps,
      );

  /// Under the sign-in fields: how to get a follower account.
  static const noAccountTitle = 'Don’t have a LibreLinkUp account yet?';
  static const noAccountSteps = [
    'In your Libre app, open Connected Apps, then LibreLinkUp.',
    'Invite an email you can sign in with.',
    'Accept the invitation in the LibreLinkUp app.',
  ];

  static const missingFields = 'Enter the email and password.';
  static const wrongPassword =
      'LibreLinkUp did not accept this email and password.';

  static const signingIn = SetupSearching(title: 'Signing in to LibreLinkUp');

  static SetupInfo acceptDocument(String type) => SetupInfo(
    title: switch (type) {
      'pp' => 'Accept the LibreLinkUp privacy notice',
      _ => 'Accept the LibreLinkUp terms',
    },
    body:
        'LibreLinkUp asks this account to accept its updated '
        '${type == 'pp' ? 'privacy notice' : 'terms of use'} before it '
        'shares readings. You can read them in the LibreLinkUp app. '
        'Accepting here is the same as accepting there.',
    actionLabel: 'Accept and continue',
  );

  static const unsupportedStep = SetupFailed(
    title: 'LibreLinkUp needs you in its app',
    body:
        'Open the LibreLinkUp app, sign in with this account and finish '
        'what it asks for, then try again here.',
    kind: SourceErrorKind.authFailed,
  );

  static const noConnections = SetupFailed(
    title: 'No one shares glucose with this account yet',
    body:
        'In your Libre app, open Connected Apps, choose LibreLinkUp and '
        'invite this email. Accept the invitation in the LibreLinkUp app, '
        'then try again.',
    kind: SourceErrorKind.sensorNotFound,
  );

  static const rateLimited = SetupFailed(
    title: 'Too many sign-in attempts',
    body:
        'LibreLinkUp paused sign-ins for this account for a few minutes. '
        'Wait a little, then try again.',
    kind: SourceErrorKind.rateLimited,
  );

  static const network = SetupFailed(
    title: 'No connection to LibreLinkUp',
    body: 'Check that the phone is online, then try again.',
    kind: SourceErrorKind.network,
  );

  static SetupFailed unavailable(String? detail) => SetupFailed(
    title: 'LibreLinkUp is not available right now',
    body:
        'LibreLinkUp did not answer the way Steady expects. Try again '
        'later.${detail == null ? '' : ' ($detail)'}',
    kind: SourceErrorKind.unavailable,
  );

  static SetupDone done({
    required String name,
    required int readings,
    required int following,
  }) {
    final who = name.isEmpty ? 'the first person' : name;
    final found = readings > 0
        ? 'Found $readings readings from the last 12 hours.'
        : 'No readings from the last 12 hours yet. Check that the sensor '
              'app is running and sharing.';
    final more = following > 1
        ? ' This account follows $following people; Steady shows $who.'
        : '';
    return SetupDone(
      title: 'Connected to LibreLinkUp',
      body:
          '${name.isEmpty ? 'Showing the glucose shared with this account.' : 'Showing glucose shared by $name.'} '
          '$found$more',
    );
  }
}
