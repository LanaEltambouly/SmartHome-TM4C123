class DoorLogEntry {
  final bool isOpen;
  final DateTime timestamp;

  const DoorLogEntry({
    required this.isOpen,
    required this.timestamp,
  });

  String get label => isOpen ? 'Door Opened' : 'Door Closed';

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String get formattedDate {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final entryDay = DateTime(timestamp.year, timestamp.month, timestamp.day);
    final diffDays = today.difference(entryDay).inDays;

    if (diffDays == 0) return 'Today';
    if (diffDays == 1) return 'Yesterday';
    final y = timestamp.year.toString();
    final mo = timestamp.month.toString().padLeft(2, '0');
    final d = timestamp.day.toString().padLeft(2, '0');
    return '$y-$mo-$d';
  }

  Map<String, dynamic> toJson() => {
        'isOpen': isOpen,
        'timestamp': timestamp.toIso8601String(),
      };

  factory DoorLogEntry.fromJson(Map<String, dynamic> json) {
    return DoorLogEntry(
      isOpen: json['isOpen'] as bool? ?? false,
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
