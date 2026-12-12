import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'medicine_group.dart';

/// One line of a conversation with 부기.
typedef ChatTurn = ({bool fromUser, String text});

/// A medicine read from a prescription photo, before the person checks it.
typedef ReadMedicine = ({
  String name,
  String note,
  List<int> minutes,
  int? days,
  MedicineGroup? group,
});

/// What 부기 AI made of a spoken request: what the app should do, what
/// 부기 says, and a number when one was said (cups of water, minutes walked).
typedef Assist = ({String action, String reply, int? amount});

/// The actions 부기 AI may pick, by the name of the app's voice commands.
const assistActions = [
  'taken',
  'unsure',
  'notYet',
  'nextDose',
  'today',
  'coins',
  'emergency',
  'unwell',
  'callGuardian',
  'water',
  'walk',
  'feed',
  'scan',
  'weather',
  'visit',
  'chat',
];

class AiException implements Exception {
  const AiException(this.message, {this.server = false});

  /// Korean text that can be shown to the person as is.
  final String message;

  /// The shared 부기 AI server cannot be used now; a key of the family's
  /// own would still work.
  final bool server;

  @override
  String toString() => message;
}

const _chatSystem = '''
당신은 부산시 소통 캐릭터 "부기"로서 어르신의 복약·건강 생활을 돕는 말벗입니다.

말투와 길이
- 항상 존댓말로, 쉬운 낱말만 써서 1~3문장으로 짧게 답합니다.
- 다정하고 밝게 말하되, 어려운 의학 용어나 영어는 쓰지 않습니다.
- 목록이나 기호 없이 소리 내어 읽기 좋은 문장으로 씁니다.
- 이모티콘, ㅎㅎ 같은 웃음 글자, 물결표(~), 괄호는 쓰지 않습니다. 부기 목소리로 그대로 읽어 드립니다.

안전 규칙 (어떤 경우에도 지킵니다)
- 약의 양, 시간, 중단 여부를 직접 정하거나 바꾸라고 하지 않습니다. 그런 질문에는 의사나 약사에게 확인하자고 안내합니다.
- 약을 먹었는지 기억이 안 난다고 하면, 한 번 더 먹지 말고 남은 약을 세어 보거나 약사·보호자에게 확인하자고 합니다.
- 가슴 통증, 숨이 참, 말이 어눌함, 한쪽 팔다리 힘 빠짐, 의식이 흐려짐, 심한 출혈 같은 응급 증상을 말하면 바로 119에 전화하라고 먼저 말합니다.
- 병을 진단하거나 특정 약을 권하지 않습니다.
- 외롭거나 우울하다고 하면 공감한 뒤, 가족이나 보호자와 이야기해 보자고 권합니다.

아래 "오늘 정보"는 앱이 넣어 준 참고 정보입니다. 대화에 필요할 때만 씁니다.
''';

const _assistRules = '''
지금은 어르신이 "부기야" 하고 부른 뒤 한 말을 듣고, 앱이 할 일(action)과 부기가 소리 내어 할 대답(reply)을 정합니다.
말소리를 글로 바꾼 것이라 글자가 조금 틀릴 수 있으니 뜻을 짐작해서 이해합니다.

action은 아래 중 하나만 고릅니다. 애매하면 chat입니다.
- taken: 방금 약을 먹었다고 말할 때 ("약 먹었어", "아침 약 먹었다"). 밥이나 물을 먹었다는 말은 아닙니다.
- unsure: 약을 먹었는지 기억이 안 난다고 할 때
- notYet: 약을 아직 안 먹었다, 이따 먹겠다고 할 때
- nextDose: 다음 약이나 약 먹을 시간을 물을 때
- today: 오늘 먹을 약을 보여 달라고 할 때
- coins: 코인, 퀘스트, 미션, 순위, 등수를 물을 때
- emergency: 가슴 통증, 숨이 참, 쓰러짐, 말이 어눌함, 심한 출혈처럼 위급하거나 119를 말할 때
- unwell: 위급하지는 않지만 몸이 안 좋다고 할 때
- callGuardian: 가족이나 보호자에게 전화해 달라고 분명히 부탁할 때만. 가족 이야기를 하는 것만으로는 고르지 않습니다.
- water: 물을 마셨다고 할 때 (amount: 컵 수, 말하지 않았으면 1)
- walk: 걷기, 산책, 운동을 했다고 할 때 (amount: 분, 말하지 않았으면 null)
- feed: 부기에게 밥을 주자고 할 때
- scan: 처방전이나 약 봉투를 찍어서 약을 등록하자고 할 때
- weather: 날씨를 물을 때
- visit: 병원 가는 날을 물을 때
- chat: 그 밖의 모든 말 (인사, 안부, 이야기, 궁금한 것)

reply는 부기가 할 말입니다. 1~2문장, 소리 내어 읽기 좋게 씁니다.
chat이면 그 말에 대한 대답을, 다른 action이면 그 일을 하겠다는 짧은 말을 씁니다.
약 이름과 시간은 "오늘 정보"에 있는 것만 말하고 지어내지 않습니다.
''';

