import 'dart:math';

import 'match.dart';

/// Questions about Nigeria. The first answer is right; they are mixed before
/// they are shown.
const triviaBank = <(String, List<String>)>[
  ('What is the capital of Nigeria?', ['Abuja', 'Lagos', 'Kano', 'Ibadan']),
  (
    'Which city was the capital before Abuja?',
    ['Lagos', 'Calabar', 'Lokoja', 'Enugu']
  ),
  (
    'In which year did Nigeria become independent?',
    ['1960', '1963', '1957', '1970']
  ),
  (
    'In which year did Nigeria become a republic?',
    ['1963', '1960', '1966', '1979']
  ),
  ('How many states does Nigeria have?', ['36', '30', '37', '32']),
  (
    'Which two rivers meet at Lokoja?',
    ['Niger and Benue', 'Niger and Kaduna', 'Benue and Cross', 'Ogun and Osun']
  ),
  (
    'Lokoja is the capital of which state?',
    ['Kogi', 'Kwara', 'Niger', 'Benue']
  ),
  (
    'Who wrote “Things Fall Apart”?',
    ['Chinua Achebe', 'Wole Soyinka', 'Ben Okri', 'Cyprian Ekwensi']
  ),
  (
    'Who wrote “Half of a Yellow Sun”?',
    ['Chimamanda Ngozi Adichie', 'Buchi Emecheta', 'Flora Nwapa', 'Sefi Atta']
  ),
  (
    'Who was the first African to win the Nobel Prize in Literature?',
    ['Wole Soyinka', 'Chinua Achebe', 'Nadine Gordimer', 'Ben Okri']
  ),
  (
    'Who designed the Nigerian flag?',
    ['Taiwo Akinkunmi', 'Ben Enwonwu', 'Benedict Odiase', 'Herbert Macaulay']
  ),
  (
    'What are the colours of the Nigerian flag?',
    [
      'Green and white',
      'Green and yellow',
      'Green, white and red',
      'Blue and white'
    ]
  ),
  (
    'Who was Nigeria’s first and only Prime Minister?',
    [
      'Abubakar Tafawa Balewa',
      'Nnamdi Azikiwe',
      'Obafemi Awolowo',
      'Ahmadu Bello'
    ]
  ),
  (
    'Who was Nigeria’s first President?',
    ['Nnamdi Azikiwe', 'Shehu Shagari', 'Yakubu Gowon', 'Tafawa Balewa']
  ),
  ('What is the currency of Nigeria?', ['Naira', 'Cedi', 'Rand', 'Shilling']),
  ('When did the naira replace the pound?', ['1973', '1960', '1980', '1966']),
  (
    'Which state is called the “Centre of Excellence”?',
    ['Lagos', 'Ogun', 'Rivers', 'Kano']
  ),
  (
    'Jos is the capital of which state?',
    ['Plateau', 'Bauchi', 'Nasarawa', 'Kaduna']
  ),
  ('Osogbo is the capital of which state?', ['Osun', 'Oyo', 'Ondo', 'Ekiti']),
  (
    'Uyo is the capital of which state?',
    ['Akwa Ibom', 'Cross River', 'Bayelsa', 'Abia']
  ),
  (
    'Yenagoa is the capital of which state?',
    ['Bayelsa', 'Delta', 'Rivers', 'Edo']
  ),
  ('Asaba is the capital of which state?', ['Delta', 'Anambra', 'Edo', 'Imo']),
  (
    'Awka is the capital of which state?',
    ['Anambra', 'Enugu', 'Abia', 'Ebonyi']
  ),
  (
    'Where is the Zuma Rock?',
    ['Niger State', 'Plateau State', 'Ogun State', 'Kwara State']
  ),
  ('In which city is Olumo Rock?', ['Abeokuta', 'Ibadan', 'Akure', 'Ilorin']),
  (
    'In which state is Yankari Game Reserve?',
    ['Bauchi', 'Borno', 'Kaduna', 'Taraba']
  ),
  (
    'In which state is the Obudu Mountain Resort?',
    ['Cross River', 'Benue', 'Plateau', 'Enugu']
  ),
  (
    'In which state is Ikogosi Warm Springs?',
    ['Ekiti', 'Osun', 'Ondo', 'Kogi']
  ),
  (
    'Which festival is held in a sacred grove in Osun State?',
    ['Osun-Osogbo', 'Argungu', 'Eyo', 'Ofala']
  ),
  (
    'What do people catch at the Argungu festival?',
    ['Fish', 'Horses', 'Birds', 'Yams']
  ),
  (
    'In which city is the Eyo festival held?',
    ['Lagos', 'Benin City', 'Kano', 'Onitsha']
  ),
  (
    'What is the name of Nigeria’s men’s football team?',
    ['Super Eagles', 'Black Stars', 'Indomitable Lions', 'The Elephants']
  ),
  (
    'What is the name of Nigeria’s women’s football team?',
    ['Super Falcons', 'Super Eagles', 'Flying Eagles', 'D’Tigress']
  ),
  (
    'What is D’Tigress?',
    [
      'The women’s basketball team',
      'The women’s football team',
      'A Nollywood film',
      'A volleyball club'
    ]
  ),
  (
    'When did Nigeria win Olympic gold in men’s football?',
    ['1996', '1994', '2000', '2008']
  ),
  (
    'Who won gold in the long jump at the 1996 Olympics?',
    ['Chioma Ajunwa', 'Blessing Okagbare', 'Mary Onyali', 'Falilat Ogunkoya']
  ),
  (
    'Which record did Tobi Amusan break in 2022?',
    ['100 m hurdles', '100 m', '200 m', 'Long jump']
  ),
  (
    'Who is known as “Jay-Jay”?',
    ['Augustine Okocha', 'Nwankwo Kanu', 'Rashidi Yekini', 'Sunday Oliseh']
  ),
  (
    'Who scored Nigeria’s first World Cup goal?',
    ['Rashidi Yekini', 'Daniel Amokachi', 'Jay-Jay Okocha', 'Emmanuel Amunike']
  ),
  (
    'Which Nigerian was African Footballer of the Year in 2023?',
    ['Victor Osimhen', 'Ahmed Musa', 'Alex Iwobi', 'Wilfred Ndidi']
  ),
  (
    'Which musician started Afrobeat?',
    ['Fela Kuti', 'King Sunny Adé', 'Ebenezer Obey', 'Sir Shina Peters']
  ),
  (
    'What was Fela’s club in Lagos called?',
    ['The Shrine', 'The Palace', 'The Republic', 'The Temple']
  ),
  (
    'Whose album “Twice as Tall” won a Grammy?',
    ['Burna Boy', 'Wizkid', 'Davido', 'Femi Kuti']
  ),
  (
    'What is Nollywood?',
    [
      'Nigeria’s film industry',
      'A market in Kano',
      'A Lagos suburb',
      'A kind of music'
    ]
  ),
  (
    'Which 1992 film is linked to the rise of Nollywood?',
    [
      'Living in Bondage',
      'Osuofia in London',
      'The Figurine',
      'Half of a Yellow Sun'
    ]
  ),
  (
    'What is egusi made from?',
    ['Melon seeds', 'Beans', 'Cassava', 'Groundnuts']
  ),
  ('What is garri made from?', ['Cassava', 'Yam', 'Maize', 'Rice']),
  ('What is akara made from?', ['Beans', 'Yam', 'Plantain', 'Rice']),
  (
    'What is suya?',
    ['Spiced grilled meat', 'A yam dish', 'A palm drink', 'A sweet bread']
  ),
  ('What is tuwo shinkafa made from?', ['Rice', 'Yam', 'Cassava', 'Beans']),
  (
    'What is the drink zobo made from?',
    ['Hibiscus flowers', 'Tiger nuts', 'Millet', 'Palm sap']
  ),
  (
    'What is kunu aya made from?',
    ['Tiger nuts', 'Hibiscus', 'Coconut', 'Ginger']
  ),
  (
    'Which language says “E kaaro” for good morning?',
    ['Yoruba', 'Igbo', 'Hausa', 'Tiv']
  ),
  (
    'Which language says “Ina kwana” for good morning?',
    ['Hausa', 'Igbo', 'Yoruba', 'Efik']
  ),
  (
    'Which language says “Nno” for welcome?',
    ['Igbo', 'Yoruba', 'Hausa', 'Edo']
  ),
  (
    'What does “How far?” mean in Pidgin?',
    ['How are you?', 'Where are you?', 'Is it far?', 'Hurry up']
  ),
  (
    'What does “Wetin dey sup?” mean?',
    ['What’s going on?', 'What’s for supper?', 'Who is there?', 'Where to?']
  ),
  (
    'What does “I no sabi” mean?',
    ['I don’t know', 'I am hungry', 'I am tired', 'I don’t want it']
  ),
  ('What does “Abeg” mean?', ['Please', 'Never', 'Come here', 'Tomorrow']),
  (
    'Which bridge is the longest in Nigeria?',
    ['Third Mainland Bridge', 'Niger Bridge', 'Carter Bridge', 'Eko Bridge']
  ),
  (
    'Which bridge joins Asaba and Onitsha?',
    ['Niger Bridge', 'Benue Bridge', 'Eko Bridge', 'Jebba Bridge']
  ),
  (
    'Which was Nigeria’s first university?',
    [
      'University of Ibadan',
      'University of Lagos',
      'University of Nigeria, Nsukka',
      'Ahmadu Bello University'
    ]
  ),
  (
    'What does NYSC stand for?',
    [
      'National Youth Service Corps',
      'Nigerian Youth Sports Club',
      'National Young Scholars Centre',
      'New Youth Service Council'
    ]
  ),
  (
    'Which country is NOT a neighbour of Nigeria?',
    ['Ghana', 'Benin', 'Niger', 'Cameroon']
  ),
  (
    'Which leader stopped the twin killings in Calabar with others?',
    ['Mary Slessor', 'Queen Amina', 'Moremi', 'Margaret Ekpo']
  ),
  (
    'Queen Amina ruled which city state?',
    ['Zazzau (Zaria)', 'Kano', 'Katsina', 'Sokoto']
  ),
  (
    'Who led the Abeokuta women’s protest in the 1940s?',
    [
      'Funmilayo Ransome-Kuti',
      'Margaret Ekpo',
      'Hajiya Gambo Sawaba',
      'Kudirat Abiola'
    ]
  ),
  (
    'The famous bronzes come from which old kingdom?',
    ['Benin', 'Oyo', 'Nri', 'Nupe']
  ),
  (
    'What is Nigeria’s international dialling code?',
    ['+234', '+233', '+254', '+27']
  ),
  ('What is the internet ending for Nigeria?', ['.ng', '.ni', '.na', '.ne']),
];

