import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:nfc_manager/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';

import 'tokens.dart';

const tagHost = String.fromEnvironment(
  'YAKSON_TAG_HOST',
  defaultValue: 'yakson.example',
);
final demoTag = Uri.https(tagHost, '/tag/demo-pillbox');

Uri? _readLink(NdefMessage? message) {
  for (final record in message?.records ?? const <NdefRecord>[]) {
    final payload = record.payload;
    if (record.typeNameFormat != TypeNameFormat.wellKnown ||
        record.type.length != 1 ||
        record.type.first != 0x55 ||
        payload.isEmpty) {
      continue;
    }
    const prefixes = ['', 'http://www.', 'https://www.', 'http://', 'https://'];
    if (payload.first >= prefixes.length) return null;
    try {
      return Uri.tryParse(
        prefixes[payload.first] + utf8.decode(payload.skip(1).toList()),
      );
    } on FormatException {
      return null;
    }
  }
  return null;
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key, required this.onScan});

  final ValueChanged<Uri?> onScan;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _reader = NfcManager.instance;
  String? _issue;
  bool _started = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final available = await _reader.checkAvailability();
      if (!mounted || _closed) return;
      if (available != NfcAvailability.enabled) {
        setState(() => _issue = '기기에서 NFC를 켜거나 아래에서 예시 태그로 체험해 보세요.');
        return;
      }
      _started = true;
      await _reader.startSession(
        pollingOptions: {NfcPollingOption.iso14443, NfcPollingOption.iso15693},
        invalidateAfterFirstReadIos: false,
        alertMessageIos: '약통 스티커에 휴대폰을 가까이 대 주세요.',
        onSessionErrorIos: (_) {
          if (!mounted || _closed) return;
          _started = false;
          setState(() => _issue = '태그 읽기가 끝났어요. 다시 읽거나 예시 태그로 체험해 보세요.');
        },
        onDiscovered: (tag) async {
          if (!mounted || _closed) return;
          Uri? link;
          try {
            final ndef = Ndef.from(tag);
            link = _readLink(ndef?.cachedMessage ?? await ndef?.read());
          } on Exception {
            link = null;
          }
          if (mounted && !_closed) await _finish(link);
        },
      );
    } on Exception {
      if (mounted && !_closed) setState(() => _issue = '태그 읽기를 시작할 수 없어요.');
    }
  }

  Future<void> _stop() async {
    if (!_started) return;
    _started = false;
    try {
      await _reader.stopSession();
    } on Exception {
      // The system can end a reader session before the route closes.
    }
  }

  Future<void> _finish(Uri? link) async {
    if (_closed) return;
    _closed = true;
    await _stop();
    if (!mounted) return;
    final onScan = widget.onScan;
    Navigator.of(context).pop();
    onScan(link);
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: YaksonColor.surface,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '약 드실 때',
                textAlign: TextAlign.center,
                style: type(20, w: FontWeight.w800, c: YaksonColor.brandStrong),
              ),
              const SizedBox(height: 12),
              Text(
                '약통에 휴대폰을\n대 주세요',
                textAlign: TextAlign.center,
                style: type(34, w: FontWeight.w800),
              ),
              const SizedBox(height: 36),
              Center(
                child: CircleAvatar(
                  radius: 124,
                  backgroundColor: Color.alphaBlend(
                    YaksonColor.brandSubtle.withValues(alpha: .55),
                    YaksonColor.surface,
                  ),
                  child: CircleAvatar(
                    radius: 94,
                    backgroundColor: YaksonColor.brandSubtle,
                    child: figmaIcon('scan_imgphoneonpillbox', 112),
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                '약통 뚜껑의 초록 스티커에\n휴대폰 뒷면을 대면 끝이에요',
                textAlign: TextAlign.center,
                style: type(20, c: YaksonColor.secondary),
              ),
              if (_issue != null) ...[
                const SizedBox(height: 12),
                Text(
                  _issue!,
                  textAlign: TextAlign.center,
                  style: type(18, c: YaksonColor.secondary),
                ),
              ],
              const SizedBox(height: 20),
              YaksonButton('예시 태그로 체험', onPressed: () => _finish(demoTag)),
              const SizedBox(height: 8),
              YaksonButton(
                '뒤로',
                minHeight: 56,
                onPressed: () => Navigator.pop(context),
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