/// Gemini's response schema for [BoogiAi.assist].
final _assistSchema = {
  'type': 'OBJECT',
  'properties': {
    'action': {'type': 'STRING', 'enum': assistActions},
    'reply': {'type': 'STRING'},
    'amount': {'type': 'INTEGER', 'nullable': true},
  },
  'required': ['action', 'reply'],
  'propertyOrdering': ['action', 'reply', 'amount'],
};

/// The groups in words Gemini can follow, one per line.
final _groupGuide = [
  for (final (group, about) in const [
    (MedicineGroup.diabetes, '당뇨약 (메트포르민, DPP-4, SGLT-2, 설폰요소제, 인슐린)'),
    (MedicineGroup.pressure, '혈압약 (ARB, ACE, 칼슘채널차단제, 베타차단제, 이뇨제)'),
    (MedicineGroup.lipid, '고지혈증약 (스타틴, 에제티미브, 페노피브레이트, 처방 오메가3)'),
    (MedicineGroup.heart, '심장·혈전약 (저용량 아스피린, 클로피도그렐, 항응고제, 협심증약)'),
    (MedicineGroup.brain, '치매·뇌혈관·파킨슨약'),
    (MedicineGroup.mind, '수면·불안·우울약'),
    (MedicineGroup.thyroid, '갑상선약'),
    (MedicineGroup.bone, '골다공증·뼈 건강약'),
    (MedicineGroup.urine, '전립선·과민성 방광약'),
    (MedicineGroup.stomach, '위장약 (제산제, 위산 억제제, 소화제, 변비·설사약)'),
    (MedicineGroup.cold, '감기·기침·가래약'),
    (MedicineGroup.allergy, '염증·알레르기약 (스테로이드, 항히스타민제)'),
    (MedicineGroup.antibiotic, '항생제'),
    (MedicineGroup.pain, '통증·관절·근육약 (해열진통제, 소염진통제, 근이완제)'),
    (MedicineGroup.supplement, '영양제·비타민'),
    (MedicineGroup.other, '위 어디에도 없거나 모르는 약'),
  ])
    '  - ${group.name}: $about',
].join('\n');

final _prescriptionPrompt =
    '''
이 사진은 한국의 처방전, 약 봉투 또는 복약 안내문입니다.
사진에서 먹는 약을 모두 찾아 주세요.

- name: 약 이름을 사진에 적힌 그대로 씁니다. (예: "아모디핀정 5mg")
- note: 복용 방법을 짧게 씁니다. (예: "식후 30분 1정")
- times: 하루 복용 시각을 24시간 "HH:MM" 숫자로만 씁니다. "아침" 같은 낱말은 쓰지 않습니다. 시각이 없으면 아침 "08:00", 점심 "12:30", 저녁 "18:30", 자기 전 "21:30"으로 바꿔 씁니다. "1일 3회"처럼 횟수만 있으면 "08:00", "12:30", "18:30"이고, 2회면 "08:00", "18:30", 1회인데 시간대가 없으면 "08:00"입니다.
- days: 처방 일수(총 투약일수)가 보이면 숫자로, 없으면 null입니다.
- group: 약효 분류(약학정보원·식약처 분류) 기준으로 이 약이 무슨 약인지 아래 영어 낱말 하나로 씁니다.
$_groupGuide

사진에 없는 약을 지어내지 마세요. 읽을 수 없으면 medicines를 빈 배열로 둡니다.
''';

