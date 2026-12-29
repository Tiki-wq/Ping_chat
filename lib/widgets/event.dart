import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import '../time_format.dart';
import 'emoji_text.dart';
import 'menu.dart';
import 'motion.dart';

const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

/// "Saturday 3 Jan at 14:00".
String eventTime(DateTime at) =>
    '${_days[at.weekday - 1]} ${dayMonth(at.month, at.day)} at ${clock(at)}';

/// Asks for a day and a time. Null if it is closed.
Future<DateTime?> pickTime(BuildContext context,
    {required String title,
    required DateTime start,
    String action = 'Save',
    String? message}) {
  final now = DateTime.now();
  var chosen = start;
  return showPingSheet<DateTime>(
    context,
    title: title,
    message: message,
    builder: (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 190,
            child: CupertinoTheme(
              data: CupertinoThemeData(
                  brightness: Theme.of(sheet).brightness,
                  textTheme: CupertinoTextThemeData(
                      dateTimePickerTextStyle: TextStyle(
                          fontSize: 19, color: AppColors.of(sheet).text))),
              child: CupertinoDatePicker(
                use24hFormat: true,
                initialDateTime: start,
                minimumDate: DateTime(
                    now.year, now.month, now.day, now.hour, now.minute),
                maximumDate: now.add(const Duration(days: 365)),
                onDateTimeChanged: (value) => chosen = value,
              ),
            ),
          ),
          const SizedBox(height: 12),
          BigButton(action, onTap: () => Navigator.pop(sheet, chosen)),
        ],
      ),
    ),
  );
}

/// The next full hour.
DateTime nextHour([int more = 1]) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, now.hour + more);
}

/// Asks what is happening, where and when.
Future<Event?> askForEvent(BuildContext context) => showPingSheet<Event>(
      context,
      title: 'Invite to an event',
      builder: (_) => const _EventForm(),
    );

class _EventForm extends StatefulWidget {
  const _EventForm();

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  final _title = EmojiTextController();
  final _place = EmojiTextController();
  DateTime _at = nextHour(3);

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    FocusScope.of(context).unfocus();
    final at = await pickTime(context, title: 'When is it?', start: _at);
    if (at != null && mounted) setState(() => _at = at);
  }

  Widget _field(AppColors colors, TextEditingController text, String hint,
          {bool first = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: text,
          autofocus: first,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 17, color: colors.text),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: colors.secondary),
            counterText: '',
            filled: true,
            fillColor: colors.field,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(colors, _title, 'What is happening?', first: true),
          _field(colors, _place, 'Where? (optional)'),
          Pressable(
            onTap: _pick,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              decoration: BoxDecoration(
                  color: colors.field, borderRadius: BorderRadius.circular(16)),
              child: Row(
                children: [
                  Icon(CupertinoIcons.calendar, size: 21, color: colors.tint),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(eventTime(_at),
                        style: TextStyle(fontSize: 17, color: colors.text)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          BigButton('Send invitation',
              onTap: _title.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      Event(
                          title: _title.text.trim(),
                          place: _place.text.trim(),
                          at: _at))),
        ],
      ),
    );
  }
}

/// The inside of a message bubble with an invitation.
class EventView extends StatelessWidget {
  const EventView({
    super.key,
    required this.event,
    required this.votes,
    required this.myId,
    required this.color,
    required this.onVote,
  });

  final Event event;
  final Map<String, int> votes;
  final String myId;

  /// Of the text, white on your own bubbles.
  final Color color;
  final ValueChanged<int?>? onVote;

  @override
  Widget build(BuildContext context) {
    final mine = votes[myId];
    final isOver =
        event.at.add(const Duration(hours: 6)).isBefore(DateTime.now());
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                padding: const EdgeInsets.symmetric(vertical: 5),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12)),
                child: Column(
                  children: [
                    Text(monthName(event.at.month).toUpperCase(),
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFC62828))),
                    Text('${event.at.day}',
                        style: const TextStyle(
                            fontSize: 20,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111318))),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(event.title,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: color)),
                    const SizedBox(height: 2),
                    Text(eventTime(event.at),
                        style: TextStyle(fontSize: 14, color: color)),
                    if (event.place.isNotEmpty)
                      EmojiText('📍 ${event.place}',
                          style: TextStyle(fontSize: 14, color: color)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isOver)
            Text('This event is over.',
                style: TextStyle(fontSize: 14, color: color))
          else
            for (final (i, answer) in Event.answers.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Pressable(
                  selected: mine == i,
                  onTap: onVote == null
                      ? null
                      : () => onVote!(mine == i ? null : i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 38),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: color.withAlpha(mine == i ? 60 : 22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                            mine == i
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.circle,
                            size: 18,
                            color: color),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(answer,
                              style: TextStyle(fontSize: 15.5, color: color)),
                        ),
                        Text('${votes.values.where((v) => v == i).length}',
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: color)),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
