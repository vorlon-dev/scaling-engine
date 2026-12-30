/// Port of `models/response/AccountsListResponse.kt`.
///
/// Response from the InnerTube `account/accounts_list` endpoint used to
/// enumerate YouTube channels (brand accounts) associated with the signed-in
/// Google account.
library;

import '../../json.dart';
import '../runs.dart';
import '../thumbnails.dart';

/// data class
class AccountsListResponse {
  final List<AccountsListAction> actions;

  const AccountsListResponse({this.actions = const []});

  factory AccountsListResponse.fromJson(Map<String, Object?> json) =>
      AccountsListResponse(
        actions: (jlist(json['actions']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(AccountsListAction.fromJson)
            .toList(),
      );

  List<AccountsListResponseAccount> extractAccounts() {
    final accounts = <AccountsListResponseAccount>[];
    for (final action in actions) {
      final popupSections =
          action.getMultiPageMenuAction?.menu?.multiPageMenuRenderer?.sections ??
              const <MenuSection>[];
      for (final section in popupSections) {
        final sectionRenderer = section.accountSectionListRenderer;
        if (sectionRenderer == null) continue;
        for (final itemSection in sectionRenderer.contents) {
          final itemSectionRenderer = itemSection.accountItemSectionRenderer;
          if (itemSectionRenderer == null) continue;
          for (final content in itemSectionRenderer.contents) {
            final item = content.accountItem;
            if (item == null) continue;
            accounts.add(_popupAccountToAccount(item));
          }
        }
      }

      final pageContents =
          action.updateChannelSwitcherPageAction?.page
                  ?.channelSwitcherPageRenderer?.contents ??
              const <PageAccountItemContent>[];
      for (final content in pageContents) {
        final item = content.accountItemRenderer;
        if (item == null) continue;
        accounts.add(_pageAccountToAccount(item));
      }
    }
    return accounts;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'actions': actions.map((a) => a.toJson()).toList(),
      };

  /// data class
}

/// data class
class AccountsListAction {
  final GetMultiPageMenuAction? getMultiPageMenuAction;
  final UpdateChannelSwitcherPageAction? updateChannelSwitcherPageAction;

  const AccountsListAction({
    this.getMultiPageMenuAction,
    this.updateChannelSwitcherPageAction,
  });

  factory AccountsListAction.fromJson(Map<String, Object?> json) =>
      AccountsListAction(
        getMultiPageMenuAction:
            _getMultiPageMenuActionOf(json['getMultiPageMenuAction']),
        updateChannelSwitcherPageAction: _updateChannelSwitcherPageActionOf(
            json['updateChannelSwitcherPageAction']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (getMultiPageMenuAction != null)
          'getMultiPageMenuAction': getMultiPageMenuAction!.toJson(),
        if (updateChannelSwitcherPageAction != null)
          'updateChannelSwitcherPageAction':
              updateChannelSwitcherPageAction!.toJson(),
      };
}

/// data class
class GetMultiPageMenuAction {
  final MultiPageMenu? menu;

  const GetMultiPageMenuAction({this.menu});

  factory GetMultiPageMenuAction.fromJson(Map<String, Object?> json) =>
      GetMultiPageMenuAction(menu: _multiPageMenuOf(json['menu']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (menu != null) 'menu': menu!.toJson(),
      };
}

/// data class
class MultiPageMenu {
  final MultiPageMenuRenderer? multiPageMenuRenderer;

  const MultiPageMenu({this.multiPageMenuRenderer});

  factory MultiPageMenu.fromJson(Map<String, Object?> json) =>
      MultiPageMenu(
          multiPageMenuRenderer:
              _multiPageMenuRendererOf(json['multiPageMenuRenderer']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (multiPageMenuRenderer != null)
          'multiPageMenuRenderer': multiPageMenuRenderer!.toJson(),
      };
}

/// data class
class MultiPageMenuRenderer {
  final List<MenuSection> sections;

  const MultiPageMenuRenderer({this.sections = const []});

  factory MultiPageMenuRenderer.fromJson(Map<String, Object?> json) =>
      MultiPageMenuRenderer(
        sections: (jlist(json['sections']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(MenuSection.fromJson)
            .toList(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'sections': sections.map((s) => s.toJson()).toList(),
      };
}

/// data class
class MenuSection {
  final AccountSectionListRenderer? accountSectionListRenderer;

  const MenuSection({this.accountSectionListRenderer});

  factory MenuSection.fromJson(Map<String, Object?> json) => MenuSection(
        accountSectionListRenderer:
            _accountSectionListRendererOf(json['accountSectionListRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountSectionListRenderer != null)
          'accountSectionListRenderer': accountSectionListRenderer!.toJson(),
      };
}

/// data class
class AccountSectionListRenderer {
  final AccountSectionHeader? header;
  final List<AccountItemSection> contents;

  const AccountSectionListRenderer(
      {this.header, this.contents = const []});

  factory AccountSectionListRenderer.fromJson(Map<String, Object?> json) =>
      AccountSectionListRenderer(
        header: _accountSectionHeaderOf(json['header']),
        contents: (jlist(json['contents']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(AccountItemSection.fromJson)
            .toList(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (header != null) 'header': header!.toJson(),
        'contents': contents.map((c) => c.toJson()).toList(),
      };
}

/// data class
class AccountSectionHeader {
  final GoogleAccountHeaderRenderer? googleAccountHeaderRenderer;

  const AccountSectionHeader({this.googleAccountHeaderRenderer});

  factory AccountSectionHeader.fromJson(Map<String, Object?> json) =>
      AccountSectionHeader(
        googleAccountHeaderRenderer: _googleAccountHeaderRendererOf(
            json['googleAccountHeaderRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (googleAccountHeaderRenderer != null)
          'googleAccountHeaderRenderer': googleAccountHeaderRenderer!.toJson(),
      };
}

/// data class
class GoogleAccountHeaderRenderer {
  final Runs? name;
  final Runs? email;

  const GoogleAccountHeaderRenderer({this.name, this.email});

  factory GoogleAccountHeaderRenderer.fromJson(Map<String, Object?> json) =>
      GoogleAccountHeaderRenderer(
        name: _runsOf(json['name']),
        email: _runsOf(json['email']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (name != null) 'name': name!.toJson(),
        if (email != null) 'email': email!.toJson(),
      };
}

/// data class
class AccountItemSection {
  final AccountItemSectionRenderer? accountItemSectionRenderer;

  const AccountItemSection({this.accountItemSectionRenderer});

  factory AccountItemSection.fromJson(Map<String, Object?> json) =>
      AccountItemSection(
        accountItemSectionRenderer:
            _accountItemSectionRendererOf(json['accountItemSectionRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountItemSectionRenderer != null)
          'accountItemSectionRenderer': accountItemSectionRenderer!.toJson(),
      };
}

/// data class
class AccountItemSectionRenderer {
  final List<AccountItemContent> contents;

  const AccountItemSectionRenderer({this.contents = const []});

  factory AccountItemSectionRenderer.fromJson(Map<String, Object?> json) =>
      AccountItemSectionRenderer(
        contents: (jlist(json['contents']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(AccountItemContent.fromJson)
            .toList(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'contents': contents.map((c) => c.toJson()).toList(),
      };
}

/// data class
class AccountItemContent {
  final PopupAccountItem? accountItem;

  const AccountItemContent({this.accountItem});

  factory AccountItemContent.fromJson(Map<String, Object?> json) =>
      AccountItemContent(accountItem: _popupAccountItemOf(json['accountItem']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountItem != null) 'accountItem': accountItem!.toJson(),
      };
}

/// data class
class PopupAccountItem {
  final Runs? accountName;
  final Runs? accountByline;
  final Runs? channelHandle;
  final Thumbnails? accountPhoto;
  final bool isSelected;
  final AccountItemServiceEndpoint? serviceEndpoint;

  const PopupAccountItem({
    this.accountName,
    this.accountByline,
    this.channelHandle,
    this.accountPhoto,
    this.isSelected = false,
    this.serviceEndpoint,
  });

  factory PopupAccountItem.fromJson(Map<String, Object?> json) =>
      PopupAccountItem(
        accountName: _runsOf(json['accountName']),
        accountByline: _runsOf(json['accountByline']),
        channelHandle: _runsOf(json['channelHandle']),
        accountPhoto: _thumbnailsOf(json['accountPhoto']),
        isSelected: jbool(json['isSelected']) ?? false,
        serviceEndpoint:
            _accountItemServiceEndpointOf(json['serviceEndpoint']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountName != null) 'accountName': accountName!.toJson(),
        if (accountByline != null) 'accountByline': accountByline!.toJson(),
        if (channelHandle != null) 'channelHandle': channelHandle!.toJson(),
        if (accountPhoto != null) 'accountPhoto': accountPhoto!.toJson(),
        'isSelected': isSelected,
        if (serviceEndpoint != null) 'serviceEndpoint': serviceEndpoint!.toJson(),
      };
}

/// data class
class UpdateChannelSwitcherPageAction {
  final ChannelSwitcherPage? page;

  const UpdateChannelSwitcherPageAction({this.page});

  factory UpdateChannelSwitcherPageAction.fromJson(Map<String, Object?> json) =>
      UpdateChannelSwitcherPageAction(page: _channelSwitcherPageOf(json['page']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (page != null) 'page': page!.toJson(),
      };
}

/// data class
class ChannelSwitcherPage {
  final ChannelSwitcherPageRenderer? channelSwitcherPageRenderer;

  const ChannelSwitcherPage({this.channelSwitcherPageRenderer});

  factory ChannelSwitcherPage.fromJson(Map<String, Object?> json) =>
      ChannelSwitcherPage(
        channelSwitcherPageRenderer: _channelSwitcherPageRendererOf(
            json['channelSwitcherPageRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (channelSwitcherPageRenderer != null)
          'channelSwitcherPageRenderer': channelSwitcherPageRenderer!.toJson(),
      };
}

/// data class
class ChannelSwitcherPageRenderer {
  final List<PageAccountItemContent> contents;

  const ChannelSwitcherPageRenderer({this.contents = const []});

  factory ChannelSwitcherPageRenderer.fromJson(Map<String, Object?> json) =>
      ChannelSwitcherPageRenderer(
        contents: (jlist(json['contents']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(PageAccountItemContent.fromJson)
            .toList(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'contents': contents.map((c) => c.toJson()).toList(),
      };
}

/// data class
class PageAccountItemContent {
  final PageAccountItem? accountItemRenderer;

  const PageAccountItemContent({this.accountItemRenderer});

  factory PageAccountItemContent.fromJson(Map<String, Object?> json) =>
      PageAccountItemContent(
          accountItemRenderer: _pageAccountItemOf(json['accountItemRenderer']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountItemRenderer != null)
          'accountItemRenderer': accountItemRenderer!.toJson(),
      };
}

/// data class
class PageAccountItem {
  final Runs? accountName;
  final Runs? accountByline;
  final Runs? channelHandle;
  final Thumbnails? accountPhoto;
  final bool isSelected;
  final AccountItemServiceEndpoint? serviceEndpoint;

  const PageAccountItem({
    this.accountName,
    this.accountByline,
    this.channelHandle,
    this.accountPhoto,
    this.isSelected = false,
    this.serviceEndpoint,
  });

  factory PageAccountItem.fromJson(Map<String, Object?> json) =>
      PageAccountItem(
        accountName: _runsOf(json['accountName']),
        accountByline: _runsOf(json['accountByline']),
        channelHandle: _runsOf(json['channelHandle']),
        accountPhoto: _thumbnailsOf(json['accountPhoto']),
        isSelected: jbool(json['isSelected']) ?? false,
        serviceEndpoint: _accountItemServiceEndpointOf(json['serviceEndpoint']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountName != null) 'accountName': accountName!.toJson(),
        if (accountByline != null) 'accountByline': accountByline!.toJson(),
        if (channelHandle != null) 'channelHandle': channelHandle!.toJson(),
        if (accountPhoto != null) 'accountPhoto': accountPhoto!.toJson(),
        'isSelected': isSelected,
        if (serviceEndpoint != null) 'serviceEndpoint': serviceEndpoint!.toJson(),
      };
}

/// data class
class AccountItemServiceEndpoint {
  final SelectActiveIdentityEndpoint? selectActiveIdentityEndpoint;

  const AccountItemServiceEndpoint({this.selectActiveIdentityEndpoint});

  factory AccountItemServiceEndpoint.fromJson(Map<String, Object?> json) =>
      AccountItemServiceEndpoint(
        selectActiveIdentityEndpoint: _selectActiveIdentityEndpointOf(
            json['selectActiveIdentityEndpoint']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (selectActiveIdentityEndpoint != null)
          'selectActiveIdentityEndpoint':
              selectActiveIdentityEndpoint!.toJson(),
      };
}

/// data class
class SelectActiveIdentityEndpoint {
  final List<SupportedToken> supportedTokens;

  const SelectActiveIdentityEndpoint({this.supportedTokens = const []});

  factory SelectActiveIdentityEndpoint.fromJson(Map<String, Object?> json) =>
      SelectActiveIdentityEndpoint(
        supportedTokens: (jlist(json['supportedTokens']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(SupportedToken.fromJson)
            .toList(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'supportedTokens': supportedTokens.map((t) => t.toJson()).toList(),
      };
}

/// data class
class SupportedToken {
  final AccountSigninToken? accountSigninToken;
  final PageIdToken? pageIdToken;
  final DatasyncIdToken? datasyncIdToken;

  const SupportedToken({
    this.accountSigninToken,
    this.pageIdToken,
    this.datasyncIdToken,
  });

  factory SupportedToken.fromJson(Map<String, Object?> json) =>
      SupportedToken(
        accountSigninToken:
            _accountSigninTokenOf(json['accountSigninToken']),
        pageIdToken: _pageIdTokenOf(json['pageIdToken']),
        datasyncIdToken: _datasyncIdTokenOf(json['datasyncIdToken']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (accountSigninToken != null)
          'accountSigninToken': accountSigninToken!.toJson(),
        if (pageIdToken != null) 'pageIdToken': pageIdToken!.toJson(),
        if (datasyncIdToken != null)
          'datasyncIdToken': datasyncIdToken!.toJson(),
      };
}

/// data class
class AccountSigninToken {
  final String? signinUrl;

  const AccountSigninToken({this.signinUrl});

  factory AccountSigninToken.fromJson(Map<String, Object?> json) =>
      AccountSigninToken(signinUrl: jstr(json['signinUrl']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (signinUrl != null) 'signinUrl': signinUrl,
      };
}

/// data class
class PageIdToken {
  final String? pageId;

  const PageIdToken({this.pageId});

  factory PageIdToken.fromJson(Map<String, Object?> json) =>
      PageIdToken(pageId: jstr(json['pageId']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (pageId != null) 'pageId': pageId,
      };
}

/// data class
class DatasyncIdToken {
  final String? datasyncIdToken;

  const DatasyncIdToken({this.datasyncIdToken});

  factory DatasyncIdToken.fromJson(Map<String, Object?> json) =>
      DatasyncIdToken(datasyncIdToken: jstr(json['datasyncIdToken']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (datasyncIdToken != null) 'datasyncIdToken': datasyncIdToken,
      };
}

AccountsListResponse.AccountAccount _popupAccountToAccount(PopupAccountItem item) {
  final endpoint = item.serviceEndpoint?.selectActiveIdentityEndpoint;
  final tokens = endpoint?.supportedTokens ?? const <SupportedToken>[];
  String? signinUrl;
  String? pageId;
  String? dataSyncId;
  for (final token in tokens) {
    signinUrl ??= token.accountSigninToken?.signinUrl;
    pageId ??= token.pageIdToken?.pageId;
    dataSyncId ??= token.datasyncIdToken?.datasyncIdToken;
  }
  return AccountsListResponse.AccountAccount(
    name: item.accountName?.runs?.firstOrNull?.text ?? '',
    byline: item.accountByline?.runs?.firstOrNull?.text,
    channelHandle: item.channelHandle?.runs?.firstOrNull?.text,
    thumbnailUrl: item.accountPhoto?.thumbnails.lastOrNull?.url,
    isSelected: item.isSelected,
    signinUrl: signinUrl,
    pageId: pageId,
    dataSyncId: dataSyncId,
  );
}

AccountsListResponse.AccountAccount _pageAccountToAccount(PageAccountItem item) {
  final endpoint = item.serviceEndpoint?.selectActiveIdentityEndpoint;
  final tokens = endpoint?.supportedTokens ?? const <SupportedToken>[];
  String? signinUrl;
  String? pageId;
  String? dataSyncId;
  for (final token in tokens) {
    signinUrl ??= token.accountSigninToken?.signinUrl;
    pageId ??= token.pageIdToken?.pageId;
    dataSyncId ??= token.datasyncIdToken?.datasyncIdToken;
  }
  return AccountsListResponse.AccountAccount(
    name: item.accountName?.runs?.firstOrNull?.text ?? '',
    byline: item.accountByline?.runs?.firstOrNull?.text,
    channelHandle: item.channelHandle?.runs?.firstOrNull?.text,
    thumbnailUrl: item.accountPhoto?.thumbnails.lastOrNull?.url,
    isSelected: item.isSelected,
    signinUrl: signinUrl,
    pageId: pageId,
    dataSyncId: dataSyncId,
  );
}

GetMultiPageMenuAction? _getMultiPageMenuActionOf(
    Object? value) {
  final map = jmap(value);
  return map == null ? null : GetMultiPageMenuAction.fromJson(map);
}

UpdateChannelSwitcherPageAction? _updateChannelSwitcherPageActionOf(
    Object? value) {
  final map = jmap(value);
  return map == null ? null : UpdateChannelSwitcherPageAction.fromJson(map);
}

MultiPageMenu? _multiPageMenuOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : MultiPageMenu.fromJson(map);
}

MultiPageMenuRenderer? _multiPageMenuRendererOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : MultiPageMenuRenderer.fromJson(map);
}

AccountSectionListRenderer? _accountSectionListRendererOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : AccountSectionListRenderer.fromJson(map);
}

AccountSectionHeader? _accountSectionHeaderOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : AccountSectionHeader.fromJson(map);
}

GoogleAccountHeaderRenderer? _googleAccountHeaderRendererOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : GoogleAccountHeaderRenderer.fromJson(map);
}

AccountItemSectionRenderer? _accountItemSectionRendererOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : AccountItemSectionRenderer.fromJson(map);
}

PopupAccountItem? _popupAccountItemOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PopupAccountItem.fromJson(map);
}

ChannelSwitcherPage? _channelSwitcherPageOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : ChannelSwitcherPage.fromJson(map);
}

ChannelSwitcherPageRenderer? _channelSwitcherPageRendererOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : ChannelSwitcherPageRenderer.fromJson(map);
}

PageAccountItem? _pageAccountItemOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PageAccountItem.fromJson(map);
}

AccountItemServiceEndpoint? _accountItemServiceEndpointOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : AccountItemServiceEndpoint.fromJson(map);
}

SelectActiveIdentityEndpoint? _selectActiveIdentityEndpointOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : SelectActiveIdentityEndpoint.fromJson(map);
}

AccountSigninToken? _accountSigninTokenOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : AccountSigninToken.fromJson(map);
}

PageIdToken? _pageIdTokenOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PageIdToken.fromJson(map);
}

DatasyncIdToken? _datasyncIdTokenOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : DatasyncIdToken.fromJson(map);
}

Runs? _runsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Runs.fromJson(map);
}

Thumbnails? _thumbnailsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Thumbnails.fromJson(map);
}
class AccountsListResponseAccount {
  final String name;
  final String? byline;
  final String? channelHandle;
  final String? thumbnailUrl;
  final bool isSelected;
  final String? signinUrl;
  final String? pageId;
  final String? dataSyncId;

  const AccountsListResponseAccount({
    required this.name,
    this.byline,
    this.channelHandle,
    this.thumbnailUrl,
    required this.isSelected,
    this.signinUrl,
    this.pageId,
    this.dataSyncId,
  });

  String get displayName =>
      name.trim().isNotEmpty ? name : (channelHandle ?? byline ?? 'AccountsListResponseAccount');

  Map<String, Object?> toJson() => <String, Object?>{
      'name': name,
      if (byline != null) 'byline': byline,
      if (channelHandle != null) 'channelHandle': channelHandle,
      if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
      'isSelected': isSelected,
      if (signinUrl != null) 'signinUrl': signinUrl,
      if (pageId != null) 'pageId': pageId,
      if (dataSyncId != null) 'dataSyncId': dataSyncId,
    };
}