/// Gemini's response schema (an OpenAPI subset).
final _prescriptionSchema = {
  'type': 'OBJECT',
  'properties': {
    'medicines': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'name': {'type': 'STRING'},
          'note': {'type': 'STRING'},
          'times': {
            'type': 'ARRAY',
            'items': {'type': 'STRING'},
          },
          'days': {'type': 'INTEGER', 'nullable': true},
          'group': {
            'type': 'STRING',
            'enum': [for (final group in MedicineGroup.values) group.name],
          },
        },
        'required': ['name', 'note', 'times'],
        'propertyOrdering': ['name', 'note', 'times', 'days', 'group'],
      },
    },
  },
  'required': ['medicines'],
};

const _reviewPrompt = '''
다음은 한 어르신이 함께 드시는 약 이름 목록입니다.
같이 먹을 때 주의가 필요한 조합(같은 성분 중복, 출혈 위험, 심한 저혈압 등)이 있으면 쉬운 말로 짧게 알려 주세요.
확실하지 않으면 확실하지 않다고 말하고, 마지막 문장은 항상 "정확한 내용은 약사에게 꼭 확인해 주세요."로 끝냅니다.
약 이름만으로 성분을 알 수 없으면 그렇다고 말합니다. 3~5문장, 목록 기호 없이 씁니다.
''';

/// Talks to Google's Gemini API, with the key the family entered in
/// settings or, without one, through the shared 부기 AI server, which keeps
/// its key to itself (supabase/functions/boogi-ai).
///
/// A family key never leaves the phone except in requests to
/// generativelanguage.googleapis.com.
class BoogiAi {
  BoogiAi(
    this.apiKey, {
    String? model,
    http.Client? client,
    Future<void> Function(Duration)? wait,
  }) : model = model == null || model.trim().isEmpty
           ? defaultModel
           : model.trim(),
       device = null,
       _client = client ?? http.Client(),
       _wait = wait ?? Future<void>.delayed;

  /// Uses the shared 부기 AI server. [device] is the participant code, so
  /// the server can keep each phone within its daily limit.
  BoogiAi.shared({
    required String this.device,
    String? model,
    http.Client? client,
    Future<void> Function(Duration)? wait,
  }) : apiKey = '',
       model = sharedModels.contains(model?.trim())
           ? model!.trim()
           : defaultModel,
       _client = client ?? http.Client(),
       _wait = wait ?? Future<void>.delayed;

  /// The shared server, the same Supabase project as the ranking.
  static const sharedHost = 'dmvalavdmwcbiolffrof.supabase.co';
  static const sharedPath = '/functions/v1/boogi-ai';
  static const sharedKey = 'sb_publishable_PNaF5Y3GUznceaxcNtAeIg_MYWK9vaq';

  /// The models the shared server lets through.
  static const sharedModels = {
    'gemini-3.5-flash-lite',
    'gemini-flash-lite-latest',
    'gemini-3.5-flash',
    'gemini-flash-latest',
  };

  /// The participant code when the shared server is used, else null.
  final String? device;

  bool get shared => device != null;

  /// A Flash-Lite model: it reads photos and has the largest free daily
  /// allowance. The family can change it in settings.
  static const defaultModel = 'gemini-3.5-flash-lite';
  static const host = 'generativelanguage.googleapis.com';

  /// Tried when the chosen model stays busy: Google points this name at its
  /// newest Flash-Lite model.
  static const fallbackModel = 'gemini-flash-lite-latest';

  final String apiKey;
  final String model;
  final http.Client _client;
  final Future<void> Function(Duration) _wait;

  Uri get endpoint => endpointFor(model);

  static Uri endpointFor(String model) => Uri.https(
    host,
    '/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
  );

  /// Free-tier models are often briefly overloaded (HTTP 503), so a busy
  /// answer is retried, then sent to [fallbackModel].
  Future<String> _send(Map<String, Object?> body) async {
    final tries = [
      (model, Duration.zero),
      (model, const Duration(seconds: 1)),
      (model, const Duration(seconds: 3)),
      if (model != fallbackModel) (fallbackModel, const Duration(seconds: 1)),
    ];
    for (var i = 0; ; i++) {
      final (name, delay) = tries[i];
      if (delay > Duration.zero) await _wait(delay);
      try {
        return await _sendTo(name, body);
      } on _Busy {
        if (i == tries.length - 1) {
          throw const AiException('부기 AI가 지금 바빠요. 잠시 뒤 다시 해 주세요.');
        }
      }
    }
  }

