import 'dart:math';

import 'match.dart';

/// Ludo with one die. Each piece counts its own steps: -1 at base, 0 where it
/// comes out, 51 to 55 on its own colour, and 56 when it is home.
abstract final class Ludo {
  static const home = 56;
  static const _lastShared = 50;
  static const _pieces = 4;

  /// Nobody is sent back from these squares of the shared path.
  static const safe = {0, 8, 13, 21, 26, 34, 39, 47};

  static const colors = ['Green', 'Yellow', 'Blue', 'Red'];

  static int seat(Match m, String userId) =>
      (m.state['seats'] as Map?)?[userId] as int? ?? 0;

  static List<int> pieces(Match m, String userId) =>
      ((m.state['pieces'] as Map?)?[userId] as List? ?? const []).cast<int>();

  /// What was rolled and not yet used, or 0.
  static int dice(Match m) => m.state['dice'] as int? ?? 0;

  /// The last roll, which stays on the table.
  static int shown(Match m) => m.state['shown'] as int? ?? 0;

  static (String, String) news(Match m) => (
        m.state['newsBy'] as String? ?? '',
        m.state['news'] as String? ?? '',
      );

  /// The square on the shared path, from 0 to 51, or null.
  static int? square(int seat, int steps) =>
      steps < 0 || steps > _lastShared ? null : (seat * 13 + steps) % 52;

  static Match begin(Match m) {
    // Two players sit opposite each other.
    final seats = m.players.length == 2 ? const [0, 2] : const [0, 1, 2, 3];
    return m.copyWith(
      turn: m.players.first,
      state: {
        'seats': {for (final (i, id) in m.players.indexed) id: seats[i]},
        'pieces': {
          for (final id in m.players) id: List.filled(_pieces, -1),
        },
        'dice': 0,
        'shown': 0,
        'sixes': 0,
        'newsBy': '',
        'news': 'Roll a 6 to bring a piece out.',
      },
    );
  }

  static bool canMove(Match m, String userId, int piece) {
    final roll = dice(m);
    if (roll == 0) return false;
    final at = pieces(m, userId)[piece];
    return at < 0 ? roll == 6 : at + roll <= home;
  }

  static bool _isStuck(Match m, String userId) =>
      ![for (var i = 0; i < _pieces; i++) canMove(m, userId, i)].contains(true);

  static Match roll(Match m, String userId, Random random) {
    m.needTurn(userId);
    if (dice(m) != 0) throw const NotAllowed('Move a piece first.');
    final value = random.nextInt(6) + 1;
    final sixes = value == 6 ? (m.state['sixes'] as int? ?? 0) + 1 : 0;
    final rolled = m.copyWith(state: {
      ...m.state,
      'dice': value,
      'shown': value,
      'sixes': sixes,
      'newsBy': userId,
      'news': 'rolled $value',
    });
    if (sixes == 3)
      return _pass(rolled, userId, 'rolled three sixes, too many');
    return _isStuck(rolled, userId)
        ? _pass(rolled, userId, 'rolled $value and can’t move')
        : rolled;
  }

  static Match miss(Match m) => _pass(m, m.turn, 'missed a turn');

  static Match _pass(Match m, String userId, String news) => m.copyWith(
        turn: m.after(userId),
        state: {
          ...m.state,
          'dice': 0,
          'sixes': 0,
          'newsBy': userId,
          'news': news,
        },
      );

  static Match move(Match m, String userId, int piece) {
    m.needTurn(userId);
    if (!canMove(m, userId, piece)) {
      throw const NotAllowed('That piece can’t move.');
    }
    final value = dice(m);
    final mine = pieces(m, userId);
    final to = mine[piece] < 0 ? 0 : mine[piece] + value;
    final all = {
      ...m.state['pieces'] as Map<String, dynamic>,
      userId: [...mine]..[piece] = to,
    };
    var news = to == home
        ? 'brought a piece home'
        : mine[piece] < 0
            ? 'brought a piece out'
            : 'moved $value';
    var again = value == 6 || to == home;
    final at = square(seat(m, userId), to);
    if (at != null && !safe.contains(at)) {
      for (final other in m.players.where((id) => id != userId)) {
        final theirs = pieces(m, other);
        if (theirs.any((p) => square(seat(m, other), p) == at)) {
          all[other] = [
            for (final p in theirs) square(seat(m, other), p) == at ? -1 : p,
          ];
          news = 'sent a piece back to base';
          again = true;
        }
      }
    }
    final next = m.copyWith(
      turn: again ? userId : m.after(userId),
      state: {
        ...m.state,
        'pieces': all,
        'dice': 0,
        if (!again) 'sixes': 0,
        'newsBy': userId,
        'news': news,
      },
    );
    return pieces(next, userId).every((p) => p == home)
        ? next.finish([userId])
        : next;
  }

  static Match left(Match m, String userId, {required bool wasTurn}) =>
      m.copyWith(state: {
        ...m.state,
        'pieces': {...m.state['pieces'] as Map<String, dynamic>}
          ..remove(userId),
        if (wasTurn) 'dice': 0,
        if (wasTurn) 'sixes': 0,
      });

  /// What a sample person does: rolls, then moves the piece that is furthest.
  static Match bot(Match m, String userId, Random random) {
    if (dice(m) == 0) return roll(m, userId, random);
    final can = [
      for (var i = 0; i < _pieces; i++)
        if (canMove(m, userId, i)) i,
    ]..sort((a, b) => pieces(m, userId)[b].compareTo(pieces(m, userId)[a]));
    final out = can.where((i) => pieces(m, userId)[i] < 0).firstOrNull;
    return move(m, userId, out ?? can.first);
  }
}
