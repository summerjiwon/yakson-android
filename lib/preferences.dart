import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'boogi.dart';
import 'dose.dart';
import 'health.dart';
import 'lab.dart';
import 'outing.dart';
import 'report.dart';

String? normalizedPhone(String input) {
  final number = input.replaceAll(RegExp(r'[\s-]+'), '');
  if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(number)) return null;
  return number;
}

/// The one family member matched to this senior (1:1): who 부기 calls,
/// and, when the senior agreed, who the operator sees beside her.
class Guardian {
  const Guardian(this.label, this.number, {this.name = ''});

  /// How she calls them: "딸", "아들".
  final String label;
  final String number;

  /// Their own name, when given: "김지원".
  final String name;

  factory Guardian.fromJson(Map<String, dynamic> json) {
    final label = (json['label'] as String).trim();
    final number = normalizedPhone(json['number'] as String);
    if (number == null || label.isEmpty) {
      throw const FormatException('Invalid guardian');
    }
    return Guardian(
      label,
      number,
      name: (json['name'] as String? ?? '').trim(),
    );
  }

  Map<String, String> toJson() => {
    'label': label,
    'number': number,
    if (name.isNotEmpty) 'name': name,
  };
}

enum DataSection {
  medication('yakson.regimen.v1', '등록한 약과 복약 기록'),
  guardian('yakson.guardian.v1', '연결한 가족(보호자) 전화번호와 호칭'),
  name('yakson.demo.display_name', '내 이름·호칭'),
  boogi('yakson.boogi.v1', '부기 키우기와 코인'),
  health('yakson.health.v1', '건강 기록'),
  settings('yakson.settings.v1', 'AI 키와 리빙랩 코드'),
  lab('yakson.lab.v1', '리빙랩 연구 참여'),
  outing('yakson.outing.v1', '바깥 나들이 확인(오늘 위치)');

  const DataSection(this.key, this.label);

  final String key;
  final String label;
}

class DamagedSection implements Exception {
  const DamagedSection(this.section);

  final DataSection section;
}

class YaksonPreferences {
  final _prefs = SharedPreferencesAsync();

  Future<
    ({
      DoseBook book,
      Guardian? guardian,
      String name,
      BoogiState boogi,
      HealthLog health,
      AppSettings settings,
      LabProfile lab,
      OutingCheck outing,
    })
  >
  read() async {
    final values = await _prefs.getAll(
      allowList: DataSection.values.map((section) => section.key).toSet(),
    );
    return (
      book: _read(
        values,
        DataSection.medication,
        const DoseBook(),
        (raw) => DoseBook.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
      guardian: _read<Guardian?>(
        values,
        DataSection.guardian,
        null,
        (raw) => Guardian.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
      name: _read(values, DataSection.name, '', (raw) => raw.trim()),
      boogi: _read(
        values,
        DataSection.boogi,
        const BoogiState(),
        (raw) => BoogiState.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
      health: _read(
        values,
        DataSection.health,
        const HealthLog(),
        (raw) => HealthLog.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
      settings: _read(
        values,
        DataSection.settings,
        const AppSettings(),
        (raw) => AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
      lab: _read(
        values,
        DataSection.lab,
        const LabProfile(),
        (raw) => LabProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
      outing: _read(
        values,
        DataSection.outing,
        const OutingCheck(),
        (raw) => OutingCheck.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      ),
    );
  }

  T _read<T>(
    Map<String, Object?> values,
    DataSection section,
    T fallback,
    T Function(String) decode,
  ) {
    final raw = values[section.key];
    if (raw == null) return fallback;
    try {
      return decode(raw as String);
    } on FormatException {
      throw DamagedSection(section);
    } on TypeError {
      throw DamagedSection(section);
    }
  }

  Future<void> writeBook(DoseBook book) =>
      _prefs.setString(DataSection.medication.key, jsonEncode(book.toJson()));

  Future<void> writeGuardian(Guardian? guardian) => guardian == null
      ? reset(DataSection.guardian)
      : _prefs.setString(
          DataSection.guardian.key,
          jsonEncode(guardian.toJson()),
        );

  Future<void> writeName(String name) =>
      _prefs.setString(DataSection.name.key, name);

  Future<void> writeBoogi(BoogiState boogi) =>
      _prefs.setString(DataSection.boogi.key, jsonEncode(boogi.toJson()));

  Future<void> writeHealth(HealthLog health) =>
      _prefs.setString(DataSection.health.key, jsonEncode(health.toJson()));

  Future<void> writeSettings(AppSettings settings) =>
      _prefs.setString(DataSection.settings.key, jsonEncode(settings.toJson()));

  Future<void> writeLab(LabProfile lab) =>
      _prefs.setString(DataSection.lab.key, jsonEncode(lab.toJson()));

  Future<void> writeOuting(OutingCheck outing) =>
      _prefs.setString(DataSection.outing.key, jsonEncode(outing.toJson()));

  Future<void> reset(DataSection section) => _prefs.remove(section.key);
}
