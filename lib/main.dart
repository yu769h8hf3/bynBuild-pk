import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OfflineTranslatorApp());
}

enum AppLang { en, ar }

class OfflineTranslatorApp extends StatelessWidget {
  const OfflineTranslatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مترجم بدون نت',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const TranslatorHomePage(),
    );
  }
}

class TranslatorHomePage extends StatefulWidget {
  const TranslatorHomePage({super.key});

  @override
  State<TranslatorHomePage> createState() => _TranslatorHomePageState();
}

class _TranslatorHomePageState extends State<TranslatorHomePage> {
  final ImagePicker _picker = ImagePicker();
  final ModelManager _modelManager = OnDeviceTranslatorModelManager();
  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  AppLang _sourceLang = AppLang.en;
  AppLang _targetLang = AppLang.ar;

  File? _imageFile;
  final TextEditingController _sourceController = TextEditingController();
  String _translatedText = '';

  bool _isBusy = false;
  bool _isListening = false;
  bool _speechAvailable = false;
  bool _isSpeaking = false;
  String _statusMessage = '';

  bool _enModelReady = false;
  bool _arModelReady = false;

  TranslateLanguage _toMlLang(AppLang lang) =>
      lang == AppLang.en ? TranslateLanguage.english : TranslateLanguage.arabic;

  String _langLabel(AppLang lang) =>
      lang == AppLang.en ? 'الإنجليزية (EN)' : 'العربية (AR)';

  String _speechLocaleId(AppLang lang) =>
      lang == AppLang.en ? 'en_US' : 'ar_SA';

  String _ttsLocaleCode(AppLang lang) =>
      lang == AppLang.en ? 'en-US' : 'ar';

  @override
  void initState() {
    super.initState();
    _initVoice();
    _refreshModelsStatus();
  }

  @override
  void dispose() {
    _speech.stop();
    _tts.stop();
    _sourceController.dispose();
    super.dispose();
  }

