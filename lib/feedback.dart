import 'dart:typed_data';

/// What somebody wants to tell the maker of Ping.
enum FeedbackKind {
  problem('Problem', 'What went wrong, and what were you doing?'),
  idea('Idea', 'What would make Ping better?'),
  other('Other', 'What would you like to say?');

  const FeedbackKind(this.label, this.hint);

  final String label;
  final String hint;

  static FeedbackKind of(Object? name) =>
      values.where((k) => k.name == name).firstOrNull ?? other;
}

/// Feedback as the maker of Ping sees it.
class FeedbackNote {
  const FeedbackNote({
    required this.id,
    required this.from,
    required this.name,
    required this.kind,
    required this.text,
    required this.device,
    required this.hasPhoto,
    required this.isDone,
    required this.at,
  });

  final String id;
  final String from;
  final String name;
  final FeedbackKind kind;
  final String text;

  /// Where in Ping and on what kind of device it was written.
  final String device;
  final bool hasPhoto;
  final bool isDone;
  final DateTime at;
}

/// Feedback that is about to be sent.
class NewFeedback {
  const NewFeedback({
    required this.kind,
    required this.text,
    required this.device,
    this.photo,
  });

  static const maxText = 2000;

  final FeedbackKind kind;
  final String text;
  final String device;
  final Uint8List? photo;
}
