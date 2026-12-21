class DrugMatchQuery {
  const DrugMatchQuery({
    required this.rawName,
    required this.normalizedName,
    this.fallbackName,
    this.strength,
    this.form,
  });

  final String rawName, normalizedName;
  final String? fallbackName, strength, form;

  Map<String, String> toJson() => {
    'rawName': rawName,
    'normalizedName': normalizedName,
    'fallbackName': ?fallbackName,
    'strength': ?strength,
    'form': ?form,
  };
}

enum DrugMatchStatus {
  matched,
  ambiguous,
  notFound,
  error;

  static DrugMatchStatus fromApi(Object? value) => switch (value) {
    'matched' => matched,
    'ambiguous' => ambiguous,
    'not_found' => notFound,
    _ => error,
  };
}

class DrugMatchResult {
  const DrugMatchResult({
    required this.status,
    this.bestMatch,
    this.candidates = const [],
  });

  final DrugMatchStatus status;
  final Map<String, dynamic>? bestMatch;
  final List<Map<String, dynamic>> candidates;
}
