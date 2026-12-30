/// Port of `models/body/AccountsListBody.kt`.
library;

import '../context.dart';

/// data class
class AccountsListBody {
  final Context context;
  final String requestType;
  final String callCircumstance;

  const AccountsListBody({
    required this.context,
    required this.requestType,
    required this.callCircumstance,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'requestType': requestType,
        'callCircumstance': callCircumstance,
      };
}