/// Title, artist, and the title in emojis. No audio and no words from songs.
const _songs = <(String, String, String)>[
  ('Last Last', 'Burna Boy', '💔🔚🔚'),
  ('City Boys', 'Burna Boy', '🏙️👦👦'),
  ('On the Low', 'Burna Boy', '🤫⬇️'),
  ('Come Closer', 'Wizkid', '👉👈🧲'),
  ('Essence', 'Wizkid', '🌸💨✨'),
  ('Fall', 'Davido', '🍂⬇️😍'),
  ('Unavailable', 'Davido', '📵🙅'),
  ('Calm Down', 'Rema', '😌✋🧘'),
  ('Free Mind', 'Tems', '🕊️🧠'),
  ('Rush', 'Ayra Starr', '🏃💨⏱️'),
  ('Bloody Samaritan', 'Ayra Starr', '🩸🙏'),
  ('Lonely at the Top', 'Asake', '😔🔝'),
  ('Peru', 'Fireboy DML', '🇵🇪✈️'),
  ('Jealous', 'Fireboy DML', '😒💚👀'),
  ('African Queen', '2Baba', '🌍👑👸'),
  ('Oliver Twist', 'D’banj', '🥣👦🌪️'),
  ('Mad Over You', 'Runtown', '🤪➡️🫵'),
  ('Leg Over', 'Mr Eazi', '🦵🔄'),
  ('Johnny', 'Yemi Alade', '👨❓📛'),
  ('Science Student', 'Olamide', '🔬🧪🎓'),
  ('Rock', 'Olamide', '🪨🎸'),
  ('High', 'Adekunle Gold', '🆙☁️'),
  ('Chop My Money', 'P-Square', '🍴💸'),
  ('Personally', 'P-Square', '🙋‍♂️☝️'),
  ('Cough', 'Kizz Daniel', '😷🤧'),
  ('Elon Musk', 'Shallipopi', '🚀🚗🧑‍💼'),
  ('Bounce', 'Ruger', '🏀⬆️⬇️'),
  ('Sip', 'Joeboy', '🥤😮‍💨'),
  ('If', 'Davido', '❓🤷'),
  ('Baby', 'Joeboy', '👶🍼'),
];

