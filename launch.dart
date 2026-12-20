import 'package:url_launcher/url_launcher.dart';

/// Opens WhatsApp with a message. [phone] may be empty (user picks the chat).
Future<bool> openWhatsApp(String phone, String message) async {
  var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 10) digits = '91$digits'; // Indian mobile number
  final uri = Uri.parse(
      'https://wa.me/${digits.isEmpty ? '' : digits}?text=${Uri.encodeComponent(message)}');
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

Future<bool> callPhone(String phone) async {
  try {
    return await launchUrl(Uri(scheme: 'tel', path: phone));
  } catch (_) {
    return false;
  }
}
