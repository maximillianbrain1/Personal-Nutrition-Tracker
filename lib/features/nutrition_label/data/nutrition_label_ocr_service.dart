import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Thin adapter around the native, on-device ML Kit recognizer. Parsing stays
/// in pure Dart so OCR output can be fixture-tested independently.
class NutritionLabelOcrService {
  const NutritionLabelOcrService();

  Future<String> recognize(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final image = InputImage.fromFilePath(imagePath);
      return (await recognizer.processImage(image)).text;
    } finally {
      await recognizer.close();
    }
  }
}
