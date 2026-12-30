/// Port of `utils/ConnectionReuse.kt`.
library;

/// How often to repeat a request that YouTube refused because of its
/// connection.
///
/// YouTube refuses the visionOS and iOS clients on most connections that
/// start with a full TLS handshake, which was measured on Android, and
/// accepts them once the TLS session is resumed. Sessions are kept per
/// host, but HTTP/2 also sends a request over a connection to another
/// YouTube host. A cold start can therefore be refused twice: on the other
/// host's connection, and on the first one to its own host. After an
/// accepted request one repeat is enough.
class ConnectionRepeats {
  bool accepted = false;

  int get limit {
    if (!canCloseConnections) return 0;
    if (accepted) return 1;
    return 2;
  }

  void markAccepted() {
    accepted = true;
  }
}

/// Whether the transport drops the connection after a `Connection: close`
/// request header. Kept as a mutable global set by the transport adapter
/// (the dart:io adapter sets it true, matching OkHttp behaviour).
bool canCloseConnections = true;
