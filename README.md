# 부기 귀 (Korean speech model for "부기야")

The app downloads these files once, over Wi-Fi, so that 부기 can hear
"부기야" on the phone itself, without beeps and without sending sound
anywhere.

- `encoder.int8.onnx`, `decoder.int8.onnx`, `joiner.int8.onnx`,
  `tokens.txt`: the int8 files of `sherpa-onnx-zipformer-korean-2024-06-24`
  from the [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) project
  (Apache-2.0), a zipformer transducer trained on KsponSpeech.
  KsponSpeech is from AI Hub (NIA); this living-lab pilot is non-commercial.

The app checks every file's size and SHA-256 before using it, so these
files must not change. A new model goes in a new branch.
