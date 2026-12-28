import 'package:flutter/material.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:intl/intl.dart';

import '../l10n.dart';
import '../services/api.dart';
import '../services/emojis.dart';
import '../services/games.dart';
import '../services/settings.dart';

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

/// Shows a friendly error for anything thrown by a user action.
void showError(BuildContext context, Object e) {
  final l = L.of(context);
  final text = switch (e) {
    FileTooLarge() => l.t('tooLarge'),
    _ => '${l.t('error')}: ${e.toString().split('\n').first}',
  };
  toast(context, text);
}

String formatTime(BuildContext context, DateTime t) =>
    DateFormat.jm(Localizations.localeOf(context).languageCode).format(t);

String formatChatDate(BuildContext context, DateTime t) {
  final l = L.of(context);
  final now = DateTime.now();
  final d = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  if (d == today) return formatTime(context, t);
  if (d == today.subtract(const Duration(days: 1))) return l.t('yesterday');
  return formatDate(context, t, short: true);
}

bool get _hijri => Settings.hijriNow;

/// A day, in Hijri or Gregorian as the person chose: "13 رجب 1448 هـ" or
/// "13 مارس 2016"; [short] gives "13/7/1448".
String formatDate(BuildContext context, DateTime t, {bool short = false}) {
  final lang = Localizations.localeOf(context).languageCode;
  if (!_hijri) return (short ? DateFormat.yMd(lang) : DateFormat.yMMMMd(lang)).format(t);
  HijriCalendar.language = lang == 'ar' ? 'ar' : 'en';
  final h = HijriCalendar.fromDate(t);
  if (short) return '${h.hDay}/${h.hMonth}/${h.hYear}';
  return '${h.hDay} ${h.longMonthName} ${h.hYear} ${lang == 'ar' ? 'هـ' : 'AH'}';
}

String formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
}

String contentTypeFor(String path) {
  final ext = path.split('.').last.toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'mp4' => 'video/mp4',
    'mov' => 'video/quicktime',
    'webm' => 'video/webm',
    '3gp' => 'video/3gpp',
    'm4a' => 'audio/mp4',
    'aac' => 'audio/aac',
    'mp3' => 'audio/mpeg',
    'pdf' => 'application/pdf',
    'txt' => 'text/plain',
    'zip' => 'application/zip',
    'doc' => 'application/msword',
    'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'apk' => 'application/vnd.android.package-archive',
    _ => 'application/octet-stream',
  };
}

/// Short label for the chat list ("📷 Photo" etc).
/// "🎮 Playing Fortnite on the phone".
String playingLabel(L l, Activity a) => l
    .t('playing')
    .replaceAll('{game}', a.game)
    .replaceAll(
      '{device}',
      l.t(switch (a.device) {
        'phone' => 'onPhone',
        'pc' => 'onPc',
        _ => 'onConsole',
      }),
    );

String lastMessageLabel(L l, String? type, String? text) => switch (type) {
  'image' => '📷 ${l.t('photo')}',
  'video' => '🎬 ${l.t('video')}',
  'voice' => '🎤 ${l.t('voiceMessage')}',
  'sticker' => '✨ ${l.t('sticker')}',
  'call' => '📞 ${l.t('callMsg')}',
  'file' => '📎 ${text ?? l.t('file')}',
  'poll' => '📊 ${text ?? l.t('poll')}',
  _ => CustomEmojis.plain(text ?? ''),
};