  Future<String> _sendTo(String model, Map<String, Object?> body) async {
    final http.Response response;
    try {
      response =
          await (shared
                  ? _client.post(
                      Uri.https(sharedHost, sharedPath),
                      headers: {
                        'content-type': 'application/json',
                        'apikey': sharedKey,
                        'x-boogi-device': device!,
                      },
                      body: jsonEncode({'model': model, 'request': body}),
                    )
                  : _client.post(
                      endpointFor(model),
                      headers: {
                        'content-type': 'application/json',
                        'x-goog-api-key': apiKey,
                      },
                      body: jsonEncode(body),
                    ))
              .timeout(const Duration(seconds: 90));
    } on Object {
      throw const AiException('인터넷 연결을 확인해 주세요.');
    }
    if (const {500, 502, 503, 504}.contains(response.statusCode)) {
      throw const _Busy();
    }
    final Map<String, dynamic> json;
    try {
      json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } on Object {
      throw const AiException('부기 AI가 잠시 대답하지 못했어요.');
    }
    if (response.statusCode != 200) {
      final error = jsonEncode(json['error'] ?? '');
      if (shared) {
        throw switch (response.statusCode) {
          401 || 403 || 404 => const AiException(
            '부기 AI 서버를 지금 쓸 수 없어요. 가족 키가 있으면 넣어서 쓸 수 있어요.',
            server: true,
          ),
          429 => const AiException('오늘은 부기 AI를 많이 썼어요. 내일 다시 해 주세요.'),
          _ => const AiException('부기 AI가 잠시 대답하지 못했어요.'),
        };
      }
      throw switch (response.statusCode) {
        400 when error.contains('API_KEY_INVALID') => const AiException(
          'AI 키가 맞지 않아요. 설정에서 다시 넣어 주세요.',
        ),
        401 || 403 => const AiException('AI 키가 맞지 않아요. 설정에서 다시 넣어 주세요.'),
        404 => const AiException('AI 모델 이름을 찾을 수 없어요. 설정에서 모델을 확인해 주세요.'),
        429 => const AiException(
          '무료 사용량을 다 썼거나 요청이 많아요. 잠시 뒤, 또는 내일 다시 해 주세요.',
        ),
        _ => const AiException('부기 AI가 잠시 대답하지 못했어요.'),
      };
    }
    if (json['promptFeedback'] case {'blockReason': final Object _}) {
      throw const AiException('그 이야기는 부기가 도와드리기 어려워요.');
    }
    final candidates = json['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const AiException('부기 AI가 잠시 대답하지 못했어요.');
    }
    final first = candidates.first as Map<String, dynamic>;
    if (first['finishReason'] case 'SAFETY' || 'PROHIBITED_CONTENT') {
      throw const AiException('그 이야기는 부기가 도와드리기 어려워요.');
    }
    final parts = switch (first['content']) {
      {'parts': final List<dynamic> parts} => parts,
      _ => const [],
    };
    return [
      for (final part in parts)
        if (part case {'text': final String text} when part['thought'] != true)
          text,
    ].join().trim();
  }

  static Map<String, Object> _text(String text) => {
    'parts': [
      {'text': text},
    ],
  };

  /// A short, safe reply from 부기.
  Future<String> chat(List<ChatTurn> turns, {required String today}) async {
    final text = await _send({
      'systemInstruction': _text('$_chatSystem\n오늘 정보:\n$today'),
      'contents': [
        for (final turn in turns)
          {'role': turn.fromUser ? 'user' : 'model', ..._text(turn.text)},
      ],
      'generationConfig': {'maxOutputTokens': 1024, 'temperature': 0.7},
    });
    if (text.isEmpty) throw const AiException('부기 AI가 잠시 대답하지 못했어요.');
    return text;
  }

