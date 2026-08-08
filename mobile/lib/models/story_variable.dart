class StoryVariable {
  final String name;
  final String label;
  final int initialValue;
  final int min;
  final int max;
  final bool display;

  const StoryVariable({
    required this.name,
    required this.label,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.display,
  });

  factory StoryVariable.fromJson(Map<String, dynamic> json) {
    return StoryVariable(
      name: json['name'] ?? '',
      label: json['label'] ?? json['name'] ?? '',
      initialValue: (json['initial_value'] as num?)?.toInt() ?? 0,
      min: (json['min'] as num?)?.toInt() ?? -100,
      max: (json['max'] as num?)?.toInt() ?? 100,
      display: json['display'] ?? true,
    );
  }

  double get progressFraction => max == min ? 0.0 : (initialValue - min) / (max - min).clamp(0.0, 1.0);
}
