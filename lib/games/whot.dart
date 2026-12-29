import 'dart:math';

import 'match.dart';

/// Naija Whot. A card is a letter for its shape and a number, such as "c14".
///
/// 1 hold on, 2 pick two, 5 pick three, 8 suspension, 14 general market, and
/// 20 is Whot itself, which asks for a shape.
abstract final class Whot {
  static const shapes = {
    'c': 'Circle',
    't': 'Triangle',
    'x': 'Cross',
    's': 'Square',
    'r': 'Star',
  };

  static const _numbers = {
    'c': [1, 2, 3, 4, 5, 7, 8, 10, 11, 12, 13, 14],
    't': [1, 2, 3, 4, 5, 7, 8, 10, 11, 12, 13, 14],
    'x': [1, 2, 3, 5, 7, 10, 11, 13, 14],
    's': [1, 2, 3, 5, 7, 10, 11, 13, 14],
    'r': [1, 2, 3, 4, 5, 7, 8],
  };
  static const _special = {1, 2, 5, 8, 14, 20};

  static List<String> deck() => [
        for (final entry in _numbers.entries)
          for (final n in entry.value) '${entry.key}$n',
        for (var i = 0; i < 5; i++) 'w20',
      ];

  static String shapeOf(String card) => card[0];
  static int numberOf(String card) => int.parse(card.substring(1));

  /// What a card is called, for screen readers and the news line.
  static String nameOf(String card) =>
      card == 'w20' ? 'Whot 20' : '${shapes[shapeOf(card)]} ${numberOf(card)}';

  static List<String> hand(Match m, String userId) =>
      ((m.state['hands'] as Map?)?[userId] as List? ?? const []).cast<String>();

  static List<String> _deckOf(Match m) =>
      (m.state['deck'] as List? ?? const []).cast<String>();

  static int cardsLeft(Match m) => _deckOf(m).length;
  static String top(Match m) => m.state['top'] as String? ?? '';

  /// The shape somebody asked for with a Whot, or nothing.
  static String asked(Match m) => m.state['asked'] as String? ?? '';

  /// Cards the player whose turn it is has to pick.
  static int owed(Match m) => m.state['owed'] as int? ?? 0;

  /// What happened last: who, and what they did.
  static (String, String) news(Match m) => (
        m.state['newsBy'] as String? ?? '',
        m.state['news'] as String? ?? '',
      );

  static Match begin(Match m, Random random) {
    final deck = Whot.deck()..shuffle(random);
    final each = m.players.length == 2 ? 6 : 5;
    final hands = {
      for (final id in m.players)
        id: [for (var i = 0; i < each; i++) deck.removeLast()],
    };
    final first = deck.lastWhere((c) => !_special.contains(numberOf(c)));
    deck.remove(first);
    return m.copyWith(
      turn: m.players.length > 1 ? m.players[1] : m.players.first,
      state: {
        'hands': hands,
        'deck': deck,
        'top': first,
        'asked': '',
        'owed': 0,
        'newsBy': '',
        'news': 'The first card is ${nameOf(first)}.',
      },
    );
  }

  static bool canPlay(Match m, String card) {
    final on = top(m);
    if (owed(m) > 0) return numberOf(card) == numberOf(on);
    if (card == 'w20') return true;
    if (asked(m).isNotEmpty) return shapeOf(card) == asked(m);
    return shapeOf(card) == shapeOf(on) || numberOf(card) == numberOf(on);
  }