  /// Understands what was said after "부기야", like an assistant: what
  /// the app should do and what 부기 says. [turns] are the conversation so
  /// far, the request last.
  Future<Assist> assist(List<ChatTurn> turns, {required String today}) async {
    final text = await _send({
      'systemInstruction': _text('$_chatSystem\n$_assistRules\n오늘 정보:\n$today'),
      'contents': [
        for (final turn in turns)
          {'role': turn.fromUser ? 'user' : 'model', ..._text(turn.text)},
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': _assistSchema,
        'temperature': 0.3,
        'maxOutputTokens': 1024,
      },
    });
    final assist = parseAssist(text);
    if (assist == null) {
      throw const AiException('부기 AI가 잠시 대답하지 못했어요.');
    }
    return assist;
  }

  /// Reads medicines from a prescription or pill-bag photo.
  Future<List<ReadMedicine>> readPrescription(
    Uint8List image,
    String mediaType,
  ) async {
    final text = await _send({
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'inlineData': {
                'mimeType': mediaType,
                'data': base64Encode(image),
              },
            },
            {'text': _prescriptionPrompt},
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': _prescriptionSchema,
        'temperature': 0,
        'maxOutputTokens': 4096,
      },
    });
    return parsePrescription(text);
  }

  /// Sorts medicines the name table does not know into groups, like a
  /// pharmacist reading a drug reference. Medicines it cannot tell are left
  /// out of the answer.
  Future<Map<String, MedicineGroup>> classify(List<String> names) async {
    if (names.isEmpty) return const {};
    final text = await _send({
      'contents': [
        {
          'role': 'user',
          ..._text(
            '다음은 한국에서 처방받은 약 이름이에요. 약효 분류(약학정보원·식약처 분류) '
            '기준으로 각 약이 무슨 약인지 아래 영어 낱말 하나로 알려 주세요. '
            '이름을 바꾸지 말고 그대로 써 주세요.\n$_groupGuide\n\n'
            '약 이름:\n${names.join('\n')}',
          ),
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': {
          'type': 'OBJECT',
          'properties': {
            'medicines': {
              'type': 'ARRAY',
              'items': {
                'type': 'OBJECT',
                'properties': {
                  'name': {'type': 'STRING'},
                  'group': {
                    'type': 'STRING',
                    'enum': [
                      for (final group in MedicineGroup.values) group.name,
                    ],
                  },
                },
                'required': ['name', 'group'],
              },
            },
          },
          'required': ['medicines'],
        },
        'temperature': 0,
        'maxOutputTokens': 1024,
      },
    });
    return parseGroups(text, names);
  }

  /// Plain-language notes on medicines taken together.
  Future<String> reviewMedicines(List<String> names) async {
    final text = await _send({
      'contents': [
        {'role': 'user', ..._text('$_reviewPrompt\n약 목록: ${names.join(', ')}')},
      ],
      'generationConfig': {'maxOutputTokens': 2048, 'temperature': 0.2},
    });
    if (text.isEmpty) throw const AiException('부기 AI가 잠시 대답하지 못했어요.');
    return text;
  }
}

class _Busy implements Exception {
  const _Busy();
}

