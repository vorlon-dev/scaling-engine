/// Port of `models/body/AccountMenuBody.kt`.
library;

import '../context.dart';

/// data class
class AccountMenuBody {
  final Context context;

  const AccountMenuBody(this.context);

  Map<String, Object?> toJson() => {'context': context.toJson()};
}
