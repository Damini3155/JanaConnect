import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:geo_tag_camera/core/constants/api_constants.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';

class ClassificationResult {
  final String category;
  final double confidence;
  final String reasoning;

  /// 'gemini', 'keywords' or 'gemini+keywords'
  final String source;

  /// True when the result must be checked by an administrator before it is
  /// treated as final (low confidence, disagreement, or "Other").
  final bool needsReview;

  const ClassificationResult({
    required this.category,
    required this.confidence,
    required this.reasoning,
    required this.source,
    required this.needsReview,
  });
}

/// Agent 1: complaint classification.
///
/// Combines three signals so similar complaints get the same category:
///  1. Gemini vision on a normalised image (deterministic: temperature 0,
///     JSON-only answer restricted to the fixed label set) — when a key is set.
///  2. A weighted keyword classifier (English, Marathi, Hindi).
///  3. The category the citizen selected.
/// Uncertain or conflicting results are flagged for admin review instead of
/// being accepted automatically.
class ClassificationAgent {
  /// Keywords per category. Each hit adds weight; multi-word or very specific
  /// terms weigh more.
  static const Map<String, Map<String, double>> _keywords = {
    ComplaintCategory.roadDamage: {
      'pothole': 3, 'potholes': 3, 'pot hole': 3, 'khadda': 3, 'khadde': 3, 'gaddha': 3, 'gadda': 3,
      'खड्डा': 3, 'खड्डे': 3, 'गड्ढा': 3, 'गड्ढे': 3, 'crater': 2, 'road damage': 3, 'broken road': 3,
      'road': 1, 'crack': 1.5, 'cracked': 1.5, 'asphalt': 1.5, 'tar': 1, 'speed breaker': 1.5,
      'footpath': 1, 'pavement': 1, 'रस्ता': 1, 'सड़क': 1,
    },
    ComplaintCategory.garbageWaste: {
      'garbage': 3, 'trash': 3, 'waste': 2, 'rubbish': 3, 'litter': 2, 'kachra': 3, 'कचरा': 3,
      'dustbin': 2, 'bin overflow': 3, 'overflowing bin': 3, 'smell': 1, 'stink': 1, 'plastic': 1,
      'not collected': 2, 'घंटा गाडी': 2,
    },
    ComplaintCategory.illegalDumping: {
      'dumping': 3, 'dumped': 3, 'debris': 2.5, 'construction waste': 3, 'rubble': 2.5, 'malba': 3, 'मलबा': 3,
    },
    ComplaintCategory.streetlight: {
      'streetlight': 3, 'street light': 3, 'street lamp': 3, 'lamp post': 3, 'pole light': 3,
      'light not working': 3, 'no light': 2, 'dark': 1, 'bulb': 2, 'light': 1, 'दिवा': 2, 'बत्ती': 2,
    },
    ComplaintCategory.waterLeakage: {
      'water leak': 3, 'leakage': 3, 'leaking': 2.5, 'pipe burst': 3, 'pipeline': 2, 'pipe': 1.5,
      'water wastage': 3, 'tap': 1, 'no water': 2, 'पाणी': 1.5, 'पानी': 1.5, 'गळती': 3,
    },
    ComplaintCategory.drainageProblem: {
      'drain': 3, 'drainage': 3, 'gutter': 3, 'sewage': 3, 'sewer': 3, 'manhole': 3, 'nala': 3,
      'nullah': 3, 'blocked drain': 3, 'waterlogging': 2.5, 'water logging': 2.5, 'overflow': 1.5,
      'गटार': 3, 'नाला': 3,
    },
    ComplaintCategory.publicProperty: {
      'bench': 2, 'bus stop': 2, 'signboard': 2, 'railing': 2, 'park equipment': 2, 'toilet': 2,
      'public property': 3, 'broken wall': 2, 'vandal': 2,
    },
    ComplaintCategory.treeEnvironment: {
      'tree': 3, 'fallen tree': 3, 'branch': 2, 'branches': 2, 'झाड': 3, 'पेड़': 3, 'pollution': 2,
      'smoke': 1.5, 'burning': 2,
    },
    ComplaintCategory.animalRelated: {
      'dog': 3, 'dogs': 3, 'stray': 3, 'cattle': 3, 'cow': 2.5, 'monkey': 3, 'dead animal': 3,
      'कुत्रा': 3, 'कुत्ता': 3, 'snake': 3,
    },
  };