  static Match play(Match m, String userId, String card, {String ask = ''}) {
    m.needTurn(userId);
    final mine = hand(m, userId);
    if (!mine.contains(card))
      throw const NotAllowed('You don’t have that card.');
    if (!canPlay(m, card)) {
      throw NotAllowed(owed(m) > 0
          ? 'Play a ${numberOf(top(m))} too, or pick ${owed(m)}.'
          : 'That card doesn’t match.');
    }
    if (card == 'w20' && !shapes.containsKey(ask)) {
      throw const NotAllowed('Choose a shape first.');
    }
    final left = [...mine]..remove(card);
    final number = numberOf(card);
    var hands = {...m.state['hands'] as Map<String, dynamic>, userId: left};
    var deck = [..._deckOf(m)];
    var owes = 0;
    var steps = 1;
    var news = 'played ${nameOf(card)}';
    switch (number) {
      case 1:
        steps = 0;
        news = 'said hold on';
      case 2:
        owes = owed(m) + 2;
        news = 'said pick $owes';
      case 5:
        owes = owed(m) + 3;
        news = 'said pick $owes';
      case 8:
        steps = 2;
        news = 'suspended the next player';
      case 14:
        steps = 0;
        news = 'sent everyone to market';
      case 20:
        news = 'asked for ${shapes[ask]!.toLowerCase()}';
    }
    if (left.isNotEmpty && number == 14) {
      for (var i = 1; i < m.players.length && deck.isNotEmpty; i++) {
        final id = m.after(userId, i);
        hands[id] = [...(hands[id] as List).cast<String>(), deck.removeLast()];
      }
    }
    final next = m.copyWith(
      turn: m.after(userId, steps),
      state: {
        ...m.state,
        'hands': hands,
        'deck': deck,
        'top': card,
        'asked': number == 20 ? ask : '',
        'owed': owes,
        'newsBy': userId,
        'news': news,
      },
    );
    if (left.isEmpty) return next.finish([userId]);
    return deck.isEmpty ? _count(next) : next;
  }

  /// Goes to market: one card, or all the cards you owe.
  static Match pick(Match m, String userId) {
    m.needTurn(userId);
    final deck = [..._deckOf(m)];
    final count = max(1, owed(m));
    final picked = <String>[
      for (var i = 0; i < count && deck.isNotEmpty; i++) deck.removeLast(),
    ];
    final next = m.copyWith(
      turn: m.after(userId),
      state: {
        ...m.state,
        'hands': {
          ...m.state['hands'] as Map<String, dynamic>,
          userId: [...hand(m, userId), ...picked],
        },
        'deck': deck,
        'owed': 0,
        'newsBy': userId,
        'news': picked.length == 1
            ? 'went to market'
            : 'picked ${picked.length} cards',
      },
    );
    return deck.isEmpty ? _count(next) : next;
  }

  /// Stars count double.
  static int worth(List<String> cards) => cards.fold(
      0, (sum, c) => sum + numberOf(c) * (shapeOf(c) == 'r' ? 2 : 1));

  /// The market is finished, so everyone counts. The lowest wins.
  static Match _count(Match m) {
    final sums = {for (final id in m.players) id: worth(hand(m, id))};
    final low = sums.values.reduce(min);
    return m.copyWith(state: {
      ...m.state,
      'newsBy': '',
      'news': 'The market is finished. The lowest count wins.',
    }).finish([
      for (final e in sums.entries)
        if (e.value == low) e.key,
    ]);
  }

  /// Their cards go back under the market.
  static Match left(Match m, String userId) {
    final hands = {...m.state['hands'] as Map<String, dynamic>};
    final cards = (hands.remove(userId) as List? ?? const []).cast<String>();
    return m.copyWith(state: {
      ...m.state,
      'hands': hands,
      'deck': [...cards, ..._deckOf(m)],
    });
  }

  /// What a sample person does.
  static Match bot(Match m, String userId, Random random) {
    final cards = hand(m, userId).where((c) => canPlay(m, c)).toList()
      ..shuffle(random);
    if (cards.isEmpty) return pick(m, userId);
    // Keeps a Whot for later.
    final card = cards.firstWhere((c) => c != 'w20', orElse: () => cards.first);
    final rest = hand(m, userId).where((c) => c != 'w20').toList();
    return play(m, userId, card, ask: rest.isEmpty ? 'c' : shapeOf(rest.first));
  }
}