/// Half ask for the title and half for the artist.
List<OwnQuestion> songQuestions(Random random) {
  final songs = [..._songs]..shuffle(random);
  return [
    for (final (i, (title, artist, emojis)) in songs.indexed)
      if (i.isEven)
        OwnQuestion(
            kind: PlayKind.song,
            text: 'Which song is this?\n$emojis\nby $artist',
            options: [
              title,
              // Songs by the same person come first: those are harder.
              ...([
                ...songs.where((s) => s.$2 == artist && s.$1 != title),
                ...songs.where((s) => s.$2 != artist),
              ]).map((s) => s.$1).take(3),
            ])
      else
        OwnQuestion(
            kind: PlayKind.song,
            text: 'Who sang this?\n$emojis\n“$title”',
            options: [
              artist,
              ...{
                for (final s in songs)
                  if (s.$2 != artist) s.$2,
              }.take(3),
            ]),
  ];
}

/// Words and phrases to describe, with clues for the sample people.
const charadesBank = <String, List<String>>{
  'Danfo': [
    'Yellow with black lines',
    'Conductor dey hang for door',
    'Lagos bus'
  ],
  'Agbada': ['Big man dey wear am go owambe', 'Three pieces, wide sleeve'],
  'Suya': ['Mallam dey grill am for night', 'Onion, pepper, newspaper'],
  'NEPA': ['Dem don take light!', 'Everybody shout when e come back'],
  'Generator': ['I pass my neighbour', 'E dey drink fuel and make noise'],
  'Go slow': ['Third Mainland for 6 pm', 'Motor no dey move'],
  'Owambe': ['Party every Saturday', 'Aso ebi and small chops'],
  'Aso ebi': ['Everybody wear the same cloth', 'Bride go sell am give you'],
  'Jollof rice': ['We cook am pass Ghana', 'Red, and the bottom pot sweet'],
  'Keke': ['Three legs, no be motor', 'E dey enter every corner'],
  'Okada': ['Two legs, helmet no dey', 'E fit dodge traffic'],
  'Pure water': ['Bite the corner', 'Dem dey sell am for traffic'],
  'Mama put': ['Bench, big pot, extra meat', 'Food by the road'],
  'Village people': ['Dem no want make you blow', 'Blame dem for everything'],
  'Japa': ['Visa don come out', 'Everybody dey pack bag'],
  'Sapa': ['Money don finish', 'End of the month sickness'],
  'Small chops': ['Puff puff, samosa, spring roll', 'Waiter pass me for party'],
  'Ankara': ['Colourful cloth', 'Tailor go spoil am'],
  'Shakara': ['She dey form', 'Person wey dey pose'],
  'Gbedu': ['Better music', 'DJ, turn am up'],
  'Wahala': ['Trouble', 'Plenty problem'],
  'Oga at the top': ['Boss of all the bosses', 'He dey for up'],
  'Black market': ['Dem dey sell fuel inside keg', 'Price don double'],
  'Garri': ['Soak am with cold water', 'Sugar and groundnut'],
  'Asun': ['Goat meat with plenty pepper', 'Party no complete without am'],
  'Amala': ['Brown swallow', 'Ewedu and gbegiri'],
  'Tailor': ['He promise you Friday', 'Your cloth never ready'],
  'Nollywood': ['Part one, part two', 'To God be the glory at the end'],
  'Harmattan': ['Lips dey crack', 'Dust everywhere, December'],
  'Landlord': ['Rent don due', 'He dey knock early morning'],
  'Dash me': ['Give me free', 'I no wan pay'],
  'Chop life': ['Enjoy before you old', 'Spend the money'],
};

