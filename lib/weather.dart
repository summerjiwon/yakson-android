import 'dart:convert';

import 'package:http/http.dart' as http;

/// A Busan district the weather is read for.
class District {
  const District(this.name, this.lat, this.lon);

  final String name;
  final double lat;
  final double lon;
}

/// Busan's 16 districts, at their district offices.
const busanDistricts = [
  District('부산진구', 35.1630, 129.0532),
  District('중구', 35.1063, 129.0323),
  District('서구', 35.0979, 129.0243),
  District('동구', 35.1294, 129.0454),
  District('영도구', 35.0911, 129.0679),
  District('동래구', 35.2049, 129.0838),
  District('남구', 35.1366, 129.0843),
  District('북구', 35.1973, 128.9903),
  District('해운대구', 35.1631, 129.1636),
  District('사하구', 35.1046, 128.9748),
  District('금정구', 35.2429, 129.0922),
  District('강서구', 35.2122, 128.9806),
  District('연제구', 35.1762, 129.0799),
  District('수영구', 35.1455, 129.1132),
  District('사상구', 35.1527, 128.9910),
  District('기장군', 35.2446, 129.2222),
];

District districtByName(String name) => busanDistricts.firstWhere(
  (district) => district.name == name,
  orElse: () => busanDistricts.first,
);

enum WeatherKind {
  clear('맑음'),
  cloudy('흐림'),
  fog('안개'),
  rain('비'),
  snow('눈'),
  storm('천둥번개');

  const WeatherKind(this.label);

  final String label;

  bool get wet => this == rain || this == storm;

  /// Reads a WMO weather code as Open-Meteo reports it.
  static WeatherKind fromCode(int code) => switch (code) {
    0 || 1 => clear,
    2 || 3 => cloudy,
    45 || 48 => fog,
    71 || 73 || 75 || 77 || 85 || 86 => snow,
    95 || 96 || 99 => storm,
    >= 51 && <= 82 => rain,
    _ => cloudy,
  };
}

/// Today's weather where the person lives.
class Weather {
  const Weather({
    required this.kind,
    required this.temp,
    required this.high,
    required this.low,
    required this.rainChance,
    required this.at,
  });

  final WeatherKind kind;

  /// Degrees Celsius now, and today's highest and lowest.
  final double temp;
  final double high;
  final double low;

  /// Highest chance of rain today, 0–100.
  final int rainChance;

  /// When it was read.
  final DateTime at;

  String get short => '${kind.label} ${temp.round()}°';

  /// What 부기 says about today's weather, or null on an ordinary day.
  String? get advice {
    final low = this.low.round();
    final high = this.high.round();
    if (kind == WeatherKind.snow) {
      return '눈이 와요. 길이 미끄러우니 나가실 땐 천천히, 꼭 손잡이를 잡으세요.';
    }
    if (kind == WeatherKind.storm) {
      return '천둥번개가 쳐요. 오늘은 되도록 집에 계세요.';
    }
    if (kind == WeatherKind.rain) {
      return '비가 와요. 나가실 땐 우산 챙기시고 미끄러지지 않게 조심하세요.';
    }
    if (high >= 33) {
      return '오늘 아주 더워요. 최고 $high도예요. 물 자주 드시고 한낮에는 시원한 곳에 계세요.';
    }
    if (low <= -5) {
      return '오늘 많이 추워요. 아침 $low도예요. 따뜻하게 입고, 새벽 산책은 쉬어요.';
    }
    if (rainChance >= 60) {
      return '오늘 비 올 확률이 $rainChance%예요. '
          '나가실 땐 우산 챙기시고 미끄러지지 않게 조심하세요.';
    }
    if (high - low >= 10) {
      return '아침저녁으로 쌀쌀해요. 아침 $low도, 낮 $high도예요. 따뜻하게 입고 계세요.';
    }
    return null;
  }

  /// What 부기 says when asked about the weather.
  String get report {
    final today =
        '오늘 ${kind.label}, 지금 ${temp.round()}도예요. '
        '낮 최고 ${high.round()}도, 아침 최저 ${low.round()}도예요.';
    return advice == null ? today : '$today $advice';
  }

  factory Weather.fromOpenMeteo(Map<String, dynamic> json, DateTime at) {
    final current = json['current'] as Map<String, dynamic>;
    final daily = json['daily'] as Map<String, dynamic>;
    double first(String key) =>
        ((daily[key] as List<dynamic>).first as num).toDouble();
    final chances = daily['precipitation_probability_max'] as List<dynamic>?;
    return Weather(
      kind: WeatherKind.fromCode((current['weather_code'] as num).toInt()),
      temp: (current['temperature_2m'] as num).toDouble(),
      high: first('temperature_2m_max'),
      low: first('temperature_2m_min'),
      rainChance: switch (chances?.firstOrNull) {
        final num value => value.round().clamp(0, 100),
        _ => 0,
      },
      at: at,
    );
  }
}

/// Asks Open-Meteo, which needs no key, for today's weather in [district].
Future<Weather> fetchWeather(
  http.Client client,
  District district,
  DateTime now,
) async {
  final response = await client
      .get(
        Uri.https('api.open-meteo.com', '/v1/forecast', {
          'latitude': '${district.lat}',
          'longitude': '${district.lon}',
          'current': 'temperature_2m,weather_code',
          'daily':
              'temperature_2m_max,temperature_2m_min,'
              'precipitation_probability_max',
          'timezone': 'Asia/Seoul',
          'forecast_days': '1',
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) {
    throw http.ClientException('Weather ${response.statusCode}');
  }
  return Weather.fromOpenMeteo(
    jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    now,
  );
}
