/// Port of `youtube/NotificationParser.kt`.
///
/// Subscriptions, their bells, and the notifications they send.
library;

import 'dart:convert';

import '../json.dart';
import '../utils/iterable.dart';
import '../utils/utils.dart';
import 'rich_text_parser.dart';
import 'watch_parser.dart';
import 'youtube_models.dart';

class NotificationParser {
  NotificationParser._();

  /// The bell sits next to the subscribe button in one of two shapes, and
  /// both mark the current choice.
  static NotificationLevel? level(Object? node) {
    final stateText = string(
        find(node, 'subscriptionNotificationToggleButtonRenderer'),
        ['currentStateId']);
    final state = stateText == null ? null : int.tryParse(stateText);
    if (state != null) {
      NotificationLevel? found;
      for (final level in NotificationLevel.values) {
        if (level.state == state) {
          found = level;
          break;
        }
      }
      return found;
    }
    var choice;
    for (final item in findAll(node, 'listItemViewModel')) {
      if (boolean(item, ['isSelected']) == true &&
          find(item, _ENDPOINT) != null) {
        choice = item;
        break;
      }
    }
    if (choice == null) {
      for (final item in findAll(node, 'menuServiceItemRenderer')) {
        if (boolean(item, ['isSelected']) == true &&
            find(item, _ENDPOINT) != null) {
          choice = item;
          break;
        }
      }
    }
    final params = string(find(choice, _ENDPOINT), ['params']);
    if (params != null) {
      final level = requestedLevel(params);
      if (level != null) return level;
    }
    // Newer pages keep the state apart from the button, as
    // SUBSCRIPTION_NOTIFICATION_STATE_ALL and so on.
    final states = WatchParser.mutations(node)
        .map((it) => jstr(find(at(it, ['payload']), 'state')))
        .whereType<String>()
        .where((it) => it.contains('NOTIFICATION'))
        .toList();
    if (states.length != 1) return null;
    final it = states.single;
    if (it.endsWith('_ALL')) return NotificationLevel.all;
    if (it.endsWith('_OFF') || it.endsWith('_NONE')) return NotificationLevel.none;
    return NotificationLevel.personalized;
  }

  /// Protobuf of the channel in field 1 and the level in field 2, the way
  /// youtube.com builds it.
  static String request(String channelId, NotificationLevel level) {
    if (!_CHANNEL_ID.hasMatch(channelId)) {
      throw ArgumentError('Invalid channel ID');
    }
    final channel = utf8.encode(channelId);
    final bytes = <int>[
      0x0A,
      channel.length,
      ...channel,
      0x12,
      2,
      8,
      level.request,
      0x18,
      0,
      0x20,
      4,
    ];
    return base64UrlEncode(bytes).replaceAll('=', '%3D');
  }

  static NotificationLevel? requestedLevel(String params) {
    String? encoded;
    try {
      encoded = decodeQueryComponent(params);
    } catch (_) {
      encoded = null;
    }
    if (encoded == null) return null;
    var normalized = encoded.replaceAll('+', '-').replaceAll('/', '_');
    normalized = normalized.replaceAll('=', '');
    while (normalized.length % 4 != 0) {
      normalized += '=';
    }
    List<int>? bytes;
    try {
      bytes = base64Url.decode(normalized);
    } catch (_) {
      return null;
    }
    if (bytes.length < 2) return null;
    final at = 2 + bytes[1];
    if (bytes.length <= at || bytes[at] != 0x12) return null;
    if (bytes.length <= at + 2 || bytes[at + 2] != 8) return null;
    final value = bytes.length > at + 3 ? bytes[at + 3] : null;
    for (final level in NotificationLevel.values) {
      if (level.request == value) return level;
    }
    return null;
  }

  static List<SubscribedChannel> subscribedChannels(Object? root) =>
      findAll(root, 'guideEntryRenderer')
          .map((entry) {
            final id = string(entry,
                ['navigationEndpoint', 'browseEndpoint', 'browseId']);
            if (id == null || !id.startsWith('UC')) return null;
            final name = text(entry, ['formattedTitle']);
            if (name == null) return null;
            return SubscribedChannel(
              id: id,
              name: name,
              avatar: largestImage(entry, ['thumbnail', 'thumbnails']),
              hasNew: (string(entry, ['presentationStyle']) ?? '')
                  .endsWith('_NEW_CONTENT'),
              isLive: boolean(entry, ['badges', 'liveBroadcasting']) == true,
            );
          })
          .whereType<SubscribedChannel>()
          .toList()
          .distinctBy((it) => it.id)
          .toList();

  static NotificationsPage page(Object? root) {
    final notifications = findAll(root, 'notificationRenderer')
        .map(_notification)
        .whereType<Notification>()
        .toList()
        .distinctBy((it) => it.id)
        .toList();
    String? continuation;
    for (final renderer in findAll(root, 'continuationItemRenderer')) {
      final token = string(
          find(renderer, 'getNotificationMenuEndpoint'), ['ctoken']);
      if (token != null) {
        continuation = token;
        break;
      }
    }
    return NotificationsPage(
        notifications: notifications, continuation: continuation);
  }

  static Notification? _notification(Object? node) {
    final endpoint = at(node, ['navigationEndpoint']);
    final id = string(node, ['notificationId']);
    if (id == null) return null;
    final message = text(node, ['shortMessage']);
    if (message == null) return null;
    final commentsVideoId =
        string(endpoint, ['getCommentsFromInboxCommand', 'videoId']);
    return Notification(
      id: id,
      text: message,
      sentText: text(node, ['sentTimeText']),
      avatar: largestImage(node, ['thumbnail', 'thumbnails']),
      thumbnail: largestImage(node, ['videoThumbnail', 'thumbnails']),
      read: boolean(node, ['read']) == true,
      // Replies to a comment open the video they were left on.
      target: commentsVideoId != null
          ? LinkTargetVideo(commentsVideoId, null)
          : RichTextParser.target(endpoint, null),
    );
  }

  static int unseen(Object? root) {
    final value = string(root, ['unseenCount']) ??
        string(find(root, 'updateNotificationsUnseenCountAction'),
            ['unseenCount']);
    return value == null ? 0 : (int.tryParse(value) ?? 0);
  }

  static List<AccountSetting> settings(Object? root) {
    final result = <AccountSetting>[];
    for (final node in findAll(root, 'settingsSwitchRenderer')) {
      final change =
          find(at(node, ['enableServiceEndpoint']), 'setSettingEndpoint') ??
              find(at(node, ['disableServiceEndpoint']), 'setSettingEndpoint');
      final id = string(change, ['settingItemId']);
      if (id == null) continue;
      final title = text(node, ['title']);
      if (title == null) continue;
      result.add(AccountSetting(
        id: id,
        title: title,
        hint: text(node, ['subtitle']),
        enabled: boolean(node, ['enabled']) == true,
        clientId: string(change, ['settingItemIdForClient']),
      ));
    }
    return result;
  }

  static const String _ENDPOINT = 'modifyChannelNotificationPreferenceEndpoint';
  static final RegExp _CHANNEL_ID = RegExp(r'UC[A-Za-z0-9_-]{22}');
}
