import 'dart:math';

enum GameStep { ask, truth, dare }

/// Marks a message as part of a game of Truth or dare. The question itself is
/// the text of the message.
class GameCard {
  const GameCard(this.step, {this.answers = ''});

  final GameStep step;

  /// The id of the "Truth or dare?" card that this one answers.
  final String answers;

  String get name => step == GameStep.dare ? 'Dare' : 'Truth';

  String previewOf(String text) =>
      step == GameStep.ask ? 'Truth or dare?' : '$name: $text';
}

final _random = Random();

/// A question that was not used lately in this chat.
String nextQuestion(GameStep step, Set<String> used) {
  final all = step == GameStep.dare ? _dares : _truths;
  final fresh = all.where((q) => !used.contains(q)).toList();
  final from = fresh.isEmpty ? all : fresh;
  return from[_random.nextInt(from.length)];
}

// Everything here can be answered inside a chat, is fine for any age, and
// asks for nothing risky.
const _truths = [
  'What is the last lie you told?',
  'What is the most embarrassing thing on your phone right now?',
  'Who was your first crush?',
  'What did you think of me when we first met?',
  'What is one thing you have never told me?',
  'What is the worst gift you ever got, and who gave it to you?',
  'What is something you pretend to like but don’t?',
  'When did you last cry, and why?',
  'What is your most useless talent?',
  'Which song do you secretly love but would never admit?',
  'What is the longest you have gone without a bath?',
  'What is the silliest thing you ever got in trouble for at school?',
  'If you could swap lives with one friend for a day, who would it be?',
  'What is a food everybody loves that you can’t stand?',
  'What is the most childish thing you still do?',
  'Have you ever read a message and pretended you didn’t see it? Whose?',
  'What is the worst haircut you ever had?',
  'What are you really bad at, but keep doing anyway?',
  'What is the last thing you searched for online?',
  'Who in your family do you take after the most?',
  'What is the nicest thing anybody has said to you?',
  'What is one habit of mine that annoys you?',
  'What would you do first if you won ten million tomorrow?',
  'What is your biggest fear?',
  'What is the most money you wasted on something silly?',
  'What did you want to be when you were ten?',
  'Which app do you spend too much time on?',
  'What is something you did that your parents still don’t know about?',
  'What is the funniest dream you remember?',
  'Who do you talk to the most, apart from me?',
  'What is one thing you would change about yourself?',
  'What is the worst meal you ever cooked?',
  'Have you ever blamed someone else for something you did?',
  'What is your proudest moment so far?',
  'What makes you jealous?',
  'If you had to delete all your apps but three, which would stay?',
  'What is the kindest thing you did this year?',
  'What is a rule you always break?',
  'What is the first thing you notice about people?',
  'What is something you wish more people knew about you?',
];

const _dares = [
  'Send a voice note singing the chorus of the last song you played.',
  'Send the 5th photo in your gallery. No skipping.',
  'Send a selfie of your best villain face.',
  'Type your next three messages with your eyes closed.',
  'Send a voice note of your best news reader voice.',
  'Make me your story for the day and say something nice.',
  'Talk only in emojis for the next five minutes.',
  'Send a voice note of you laughing like a cartoon villain.',
  'Change your bio to “I lost at truth or dare” until tomorrow.',
  'Send a photo of what is in your fridge right now.',
  'Do your best animal sound in a voice note. I have to guess it.',
  'Send a selfie without fixing your hair first.',
  'Write a four line poem about me. You have two minutes.',
  'Send a voice note telling a joke. No laughing.',
  'Send a photo of your shoes, all of them.',
  'Tell me three nice things about myself, right now.',
  'Send a voice note speaking only in rhymes for 20 seconds.',
  'Post a story with only the word “Banana”. No explaining for an hour.',
  'Send a photo of the view from where you are sitting.',
  'Do ten jumping jacks, then send a voice note straight away.',
  'Send your most used emoji, and explain why.',
  'Send a voice note of your best impression of someone we both know.',
  'Draw me in one minute and send a photo of it.',
  'Send the oldest photo you can find on your phone.',
  'Say the alphabet backwards in a voice note.',
  'Send a selfie copying the face of the last sticker you used.',
  'Call me and sing happy birthday, even if it isn’t.',
  'Text a family member “I love you” and tell me what they say.',
  'Send a photo of the messiest corner of your room.',
  'Send a voice note selling me the nearest object to you.',
  'Balance something on your head and send a photo.',
  'Describe your day so far like a football commentator, in a voice note.',
  'Send a photo of your lunch or dinner, no matter what it is.',
  'Use my name in every message for the next ten minutes.',
  'Send a voice note whispering your favourite tongue twister.',
];