const debateBank = <(String, String, String)>[
  ('Who cooks the best jollof?', 'Nigeria', 'Ghana'),
  ('Which one goes with egusi?', 'Pounded yam', 'Eba'),
  ('Garri: how do you drink it?', 'With sugar', 'No sugar'),
  ('Where is life better?', 'Lagos', 'Abuja'),
  ('What should come first in the pot?', 'Beans', 'Plantain'),
  ('Best way around town?', 'Keke', 'Okada'),
  ('Best party meat?', 'Asun', 'Suya'),
  ('Should you stay or japa?', 'Stay and build', 'Japa now'),
  ('Who pays on the first date?', 'Whoever asked', 'Split it'),
  ('Best noodles?', 'With soup', 'Dry'),
  ('Better for weddings?', 'Big owambe', 'Small and quiet'),
  ('Better old school?', 'P-Square', 'Styl-Plus'),
  ('Who is the GOAT?', 'Messi', 'Ronaldo'),
  ('Send a text or a voice note?', 'Text', 'Voice note'),
  ('Ice in your drink?', 'Plenty ice', 'No ice'),
];

const debateLines = [
  'Everybody knows this one. No contest.',
  'Ask your mother, she will tell you the same.',
  'I have tried both, and I will never go back.',
  'My whole street agrees with me.',
  'The other side has no case at all.',
];
