import '../app_preferences.dart';

/// True when the error is just "no internet / server unreachable".
bool isNetworkError(Object e) {
  final s = e.toString();
  return s.contains('SocketException') ||
      s.contains('ClientException') ||
      s.contains('Failed host lookup') ||
      s.contains('TimeoutException') ||
      s.contains('Connection closed') ||
      s.contains('Connection reset') ||
      s.contains('Connection refused') ||
      s.contains('Network is unreachable') ||
      s.contains('AuthRetryableFetchException');
}

/// A message that is safe to show to people (never raw exception text).
String friendlyError(Object e, {String? fallbackAr, String? fallbackEn}) {
  if (isNetworkError(e)) {
    return tr('لا يوجد اتصال بالإنترنت. تأكد من الشبكة وحاول مرة أخرى.',
        'No internet connection. Check your network and try again.');
  }
  return tr(fallbackAr ?? 'حدث خطأ. حاول مرة أخرى.',
      fallbackEn ?? 'Something went wrong. Please try again.');
}
