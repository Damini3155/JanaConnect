/// API endpoint and key constants.
/// Replace placeholder values with your actual keys before running.
class ApiConstants {
  ApiConstants._();

  // ── Google Gemini AI ───────────────────────────────────────────────────────
  /// TODO: Replace with your Gemini API key from https://aistudio.google.com/
  static const String geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: 'YOUR_GEMINI_API_KEY_HERE',
  );

  static const String geminiModel = 'gemini-2.0-flash';

  // ── Google Maps ────────────────────────────────────────────────────────────
  /// TODO: Replace with your Google Maps API key from Google Cloud Console
  static const String googleMapsApiKey = 'YOUR_GOOGLE_MAPS_API_KEY_HERE';

  // ── Pothole detection model (ml/pothole) ───────────────────────────────────
  /// Base URL(s) of the pothole inference API, comma-separated, tried in order.
  /// Set at build time, e.g.
  ///   flutter build apk --dart-define=POTHOLE_API_URL=http://127.0.0.1:8000,http://192.168.0.103:8000
  /// 127.0.0.1 works over USB after `adb reverse tcp:8000 tcp:8000`.
  /// Empty = model not used; the app keeps its existing classification.
  static const String potholeApiUrl = String.fromEnvironment('POTHOLE_API_URL', defaultValue: '');
  static List<String> get potholeApiUrls => potholeApiUrl
      .split(',')
      .map((u) => u.trim().replaceAll(RegExp(r'/+$'), ''))
      .where((u) => u.isNotEmpty)
      .toList();
  static const Duration potholeApiTimeout = Duration(seconds: 25);

  // ── AI Prompts ─────────────────────────────────────────────────────────────
  static const String classificationPrompt = '''
You classify civic complaints for a municipal corporation in India.
Look at the photo first; use the citizen description as supporting evidence.

Choose exactly ONE category from this list (use the id on the left):
- road_damage: potholes, broken or cracked road surface, damaged footpath
- garbage_waste: household garbage, overflowing bins, uncollected waste
- illegal_dumping: construction debris, rubble or waste dumped on open land
- streetlight: street light not working, broken lamp or pole
- water_leakage: leaking or burst water pipe, tap, valve; water wastage
- drainage_problem: blocked or overflowing drain, gutter, sewage, open manhole, waterlogging
- public_property: damaged bench, bus stop, signboard, railing, public toilet
- tree_environment: fallen tree or branch, pollution, burning
- animal_related: stray dogs or cattle, dead animal
- other: only if none of the above fits

Rules:
- A hole or depression in a road is ALWAYS road_damage, even with water in it.
- Be consistent: the same kind of scene must always get the same category.
- confidence: your probability (0.0-1.0) that the category is correct.

Return only JSON:
{"category": "<id>", "confidence": <0.0-1.0>, "description": "<one sentence>"}
''';

  static const String priorityPrompt = '''
You are an AI assistant for a Municipal Complaint Management System.
Based on the complaint category, description, and image, determine the priority level.

Consider:
- Public safety risk
- Severity of the issue
- Potential for escalation

Return a JSON response with exactly this structure:
{
  "priority": "<one of: low, medium, high, critical>",
  "severityScore": <integer 1-10>,
  "reasoning": "<brief 1-sentence explanation>"
}

Only return valid JSON. No markdown, no extra text.
''';
}
