/// Port of `models/response/AccountMenuResponse.kt`.
library;

import '../../json.dart';
import '../account_info.dart';
import '../runs.dart';
import '../thumbnails.dart';

/// data class
class AccountMenuResponse {
  final List<TranscriptAction> actions;

  const AccountMenuResponse({this.actions = const []});

  factory AccountMenuResponse.fromJson(Map<String, Object?> json) =>
      AccountMenuResponse(
        actions: (jlist(json['actions']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(TranscriptAction.fromJson)
            .toList(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'actions': actions.map((a) => a.toJson()).toList(),
      };

  /// data class
}

AccountMenuResponse.ActionAction.ActionOpenPopupAction? _openPopupOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : AccountMenuResponse.ActionAction.ActionOpenPopupAction.fromJson(map);
}

AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup? _popupOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup.fromJson(map);
}

AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup.ActionPopupContent?
    _popupContentOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup.ActionPopupContent
          .fromJson(map);
}

AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup.ActionMultiPageMenuRenderer?
    _multiPageMenuOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup.ActionMultiPageMenuRenderer
          .fromJson(map);
}

AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup.ActionMultiPageMenuRenderer.ActionHeader?
    _headerOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : AccountMenuResponse.ActionAction.ActionOpenPopupAction.ActionPopup
          .ActionMultiPageMenuRenderer.ActionHeader.fromJson(map);
}

AccountMenuResponse
        .ActionAction
        .ActionOpenPopupAction
        .ActionPopup
        .ActionMultiPageMenuRenderer
        .ActionHeader
        .ActionActiveAccountHeaderRenderer?
    _activeAccountOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : AccountMenuResponse
          .ActionAction.ActionOpenPopupAction.ActionPopup.ActionMultiPageMenuRenderer.ActionHeader
          .ActionActiveAccountHeaderRenderer.fromJson(map);
}

Runs? _runsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Runs.fromJson(map);
}

Thumbnails? _thumbnailsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Thumbnails.fromJson(map);
}
class TranscriptAction {
  final AccountMenuResponseOpenPopupAction? openPopupAction;

  const TranscriptAction({this.openPopupAction});

  factory TranscriptAction.fromJson(Map<String, Object?> json) => TranscriptAction(
        openPopupAction: _openPopupOf(json['openPopupAction']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (openPopupAction != null)
          'openPopupAction': openPopupAction!.toJson(),
      };

  /// data class
}

class AccountMenuResponseOpenPopupAction {
  final AccountMenuResponsePopup? popup;

  const AccountMenuResponseOpenPopupAction({this.popup});

  factory AccountMenuResponseOpenPopupAction.fromJson(Map<String, Object?> json) =>
      AccountMenuResponseOpenPopupAction(popup: _popupOf(json['popup']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (popup != null) 'popup': popup!.toJson(),
      };

  /// data class
}

class AccountMenuResponsePopup {
  final AccountMenuResponseMultiPageMenuRenderer? multiPageMenuRenderer;
  final AccountMenuResponsePopupContent? popupContent;

  const AccountMenuResponsePopup({this.multiPageMenuRenderer, this.popupContent});

  factory AccountMenuResponsePopup.fromJson(Map<String, Object?> json) => AccountMenuResponsePopup(
        multiPageMenuRenderer:
            _multiPageMenuOf(json['multiPageMenuRenderer']),
        popupContent: _popupContentOf(json['popupContent']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (multiPageMenuRenderer != null)
          'multiPageMenuRenderer': multiPageMenuRenderer!.toJson(),
        if (popupContent != null) 'popupContent': popupContent!.toJson(),
      };

  /// data class

  /// data class
}

class AccountMenuResponsePopupContent {
  final AccountMenuResponseMultiPageMenuRenderer? multiPageMenuRenderer;

  const AccountMenuResponsePopupContent({this.multiPageMenuRenderer});

  factory AccountMenuResponsePopupContent.fromJson(Map<String, Object?> json) =>
      AccountMenuResponsePopupContent(
        multiPageMenuRenderer:
            _multiPageMenuOf(json['multiPageMenuRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (multiPageMenuRenderer != null)
          'multiPageMenuRenderer': multiPageMenuRenderer!.toJson(),
      };
}

class AccountMenuResponseMultiPageMenuRenderer {
  final BrowseResponseHeader? header;

  const AccountMenuResponseMultiPageMenuRenderer({this.header});

  factory AccountMenuResponseMultiPageMenuRenderer.fromJson(Map<String, Object?> json) =>
      AccountMenuResponseMultiPageMenuRenderer(header: _headerOf(json['header']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (header != null) 'header': header!.toJson(),
      };

  /// data class
}

class AccountMenuResponseHeader {
  final AccountMenuResponseActiveAccountHeaderRenderer? activeAccountHeaderRenderer;

  const BrowseResponseHeader({this.activeAccountHeaderRenderer});

  factory BrowseResponseHeader.fromJson(Map<String, Object?> json) => BrowseResponseHeader(
        activeAccountHeaderRenderer: _activeAccountOf(
            json['activeAccountHeaderRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (activeAccountHeaderRenderer != null)
          'activeAccountHeaderRenderer':
              activeAccountHeaderRenderer!.toJson(),
      };

  /// data class
}

class AccountMenuResponseActiveAccountHeaderRenderer {
  final Runs? accountName;
  final Runs? email;
  final Runs? channelHandle;
  final Thumbnails? accountPhoto;

  const AccountMenuResponseActiveAccountHeaderRenderer({
    this.accountName,
    this.email,
    this.channelHandle,
    this.accountPhoto,
  });

  factory AccountMenuResponseActiveAccountHeaderRenderer.fromJson(
          Map<String, Object?> json) =>
      AccountMenuResponseActiveAccountHeaderRenderer(
        accountName: _runsOf(json['accountName']),
        email: _runsOf(json['email']),
        channelHandle: _runsOf(json['channelHandle']),
        accountPhoto: _thumbnailsOf(json['accountPhoto']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountName != null) 'accountName': accountName!.toJson(),
        if (email != null) 'email': email!.toJson(),
        if (channelHandle != null)
          'channelHandle': channelHandle!.toJson(),
        if (accountPhoto != null)
          'accountPhoto': accountPhoto!.toJson(),
      };

  AccountInfo toAccountInfo() => AccountInfo(
        name:
            accountName?.runs?.firstOrNull?.text ?? 'Unknown',
        email: email?.runs?.firstOrNull?.text,
        channelHandle: channelHandle?.runs?.firstOrNull?.text,
        thumbnailUrl:
            accountPhoto?.thumbnails.lastOrNull?.url,
      );
}
