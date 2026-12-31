/// What the admin page shows.
class AdminView {
  const AdminView({
    required this.people,
    required this.online,
    required this.today,
    required this.fresh,
    required this.feedback,
    required this.verified,
    required this.reports,
    this.who,
  });

  AdminView.from(Map<String, dynamic> d, [this.who])
      : people = _number(d['people']),
        online = _number(d['online']),
        today = _number(d['today']),
        fresh = _number(d['fresh']),
        feedback = _number(d['feedback']),
        verified = [for (final id in d['verified'] as List? ?? []) '$id'],
        reports = [
          for (final r in d['reports'] as List? ?? [])
            Report.from((r as Map).cast<String, dynamic>()),
        ];

  static int _number(Object? value) => (value as num?)?.toInt() ?? 0;

  final int people;
  final int online;

  /// Used Ping in the last 24 hours.
  final int today;

  /// New accounts of the last 7 days.
  final int fresh;

  /// Feedback that is not done.
  final int feedback;
  final List<String> verified;

  /// The newest first.
  final List<Report> reports;

  /// Null if the database can't tell yet.
  final AdminPeople? who;

  int get openReports => reports.where((r) => !r.isDone).length;
}

/// Who is behind the numbers, each list with the newest first.
class AdminPeople {
  const AdminPeople(
      {required this.online,
      required this.active,
      required this.joined,
      this.activity = const {}});

  AdminPeople.from(Map<String, dynamic> d)
      : online = _list(d['online']),
        active = _list(d['active']),
        joined = _list(d['joined']),
        activity = {
          for (final e in (d['activity'] as Map? ?? {}).entries)
            '${e.key}': (e.value as num?)?.toInt() ?? 0,
        };

  static List<AdminPerson> list(Object? value) => _list(value);

  static List<AdminPerson> _list(Object? value) => [
        for (final p in value as List? ?? [])
          (
            id: '${(p as Map)['id']}',
            name: '${p['name'] ?? ''}',
            username: '${p['username'] ?? ''}',
            at: p['at'] == null
                ? null
                : DateTime.fromMicrosecondsSinceEpoch((p['at'] as num).toInt()),
          ),
      ];

  final List<AdminPerson> online;
  final List<AdminPerson> active;
  final List<AdminPerson> joined;

  /// How much happened in the last 24 hours: 'messages', 'chats', 'calls' and
  /// 'games'.
  final Map<String, int> activity;
}

/// [at] is when they were last here, or when they joined. Null if they hide it
/// or were never here.
typedef AdminPerson = ({String id, String name, String username, DateTime? at});

class Report {
  const Report({
    required this.id,
    required this.from,
    required this.about,
    required this.reason,
    required this.text,
    required this.at,
    this.isDone = false,
  });

  Report.from(Map<String, dynamic> d)
      : id = '${d['id']}',
        from = '${d['from'] ?? ''}',
        about = '${d['about'] ?? ''}',
        reason = '${d['reason'] ?? ''}',
        text = '${d['text'] ?? ''}',
        at = DateTime.fromMicrosecondsSinceEpoch(
            (d['at'] as num?)?.toInt() ?? 0),
        isDone = d['done'] == true;

  final String id;

  /// Who sent it, and who it is about.
  final String from;
  final String about;
  final String reason;

  /// The message, if it was about one.
  final String text;
  final DateTime at;
  final bool isDone;
}