  Future<void> _initVoice() async {
    try {
      _speechAvailable = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'notListening' || status == 'done') {
            setState(() => _isListening = false);
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() {
            _isListening = false;
          });
          _showSnack('تعذر التعرف على الصوت، جرّب التحدث بوضوح أو تحقق من الميكروفون.');
        },
      );
      await _tts.setVolume(1.0);
      await _tts.setSpeechRate(0.48);
      await _tts.setPitch(1.0);
      _tts.setStartHandler(() {
        if (mounted) setState(() => _isSpeaking = true);
      });
      _tts.setCompletionHandler(() {
        if (mounted) setState(() => _isSpeaking = false);
      });
      _tts.setErrorHandler((_) {
        if (mounted) setState(() => _isSpeaking = false);
      });
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _refreshModelsStatus() async {
    try {
      final enDownloaded = await _modelManager.isModelDownloaded(
        TranslateLanguage.english.bcpCode,
      );
      final arDownloaded = await _modelManager.isModelDownloaded(
        TranslateLanguage.arabic.bcpCode,
      );
      if (!mounted) return;
      setState(() {
        _enModelReady = enDownloaded;
        _arModelReady = arDownloaded;
      });
    } catch (_) {}
  }

  Future<bool> _ensureModelsDownloaded({bool requireWifi = false}) async {
    final sourceMl = _toMlLang(_sourceLang);
    final targetMl = _toMlLang(_targetLang);

    final hasSource = await _modelManager.isModelDownloaded(sourceMl.bcpCode);
    final hasTarget = await _modelManager.isModelDownloaded(targetMl.bcpCode);

    if (hasSource && hasTarget) {
      await _refreshModelsStatus();
      return true;
    }

    if (!mounted) return false;
    setState(() {
      _isBusy = true;
      _statusMessage =
          'جاري تحميل حزم اللغة (${_langLabel(_sourceLang)} ↔ ${_langLabel(_targetLang)})...';
    });

    try {
      if (!hasSource) {
        final ok = await _modelManager.downloadModel(
          sourceMl.bcpCode,
          isWiFiRequired: requireWifi,
        );
        if (!ok) {
          throw Exception('تعذر تحميل نموذج ${_langLabel(_sourceLang)}');
        }
      }
      if (!hasTarget) {
        final ok = await _modelManager.downloadModel(
          targetMl.bcpCode,
          isWiFiRequired: requireWifi,
        );
        if (!ok) {
          throw Exception('تعذر تحميل نموذج ${_langLabel(_targetLang)}');
        }
      }
      await _refreshModelsStatus();
      return true;
    } catch (_) {
      _showSnack(
        'تعذر تحميل حزم اللغة. تأكد من وجود اتصال بالإنترنت أو مساحة كافية ثم أعد المحاولة.',
      );
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = '';
        });
      }
    }
  }

  Future<void> _downloadBothLanguages() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _statusMessage = 'جاري تجهيز وتحميل حزم الإنجليزية والعربية...';
    });
    try {
      final enOk = await _modelManager.isModelDownloaded(
            TranslateLanguage.english.bcpCode,
          ) ||
          await _modelManager.downloadModel(
            TranslateLanguage.english.bcpCode,
            isWiFiRequired: false,
          );
      final arOk = await _modelManager.isModelDownloaded(
            TranslateLanguage.arabic.bcpCode,
          ) ||
          await _modelManager.downloadModel(
            TranslateLanguage.arabic.bcpCode,
            isWiFiRequired: false,
          );
      await _refreshModelsStatus();
      if (enOk && arOk) {
        _showSnack('تم تجهيز حزم الإنجليزية والعربية للعمل بدون نت.');
      } else {
        _showSnack('لم يكتمل تحميل إحدى الحزم، تحقق من الإنترنت والمساحة.');
      }
    } catch (_) {
      _showSnack('حدث خطأ أثناء تحميل الحزم بدون اتصال أو بسبب ضعف الشبكة.');
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = '';
        });
      }
    }
  }

  Future<void> _toggleListening() async {
    if (_isBusy) return;

    if (_isListening) {
      await _speech.stop();
      if (!mounted) return;
      setState(() => _isListening = false);
      if (_sourceController.text.trim().isNotEmpty) {
        await _translateText(_sourceController.text, speakResult: true);
      }
      return;
    }

    if (!_speechAvailable) {
      _speechAvailable = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'notListening' || status == 'done') {
            setState(() => _isListening = false);
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _isListening = false);
        },
      );
    }

    if (!_speechAvailable) {
      _showSnack(
        'خدمة التعرف على الصوت غير متاحة أو مرفوضة على هذا الجهاز. تحقق من صلاحية الميكروفون أو محرك الصوت.',
      );
      return;
    }

    await _tts.stop();
    if (!mounted) return;
    setState(() {
      _isListening = true;
      _translatedText = '';
    });

    await _speech.listen(
      localeId: _speechLocaleId(_sourceLang),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
      ),
      onResult: (SpeechRecognitionResult result) async {
        if (!mounted) return;
        setState(() {
          _sourceController.text = result.recognizedWords;
          _sourceController.selection = TextSelection.fromPosition(
            TextPosition(offset: _sourceController.text.length),
          );
        });
        if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
          setState(() => _isListening = false);
          await _translateText(result.recognizedWords, speakResult: true);
        }
      },
    );
  }

  Future<void> _speakTranslation() async {
    final text = _translatedText.trim();
    if (text.isEmpty) return;

    if (_isSpeaking) {
      await _tts.stop();
      if (mounted) setState(() => _isSpeaking = false);
      return;
    }

    try {
      await _tts.setLanguage(_ttsLocaleCode(_targetLang));
      await _tts.speak(text);
    } catch (_) {
      _showSnack('تعذر نطق الترجمة على هذا الجهاز.');
    }
  }

  Future<void> _pickAndScan(ImageSource source) async {
    if (_isBusy) return;
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 90,
      );
      if (picked == null) return;

      final file = File(picked.path);
      setState(() {
        _imageFile = file;
        _isBusy = true;
        _statusMessage = 'جاري استخراج النص من الصورة...';
        _translatedText = '';
      });

      final inputImage = InputImage.fromFilePath(file.path);
      const recognizer = TextRecognizer(script: TextRecognitionScript.latin);

      String extracted = '';
      try {
        final recognized = await recognizer.processImage(inputImage);
        extracted = recognized.text.trim();
      } finally {
        await recognizer.close();
      }

      if (!mounted) return;
      if (extracted.isEmpty) {
        setState(() {
          _isBusy = false;
          _statusMessage = '';
        });
        _showSnack(
          'لم يتم العثور على نص واضح في الصورة. جرّب صورة أوضح أو أعد التصوير.',
        );
        return;
      }

      _sourceController.text = extracted;
      await _translateText(extracted);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = '';
        });
      }
      _showSnack(
        'تعذر الوصول للكاميرا أو الصور (${e.code}). تحقق من الصلاحيات.',
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = '';
        });
      }
      _showSnack('حدث خطأ أثناء قراءة الصورة.');
    }
  }

  Future<void> _translateText(String input, {bool speakResult = false}) async {
    final text = input.trim();
    if (text.isEmpty) {
      _showSnack('أدخل نصًا أو تحدّث أو التقط صورة أولًا.');
      return;
    }

    final ready = await _ensureModelsDownloaded();
    if (!ready) return;

    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _statusMessage = 'جاري الترجمة محليًا...';
    });

    final translator = OnDeviceTranslator(
      sourceLanguage: _toMlLang(_sourceLang),
      targetLanguage: _toMlLang(_targetLang),
    );

    try {
      final result = await translator.translateText(text);
      if (!mounted) return;
      setState(() {
        _translatedText = result;
      });
      if (speakResult && result.trim().isNotEmpty) {
        await _tts.setLanguage(_ttsLocaleCode(_targetLang));
        await _tts.speak(result);
      }
    } catch (_) {
      _showSnack('تعذر إتمام الترجمة. تأكد من اكتمال تحميل نموذج اللغة.');
    } finally {
      await translator.close();
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = '';
        });
      }
    }
  }

  void _swapLanguages() {
    if (_isBusy || _isListening) return;
    setState(() {
      final temp = _sourceLang;
      _sourceLang = _targetLang;
      _targetLang = temp;
      if (_translatedText.isNotEmpty) {
        final previousSource = _sourceController.text;
        _sourceController.text = _translatedText;
        _translatedText = previousSource;
      }
    });
  }

  Future<void> _copyText(String text, String label) async {
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text.trim()));
    _showSnack('تم نسخ $label');
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('مترجم الكاميرا والصوت والنصوص'),
        centerTitle: true,
        backgroundColor: scheme.primaryContainer.withValues(alpha: 0.88),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/bg_app.jpg',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.25),
                  Colors.black.withValues(alpha: 0.55),
                ],
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    elevation: 0,
                    color: scheme.surface.withValues(alpha: 0.86),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.offline_pin, color: scheme.primary),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'حالة حزم الترجمة المحلية',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _isBusy ? null : _downloadBothLanguages,
                                icon: const Icon(Icons.download, size: 18),
                                label: const Text('تحميل الحزم'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Chip(
                                avatar: Icon(
                                  _enModelReady
                                      ? Icons.check_circle
                                      : Icons.cloud_download,
                                  size: 18,
                                  color: _enModelReady
                                      ? Colors.green.shade700
                                      : scheme.primary,
                                ),
                                label: Text(
                                  _enModelReady
                                      ? 'الإنجليزية جاهزة'
                                      : 'الإنجليزية غير محملة',
                                ),
                              ),
                              Chip(
                                avatar: Icon(
                                  _arModelReady
                                      ? Icons.check_circle
                                      : Icons.cloud_download,
                                  size: 18,
                                  color: _arModelReady
                                      ? Colors.green.shade700
                                      : scheme.primary,
                                ),
                                label: Text(
                                  _arModelReady
                                      ? 'العربية جاهزة'
                                      : 'العربية غير محملة',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'من لغة',
                            filled: true,
                            fillColor: scheme.surface.withValues(alpha: 0.88),
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<AppLang>(
                              value: _sourceLang,
                              isExpanded: true,
                              items: const [
                                DropdownMenuItem(
                                  value: AppLang.en,
                                  child: Text('الإنجليزية (EN)'),
                                ),
                                DropdownMenuItem(
                                  value: AppLang.ar,
                                  child: Text('العربية (AR)'),
                                ),
                              ],
                              onChanged: (_isBusy || _isListening)
                                  ? null
                                  : (val) {
                                      if (val == null) return;
                                      setState(() {
                                        _sourceLang = val;
                                        if (_sourceLang == _targetLang) {
                                          _targetLang = val == AppLang.en
                                              ? AppLang.ar
                                              : AppLang.en;
                                        }
                                      });
                                    },
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: IconButton.filledTonal(
                          onPressed:
                              (_isBusy || _isListening) ? null : _swapLanguages,
                          icon: const Icon(Icons.swap_horiz),
                          tooltip: 'تبديل اللغات',
                        ),
                      ),
                      Expanded(
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'إلى لغة',
                            filled: true,
                            fillColor: scheme.surface.withValues(alpha: 0.88),
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<AppLang>(
                              value: _targetLang,
                              isExpanded: true,
                              items: const [
                                DropdownMenuItem(
                                  value: AppLang.ar,
                                  child: Text('العربية (AR)'),
                                ),
                                DropdownMenuItem(
                                  value: AppLang.en,
                                  child: Text('الإنجليزية (EN)'),
                                ),
                              ],
                              onChanged: (_isBusy || _isListening)
                                  ? null
                                  : (val) {
                                      if (val == null) return;
                                      setState(() {
                                        _targetLang = val;
                                        if (_targetLang == _sourceLang) {
                                          _sourceLang = val == AppLang.en
                                              ? AppLang.ar
                                              : AppLang.en;
                                        }
                                      });
                                    },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: (_isBusy || _isListening)
                              ? null
                              : () => _pickAndScan(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('تصوير وترجمة'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: scheme.surface.withValues(alpha: 0.88),
                          ),
                          onPressed: (_isBusy || _isListening)
                              ? null
                              : () => _pickAndScan(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library),
                          label: const Text('من المعرض'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _isBusy ? null : _toggleListening,
                    icon: Icon(_isListening ? Icons.stop_circle : Icons.mic),
                    label: Text(
                      _isListening
                          ? 'إيقاف الاستماع وترجمة الكلام...'
                          : 'تحدث للترجمة المباشرة',
                    ),
                  ),
                  if (_isListening) ...[
                    const SizedBox(height: 10),
                    Card(
                      color: scheme.secondaryContainer.withValues(alpha: 0.9),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Icon(Icons.graphic_eq),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'جاري الاستماع الآن... تكلّم بوضوح ثم توقف أو انتظر انتهاء الجملة.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_isBusy) ...[
                    const SizedBox(height: 14),
                    Card(
                      color: scheme.surface.withValues(alpha: 0.9),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _statusMessage.isEmpty
                                    ? 'جاري المعالجة...'
                                    : _statusMessage,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_imageFile != null) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        _imageFile!,
                        height: 180,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _sourceController,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: 'النص المستخرج / المسموع / المدخل',
                      filled: true,
                      fillColor: scheme.surface.withValues(alpha: 0.88),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: 'مسح النص',
                        onPressed: (_isBusy || _isListening)
                            ? null
                            : () {
                                _sourceController.clear();
                                setState(() => _translatedText = '');
                              },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: (_isBusy || _isListening)
                        ? null
                        : () => _translateText(_sourceController.text),
                    icon: const Icon(Icons.translate),
                    label: const Text('ترجمة النص الآن'),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    elevation: 0,
                    color: scheme.surface.withValues(alpha: 0.88),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'الترجمة',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  _isSpeaking ? Icons.stop : Icons.volume_up,
                                ),
                                tooltip: _isSpeaking ? 'إيقاف النطق' : 'نطق الترجمة',
                                onPressed: _translatedText.trim().isEmpty
                                    ? null
                                    : _speakTranslation,
                              ),
                              IconButton(
                                icon: const Icon(Icons.copy),
                                tooltip: 'نسخ الترجمة',
                                onPressed: _translatedText.trim().isEmpty
                                    ? null
                                    : () => _copyText(_translatedText, 'الترجمة'),
                              ),
                            ],
                          ),
                          const Divider(height: 12),
                          SelectableText(
                            _translatedText.isEmpty
                                ? 'ستظهر الترجمة هنا بعد التصوير أو التحدث أو إدخال النص.'
                                : _translatedText,
                            style: const TextStyle(fontSize: 16, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