  Future<ClassificationResult> classify({
    required String description,
    Uint8List? normalizedImagePng,
    String? citizenCategory,
  }) async {
    final keyword = _keywordClassify(description);

    _ModelVote? gemini;
    if (ApiConstants.geminiApiKey != 'YOUR_GEMINI_API_KEY_HERE') {
      gemini = await _geminiClassify(description, normalizedImagePng);
    }

    // ── Ensemble ────────────────────────────────────────────────────────────
    String category;
    double confidence;
    String source;
    final reasons = <String>[];
    var conflict = false;

    if (gemini == null) {
      category = keyword.category;
      confidence = keyword.confidence;
      source = 'keywords';
      reasons.add(keyword.reason);
    } else if (keyword.hits == 0) {
      category = gemini.category;
      confidence = gemini.confidence;
      source = 'gemini';
      reasons.add('Gemini: ${gemini.reason}');
    } else if (gemini.category == keyword.category) {
      category = gemini.category;
      confidence = (math.max(gemini.confidence, keyword.confidence) + 0.05).clamp(0.0, 0.98);
      source = 'gemini+keywords';
      reasons.add('Image and description agree');
    } else {
      // Image model and text disagree: keep the image prediction, but never
      // accept it automatically.
      category = gemini.category;
      confidence = math.min(gemini.confidence, 0.55);
      source = 'gemini+keywords';
      conflict = true;
      reasons.add(
          'Image suggests ${ComplaintCategory.displayName(gemini.category)}, description suggests ${ComplaintCategory.displayName(keyword.category)}');
    }

    // ── Citizen's own choice ────────────────────────────────────────────────
    final citizen = citizenCategory;
    if (citizen != null && citizen != ComplaintCategory.other && citizen != category) {
      if (category == ComplaintCategory.other) {
        // AI found nothing specific: use the citizen's category, pending review.
        category = citizen;
        confidence = 0.6;
        reasons.add('Using citizen-selected category');
      } else {
        conflict = true;
        reasons.add('Citizen selected ${ComplaintCategory.displayName(citizen)}');
      }
    } else if (citizen != null && citizen == category) {
      confidence = (confidence + 0.1).clamp(0.0, 0.98);
    }

    final needsReview = conflict ||
        category == ComplaintCategory.other ||
        confidence < AppConstants.aiConfidenceThreshold;

    return ClassificationResult(
      category: category,
      confidence: double.parse(confidence.toStringAsFixed(2)),
      reasoning: reasons.join('. '),
      source: source,
      needsReview: needsReview,
    );
  }

  // ── Keyword classifier ────────────────────────────────────────────────────

  _KeywordVote _keywordClassify(String description) {
    final text = ' ${description.toLowerCase()} ';
    final scores = <String, double>{};
    final hits = <String, int>{};

    _keywords.forEach((cat, words) {
      words.forEach((word, weight) {
        if (text.contains(word)) {
          scores[cat] = (scores[cat] ?? 0) + weight;
          hits[cat] = (hits[cat] ?? 0) + 1;
        }
      });
    });

    if (scores.isEmpty) {
      return const _KeywordVote(ComplaintCategory.other, 0.35, 0, 'No issue keywords found in description');
    }

    final ranked = scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.first;
    final runnerUp = ranked.length > 1 ? ranked[1].value : 0.0;
    final margin = (best.value - runnerUp) / best.value; // 0 = tie, 1 = clear winner

    // Strong evidence (score >= 3) with a clear margin -> high confidence.
    final strength = (best.value / 4).clamp(0.0, 1.0);
    final confidence = (0.45 + 0.35 * strength + 0.15 * margin).clamp(0.0, 0.92);

    return _KeywordVote(
      best.key,
      confidence,
      hits[best.key] ?? 0,
      'Description keywords match ${ComplaintCategory.displayName(best.key)}',
    );
  }

  // ── Gemini vision ─────────────────────────────────────────────────────────

  Future<_ModelVote?> _geminiClassify(String description, Uint8List? png) async {
    try {
      final model = GenerativeModel(
        model: ApiConstants.geminiModel,
        apiKey: ApiConstants.geminiApiKey,
        generationConfig: GenerationConfig(
          temperature: 0, // same input -> same answer
          responseMimeType: 'application/json',
        ),
      );

      final response = await model.generateContent([
        Content.multi([
          TextPart('${ApiConstants.classificationPrompt}\nCitizen description: "$description"'),
          if (png != null) DataPart('image/png', png),
        ]),
      ]).timeout(const Duration(seconds: 20));

      final data = jsonDecode(_extractJson(response.text ?? '') ?? '{}') as Map<String, dynamic>;
      final category = data['category'] as String?;
      if (category == null || !ComplaintCategory.all.contains(category)) return null;
      return _ModelVote(
        category,
        ((data['confidence'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
        data['description'] as String? ?? '',
      );
    } catch (e) {
      debugPrint('ClassificationAgent Gemini error: $e');
      return null;
    }
  }

  String? _extractJson(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    return (start != -1 && end > start) ? text.substring(start, end + 1) : null;
  }
}

class _KeywordVote {
  final String category;
  final double confidence;
  final int hits;
  final String reason;
  const _KeywordVote(this.category, this.confidence, this.hits, this.reason);
}

class _ModelVote {
  final String category;
  final double confidence;
  final String reason;
  const _ModelVote(this.category, this.confidence, this.reason);
}
