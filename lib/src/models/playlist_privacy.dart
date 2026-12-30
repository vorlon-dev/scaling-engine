/// Port of `models/PlaylistPrivacy.kt`.
library;

/// Who can open a playlist. YouTube requires the account to have a channel
/// for anything but [PlaylistPrivacy.private].
enum PlaylistPrivacy {
  private,
  unlisted,
  public,
}
