/// A failure whose message is written for the user ("Could not reach Google").
/// Screens show it as is, so [toString] is just the message.
class UserFacingError implements Exception {
  final String message;
  const UserFacingError(this.message);

  @override
  String toString() => message;
}

/// The Google session ran out; the user has to reconnect.
class GoogleSessionExpired extends UserFacingError {
  const GoogleSessionExpired() : super('Google session expired. Tap the top bar to reconnect');
}