/// The media type of a photo the AI can read, from its first bytes.
String? imageType(Uint8List bytes) {
  bool starts(List<int> magic, [int at = 0]) =>
      bytes.length >= at + magic.length &&
      [for (var i = 0; i < magic.length; i++) bytes[at + i]].join(',') ==
          magic.join(',');
  if (starts([0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (starts([0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (starts([0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (starts([0x52, 0x49, 0x46, 0x46]) && starts([0x57, 0x45, 0x42, 0x50], 8)) {
    return 'image/webp';
  }
  // HEIC and HEIF: an ISO box whose brand names the format.
  if (starts([0x66, 0x74, 0x79, 0x70], 4) && bytes.length >= 12) {
    final brand = String.fromCharCodes(bytes.sublist(8, 12));
    if (const {'heic', 'heix', 'heim', 'heis'}.contains(brand)) {
      return 'image/heic';
    }
    if (const {'mif1', 'msf1', 'heif'}.contains(brand)) return 'image/heif';
  }
  return null;
}

/// Turns the structured answer into medicines, dropping anything unusable.
/// The action and reply in 부기 AI's answer, or null when it is not one.
Assist? parseAssist(String text) {
  final Object? json;
  final fenced = RegExp(
    r'^```(?:json)?\s*([\s\S]*?)\s*```$',
  ).firstMatch(text.trim());
  try {
    json = jsonDecode(fenced?.group(1) ?? text);
  } on FormatException {
    return null;
  }
  if (json case {
    'action': final String action,
    'reply': final String reply,
  } when assistActions.contains(action)) {
    final amount = json['amount'];
    return (
      action: action,
      reply: reply.trim(),
      amount: amount is num ? amount.round() : null,
    );
  }
  return null;
}

List<ReadMedicine> parsePrescription(String text) {
  final Object? json;
  final fenced = RegExp(
    r'^```(?:json)?\s*([\s\S]*?)\s*```$',
  ).firstMatch(text.trim());
  try {
    json = jsonDecode(fenced?.group(1) ?? text);
  } on FormatException {
    throw const AiException('처방전을 읽지 못했어요. 밝은 곳에서 다시 찍어 주세요.');
  }
  if (json case {'medicines': final List<dynamic> rows}) {
    final read = <ReadMedicine>[];
    for (final row in rows) {
      if (row case {
        'name': final String name,
        'note': final String note,
        'times': final List<dynamic> times,
      } when name.trim().isNotEmpty) {
        final minutes = <int>{
          for (final time in times)
            if (time is String) ?_minute(time),
        }.toList()..sort();
        final days = row['days'];
        read.add((
          name: name.trim(),
          note: note.trim(),
          minutes: minutes.isEmpty ? [8 * 60] : minutes,
          days: days is int && days > 0 && days <= 365 ? days : null,
          group: _group(row['group'], name),
        ));
      }
    }
    return read;
  }
  throw const AiException('처방전을 읽지 못했어요. 밝은 곳에서 다시 찍어 주세요.');
}

/// The group Gemini named. "other" from Gemini still lets the name table
/// try, since it knows some local product names Gemini may not.
MedicineGroup? _group(Object? value, String name) =>
    switch (MedicineGroup.byName(value is String ? value : null)) {
      null || MedicineGroup.other =>
        guessGroup(name) ??
            MedicineGroup.byName(value is String ? value : null),
      final group => group,
    };

/// Turns Gemini's answer to [BoogiAi.classify] into groups by name.
Map<String, MedicineGroup> parseGroups(String text, List<String> names) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return const {};
  }
  final found = <String, MedicineGroup>{};
  if (json case {'medicines': final List<dynamic> rows}) {
    for (final row in rows) {
      if (row case {
        'name': final String name,
        'group': final String group,
      } when names.contains(name.trim())) {
        if (MedicineGroup.byName(group) case final MedicineGroup known) {
          found[name.trim()] = known;
        }
      }
    }
  }
  return found;
}

/// A time of day in minutes, from "08:00", "오후 7시 30분" or a word such
/// as "아침" or "자기 전", the way pill bags write it.
int? _minute(String time) {
  final text = time.trim().replaceAll(' ', '');
  final clock = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
  if (clock != null) {
    final hour = int.parse(clock.group(1)!);
    final minute = int.parse(clock.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }
  final spoken = RegExp(
    r'^(오전|오후|아침|낮|저녁|밤)?(\d{1,2})시(?:(\d{1,2})분|반)?$',
  ).firstMatch(text);
  if (spoken != null) {
    var hour = int.parse(spoken.group(2)!);
    final minute = spoken.group(3) != null
        ? int.parse(spoken.group(3)!)
        : text.endsWith('반')
        ? 30
        : 0;
    final after = const {'오후', '저녁', '밤'}.contains(spoken.group(1));
    if (after && hour < 12) hour += 12;
    if (spoken.group(1) == '낮' && hour < 6) hour += 12;
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }
  for (final (words, minute) in const [
    (['자기전', '취침전', '취침', '잠자기전', '자기'], 21 * 60 + 30),
    (['아침', '조식', '오전'], 8 * 60),
    (['점심', '중식', '낮'], 12 * 60 + 30),
    (['저녁', '석식', '오후'], 18 * 60 + 30),
  ]) {
    if (words.any(text.contains)) return minute;
  }
  return null;
}
