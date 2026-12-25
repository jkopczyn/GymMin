class GymPlace {
  const GymPlace({
    required this.id,
    required this.name,
    required this.equipment,
    this.plates = const {},
    this.bar,
    this.dumbbells = const [],
    this.floorMin,
  });

  final String id;
  final String name;
  final Set<String> equipment;
  final Map<double, int> plates;
  final double? bar;
  final List<double> dumbbells;

  /// The lightest load, in kg, at which a lift from the floor sits at the
  /// right height. Null when not set.
  final double? floorMin;

  GymPlace copyWith({
    String? name,
    Set<String>? equipment,
    Map<double, int>? plates,
    double? bar,
    bool clearBar = false,
    List<double>? dumbbells,
    double? floorMin,
    bool clearFloorMin = false,
  }) =>
      GymPlace(
        id: id,
        name: name ?? this.name,
        equipment: equipment ?? this.equipment,
        plates: plates ?? this.plates,
        bar: clearBar ? null : (bar ?? this.bar),
        dumbbells: dumbbells ?? this.dumbbells,
        floorMin: clearFloorMin ? null : (floorMin ?? this.floorMin),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'e': equipment.toList(),
        if (plates.isNotEmpty) 'p': plates.map((k, v) => MapEntry(k.toString(), v)),
        if (bar != null) 'b': bar,
        if (dumbbells.isNotEmpty) 'db': dumbbells,
        if (floorMin != null) 'fm': floorMin,
      };

  factory GymPlace.fromJson(Map<String, dynamic> j) => GymPlace(
        id: (j['id'] ?? '') as String,
        name: (j['n'] ?? '') as String,
        equipment: ((j['e'] as List?) ?? const []).cast<String>().toSet(),
        plates: ((j['p'] as Map?) ?? const {})
            .map((k, v) => MapEntry(double.parse(k as String), (v as num).toInt())),
        bar: (j['b'] as num?)?.toDouble(),
        dumbbells: [for (final v in (j['db'] as List?) ?? const []) (v as num).toDouble()]..sort(),
        floorMin: (j['fm'] as num?)?.toDouble(),
      );
}
